--!strict
local Harness = require("./harness")
local Economy = require("../src/shared/Economy")
local Cars = require("../src/shared/Cars")
local Fights = require("../src/shared/Fights")
local Furniture = require("../src/shared/Furniture")
local Heightmap = require("../src/shared/Heightmap")
local HidingSpots = require("../src/shared/HidingSpots")
local Props = require("../src/shared/Props")
local MissingRules = require("../src/shared/MissingRules")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")
local Spots = require("../src/shared/Spots")
local Treads = require("../src/shared/Treads")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- The clearances the spots promise, written out here rather than read from Spots.
local APART = 2.5
local FURNITURE_CLEAR = 1
local WALL_CLEAR = 2
local PROP_CLEAR = 1.5
-- CampBuilder's fire pit is 5 across; nobody stands within its radius + 4.
local FIRE_KEEP = 2.5 + 4
local EPS = 1e-6

local byId: { [string]: Sites.Site } = {}
for _, s in Sites.all() do
	byId[s.id] = s
end

-- Every site a camper can be sent to (the activities, every Routes stop but the drop-off and the green, which have
-- their own arrival points), the fields and the waterfront, and how many spots each must have at least.
local FEWER: { [string]: number } = {
	-- The blob's swim deck is the only deck at walking level: a 6 x 6 square holds 4 at 2.5 apart.
	water_blob = 4,
}
local SITES: { string } = {}
local seen: { [string]: boolean } = {}
local function add(id: string)
	if not seen[id] then
		seen[id] = true
		table.insert(SITES, id)
	end
end
for _, id in Routes.STOP_IDS do
	if id ~= Routes.DROP_OFF and id ~= "flagpole_green" then
		add(id)
	end
end
for _, id in { "soccer_pitch", "basketball_pavilion", "tennis_court", "archery", "guitar_clearing" } do
	add(id)
end
for _, id in { "waterfront_dock", "high_dive", "water_blob", "waterslide" } do
	add(id)
end

-- Distance from (px, pz) to the box of half sizes hx, hz centred on (cx, cz); 0 inside it.
local function toBox(px: number, pz: number, cx: number, cz: number, hx: number, hz: number): number
	local dx = math.max(math.abs(px - cx) - hx, 0)
	local dz = math.max(math.abs(pz - cz) - hz, 0)
	return math.sqrt(dx * dx + dz * dz)
end

local function toProp(px: number, pz: number, p: Props.Prop): number
	local dx, dz = px - p.x, pz - p.z
	local c, s = math.cos(p.yaw), math.sin(p.yaw)
	return toBox(dx * c - dz * s, dx * s + dz * c, 0, 0, p.sx / 2, p.sz / 2)
end

-- A world point in a shell's frame (Greybox's origin, the door in its -Z wall).
local function local_(site: Sites.Site, x: number, z: number): (number, number)
	local yaw = site.yaw or 0
	local c, s = math.cos(yaw), math.sin(yaw)
	local dx, dz = x - site.x, z - site.z
	return dx * c - dz * s, dx * s + dz * c
end

local function inAnyShell(x: number, z: number): boolean
	for _, site in Sites.all() do
		local kind = Sites.shellKind(site.id)
		if kind then
			local b = Scale.BUILDINGS[kind]
			local lx, lz = local_(site, x, z)
			if math.abs(lx) < b.width / 2 + Scale.WALL and math.abs(lz) < b.depth / 2 + Scale.WALL then
				return true
			end
		end
	end
	return false
end

-- The walking-level deck part under (x, z) at height y, if any.
local function onDeck(x: number, z: number, y: number): boolean
	for _, q in Waterfront.PARTS do
		if q.deck and math.abs(q.cy + q.sy / 2 - y) < EPS and toBox(x, z, q.cx, q.cz, q.sx / 2, q.sz / 2) == 0 then
			return true
		end
	end
	return false
end

local function fmt(id: string, s: Spots.Spot): string
	return `{id} ({math.floor(s.x * 10) / 10}, {math.floor(s.z * 10) / 10})`
end

describe("Spots.forSite", function()
	it(
		"gives every site a camper is sent to, the fields and the waterfront at least 6 spots (or its stated few)",
		function()
			local short = {}
			for _, id in SITES do
				local n = #Spots.forSite(id)
				if n < (FEWER[id] or 6) then
					table.insert(short, `{id}: {n}`)
				end
			end
			expect(short).toEqual({})
		end
	)

	it("is deterministic", function()
		expect(Spots.forSite("mess_hall")).toEqual(Spots.forSite("mess_hall"))
		expect(Spots.forSite("campfire_ring")).toEqual(Spots.forSite("campfire_ring"))
	end)

	it("keeps every two spots of a site at least 2.5 apart", function()
		local bad = {}
		for _, id in SITES do
			local list = Spots.forSite(id)
			for i = 1, #list do
				for j = i + 1, #list do
					local a, b = list[i], list[j]
					if math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) < APART - EPS then
						table.insert(bad, fmt(id, a))
					end
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("puts walk-in shells' spots inside, and every other spot outside every shell", function()
		local bad = {}
		for _, id in SITES do
			local shell = Sites.shellKind(id) ~= nil
			for _, s in Spots.forSite(id) do
				if s.inside ~= shell or (not shell and inAnyShell(s.x, s.z)) then
					table.insert(bad, fmt(id, s))
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("stands inside spots on the floor, clear of furniture by 1 and of the walls by 2", function()
		local bad = {}
		for _, id in SITES do
			local kind = Sites.shellKind(id)
			if kind then
				local site, b = byId[id], Scale.BUILDINGS[kind]
				for _, s in Spots.forSite(id) do
					local lx, lz = local_(site, s.x, s.z)
					local ok = math.abs(lx) <= b.width / 2 - WALL_CLEAR + EPS
						and math.abs(lz) <= b.depth / 2 - WALL_CLEAR + EPS
						and s.y ~= nil
						and s.y == Spots.floor(id, s.x, s.z)
						and s.y >= Heightmap.height(site.x, site.z) - EPS
					for _, p in Furniture.forSite(id) do
						ok = ok and toBox(lx, lz, p.cx, p.cz, p.sx / 2, p.sz / 2) >= FURNITURE_CLEAR - EPS
					end
					if not ok then
						table.insert(bad, fmt(id, s))
					end
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("walks into every inside spot from the doorway by legs clear of the furniture", function()
		local bad = {}
		for _, id in SITES do
			local kind = Sites.shellKind(id)
			if kind then
				local site, b = byId[id], Scale.BUILDINGS[kind]
				local door = assert(Spots.doorway(id))
				local dx, dz = local_(site, door.x, door.z)
				-- The doorway is on the door's line, 3 in from the door wall's inner face (Routes' exit point).
				expect(dx).toBeCloseTo(0, EPS)
				expect(dz).toBeCloseTo(-b.depth / 2 + 3, EPS)
				for _, s in Spots.forSite(id) do
					local via = s.via or {}
					local ok = #via >= 1 and via[1].x == door.x and via[1].z == door.z
					local legs = table.clone(via)
					table.insert(legs, { x = s.x, z = s.z })
					for k = 2, #legs do
						local ax, az = local_(site, legs[k - 1].x, legs[k - 1].z)
						local bx, bz = local_(site, legs[k].x, legs[k].z)
						for t = 0, 1, 0.05 do
							local px, pz = ax + (bx - ax) * t, az + (bz - az) * t
							ok = ok and math.abs(px) < b.width / 2 and math.abs(pz) < b.depth / 2
							for _, p in Furniture.forSite(id) do
								ok = ok and toBox(px, pz, p.cx, p.cz, p.sx / 2, p.sz / 2) > 0.5
							end
						end
					end
					if not ok then
						table.insert(bad, fmt(id, s))
					end
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("keeps outside spots clear of every prop by 1.5", function()
		local bad = {}
		for _, id in SITES do
			for _, s in Spots.forSite(id) do
				if not s.inside then
					for _, p in Props.all() do
						if toProp(s.x, s.z, p) < PROP_CLEAR - EPS then
							table.insert(bad, `{fmt(id, s)} by {p.site} {p.name}`)
						end
					end
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("keeps every spot dry unless it is on a waterfront deck at that deck's top", function()
		local bad = {}
		for _, id in SITES do
			local deckSite = byId[id].water
			for _, s in Spots.forSite(id) do
				local ok = if deckSite
					then s.y ~= nil and onDeck(s.x, s.z, s.y) and Spots.floor(id, s.x, s.z) == s.y
					else Heightmap.water(s.x, s.z) == nil
				if not ok then
					table.insert(bad, fmt(id, s))
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("stands the campfire ring behind its log rows facing the fire, none near the fire", function()
		local site = byId.campfire_ring
		local bad = {}
		for _, s in Spots.forSite("campfire_ring") do
			local dx, dz = site.x - s.x, site.z - s.z
			local d = math.sqrt(dx * dx + dz * dz)
			local f = s.facing
			-- Just behind a log: within 4 of one, and further from the fire than its centre.
			local behind = false
			for _, p in Props.at("campfire_ring") do
				local r = math.sqrt((p.x - site.x) ^ 2 + (p.z - site.z) ^ 2)
				behind = behind or (toProp(s.x, s.z, p) <= 4 and d > r)
			end
			if d < FIRE_KEEP or not f or (f.x * dx + f.z * dz) / d < 0.99 or not behind then
				table.insert(bad, fmt("campfire_ring", s))
			end
		end
		expect(bad).toEqual({})
	end)

	it("stands arts & crafts spots beside a picnic table's bench side, facing it", function()
		local site = byId.arts_crafts
		local bad = {}
		for _, s in Spots.forSite("arts_crafts") do
			local ok = false
			for _, p in Furniture.forSite("arts_crafts") do
				local lx, lz = s.x - site.x, s.z - site.z
				-- Turned tables: benches along z, so their bench sides face +-x.
				local beside = math.abs(lz - p.cz) <= p.sz / 2 and math.abs(math.abs(lx - p.cx) - p.sx / 2) <= 2
				local f = s.facing
				ok = ok or (beside and f ~= nil and f.x * (p.cx - lx) > 0 and math.abs(f.z) < EPS)
			end
			if not ok then
				table.insert(bad, fmt("arts_crafts", s))
			end
		end
		expect(bad).toEqual({})
	end)

	it("keeps archers behind the shooting line, 6 in from the range's -X edge", function()
		local site = byId.archery
		for _, s in Spots.forSite("archery") do
			expect(s.x < site.x - site.w / 2 + 6).toBe(true)
			expect(s.x > site.x - site.w / 2).toBe(true)
		end
	end)

	it("stands hammock spots beside a hammock, within 3 of the line between a pair of its posts", function()
		local site = byId.hammocks
		for _, s in Spots.forSite("hammocks") do
			local near = false
			for _, dz in { -7, 0, 7 } do
				near = near or toBox(s.x, s.z, site.x, site.z + dz, 5, 0) <= 3
			end
			expect(near).toBe(true)
		end
	end)

	it("keeps field spots on their pad", function()
		for _, id in { "soccer_pitch", "basketball_pavilion", "tennis_court", "guitar_clearing", "stargazing" } do
			local site = byId[id]
			local hx, hz = Sites.halves(site)
			for _, s in Spots.forSite(id) do
				expect(math.abs(s.x - site.x) <= hx and math.abs(s.z - site.z) <= hz).toBe(true)
			end
		end
	end)

	it("stands stargazers on the deck, 0.3 over the ground", function()
		local site = byId.stargazing
		local top = Heightmap.height(site.x, site.z) + 0.3
		for _, s in Spots.forSite("stargazing") do
			expect(s.y).toBeCloseTo(top, EPS)
			expect(Spots.floor("stargazing", s.x, s.z)).toBeCloseTo(top, EPS)
		end
	end)

	it("returns no spots for a site with nothing to stand at", function()
		expect(Spots.forSite("parking_bay")).toEqual({})
	end)
end)

-- The hops a camper takes from a site's stop to a spot, as CampService's toSpot lays them.
local function hopsIn(id: string, spot: Spots.Spot): { Sites.Point }
	local via = spot.via or {}
	local first = via[1] or spot
	local route = Routes.path(0, 0, first.x, first.z, id)
	local out = { route[#route - 1], route[#route] }
	for k = 2, #via do
		table.insert(out, via[k])
	end
	if via[1] then
		table.insert(out, { x = spot.x, z = spot.z })
	end
	return out
end

describe("The walk to a spot", function()
	it(
		"never crosses water on foot: every hop from the stop is on dry ground, the site's floor or its swim lane",
		function()
			local all = {}
			for _, activity in Economy.ACTIVITIES do
				all[activity.id] = true
			end
			local bad, walked = {}, 0
			for activity in all do
				local id = assert(Sites.activitySite(activity))
				for _, s in Spots.forSite(id) do
					local hops = hopsIn(id, s)
					local wet = 0
					for k = 2, #hops do
						local a, b = hops[k - 1], hops[k]
						for t = 0, 1, 0.01 do
							local x, z = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
							if not Spots.floor(id, x, z) and Heightmap.water(x, z) then
								wet += 1
							end
						end
					end
					walked += 1
					if wet > 0 then
						table.insert(bad, `{fmt(id, s)} wet at {wet}`)
					end
				end
			end
			expect(walked > 200).toBe(true)
			expect(bad).toEqual({})
		end
	)

	it("keeps clear of everything standing on the swim dock", function()
		local bad = {}
		for _, s in Spots.forSite("waterfront_dock") do
			local hops = hopsIn("waterfront_dock", s)
			for k = 2, #hops do
				local a, b = hops[k - 1], hops[k]
				for t = 0, 1, 0.01 do
					local x, z = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
					for _, q in Waterfront.PARTS do
						local top = assert(s.y)
						local blocks = q.solid
							and not q.deck
							and q.cy - q.sy / 2 < top + 5
							and q.cy + q.sy / 2 > top + EPS
						if blocks and toBox(x, z, q.cx, q.cz, q.sx / 2, q.sz / 2) < 0.5 then
							table.insert(bad, `{fmt("waterfront_dock", s)} by {q.name}`)
						end
					end
				end
			end
		end
		expect(bad).toEqual({})
	end)
end)

-- Whether the straight hop a -> b touches water where the site's floor is not under it.
local function wetHop(id: string, a: Sites.Point, b: Sites.Point): boolean
	for t = 0, 1, 0.01 do
		local x, z = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
		if not Spots.floor(id, x, z) and Heightmap.water(x, z) then
			return true
		end
	end
	return false
end

describe("Spots.wayOut", function()
	it("goes back through every via point, last first, from the spot", function()
		for _, id in { "mess_hall", "waterfront_dock" } do
			for _, s in Spots.forSite(id) do
				local via = s.via or {}
				local back = Spots.wayOut(id, s.x, s.z, s)
				local landing = Waterfront.landing(id)
				expect(#back).toBe(#via + (if landing then 1 else 0))
				for k = 1, #via do
					expect(back[k]).toEqual(via[#via + 1 - k])
				end
				if landing then
					expect(back[#back]).toEqual(landing)
				end
			end
		end
	end)

	it("skips a shell's via points a camper turned round on the way in has not reached", function()
		local long: Spots.Spot? = nil
		for _, s in Spots.forSite("mess_hall") do
			if s.via and #s.via == 2 then
				long = s
			end
		end
		local s = assert(long)
		local via = assert(s.via)
		local mx, mz = (via[1].x + via[2].x) / 2, (via[1].z + via[2].z) / 2
		expect(Spots.wayOut("mess_hall", mx, mz, s)).toEqual({ via[1] })
	end)

	it("leaves a shell by its doorway for a camper holding no spot there", function()
		local s = Spots.forSite("mess_hall")[1]
		local back = Spots.wayOut("mess_hall", s.x, s.z)
		expect(#back).toBe(1)
		expect(back[1]).toEqual(assert(Spots.doorway("mess_hall")))
	end)

	it("stays dry from anywhere on the swim dock, whatever the camper was walking to", function()
		-- Leaving for the drop-off, for the soccer pitch, and straying to each hideout.
		local id = "waterfront_dock"
		local kerb, pitch = Cars.KERB[1], Spots.forSite("soccer_pitch")[1]
		-- The first hop from the landing of each.
		local landing = assert(Waterfront.landing(id))
		local hops = {
			Routes.path(landing.x, landing.z, kerb.x, kerb.z)[2],
			Routes.path(landing.x, landing.z, pitch.x, pitch.z, "soccer_pitch")[2],
		}
		for _, hideout in HidingSpots.spots() do
			table.insert(hops, MissingRules.walkOut(landing.x, landing.z, hideout)[2])
		end
		for _, p in hops do
			expect(wetHop(id, landing, p)).toBe(false)
		end
		local bad, seen = {}, 0
		for x = -112, -42, 2 do
			for z = -90, -20, 2 do
				if Spots.floor(id, x, z) then
					seen += 1
					local at = { x = x, z = z }
					local last: Sites.Point = at
					for _, p in Spots.wayOut(id, x, z) do
						if wetHop(id, last, p) then
							table.insert(bad, `({x}, {z}) wet on the way out`)
						end
						last = p
					end
					expect(last).toEqual(landing)
				end
			end
		end
		expect(seen > 300).toBe(true)
		expect(bad).toEqual({})
	end)

	it("takes no detour to a lane it already stands on, give or take half a stud", function()
		local id = "waterfront_dock"
		expect(#Spots.wayOut(id, -100, -52.1)).toBe(2) -- on the crossbar: the gangway turn and the landing
		expect(#Spots.wayOut(id, -104.4, -80)).toBe(3) -- on the outer arm: the crossbar's corner first
		expect(#Spots.wayOut(id, -100, -80)).toBe(4) -- off its lane: across to it first
	end)

	it("is empty where a camper walks straight off", function()
		local s = Spots.forSite("stargazing")[1]
		expect(Spots.wayOut("stargazing", s.x, s.z, s)).toEqual({})
		expect(Spots.wayOut("stargazing", s.x, s.z)).toEqual({})
	end)
end)

describe("Spots.siteAt", function()
	it("names the site whose raised floor is underfoot", function()
		for _, id in { "mess_hall", "waterfront_dock", "stargazing" } do
			local s = Spots.forSite(id)[1]
			expect(Spots.siteAt(s.x, s.z)).toBe(id)
		end
	end)
	it("is nil on the terrain", function()
		expect(Spots.siteAt(byId.soccer_pitch.x, byId.soccer_pitch.z)).toBe(nil)
		expect(Spots.siteAt(0, 0)).toBe(nil)
	end)
end)

describe("Spots.bunks", function()
	it("has a bed for every camper each slot sleeps at its top level", function()
		expect(#Seasons.CABIN_SLOTS).toBe(Economy.DEFAULT.maxCabins)
		local most = Economy.slotBeds(Economy.DEFAULT, Economy.fullLevels(Economy.DEFAULT))
		for slot, id in Seasons.CABIN_SLOTS do
			expect(#Spots.bunks(id)).toBe(most[slot])
		end
	end)
	it("gives each bed a standing spot of its own, within 9 studs of its mattress", function()
		-- The top two levels' extra beds: the corners a full lodge's back-wall bunks close off are up to 12 away.
		local open = Economy.beds(Economy.DEFAULT, 1, 2)
		for _, id in Seasons.CABIN_SLOTS do
			local taken: { [Spots.Spot]: boolean } = {}
			for i, bunk in Spots.bunks(id) do
				local reach = if i <= open then 9 else 12
				expect(taken[bunk.stand] == nil).toBe(true)
				taken[bunk.stand] = true
				expect(table.find(Spots.forSite(id), bunk.stand) ~= nil).toBe(true)
				expect(math.sqrt((bunk.x - bunk.stand.x) ^ 2 + (bunk.z - bunk.stand.z) ^ 2) <= reach).toBe(true)
			end
		end
	end)
	it("lays the mattresses over the cabin's floor, no two in one place, heads a level unit direction", function()
		for _, id in Seasons.CABIN_SLOTS do
			local bunks = Spots.bunks(id)
			for i, b in bunks do
				expect(b.y - (Spots.floor(id, b.stand.x, b.stand.z) :: number) >= 1).toBe(true)
				expect(b.head.x ^ 2 + b.head.z ^ 2).toBeCloseTo(1)
				expect(Spots.siteAt(b.x, b.z)).toBe(id)
				for j = 1, i - 1 do
					local o = bunks[j]
					expect((b.x - o.x) ^ 2 + (b.y - o.y) ^ 2 + (b.z - o.z) ^ 2 > 3 ^ 2).toBe(true)
				end
			end
		end
	end)
	it("points a sleeper's head away from the way its bed faces, turned with the cabin", function()
		local id = Seasons.CABIN_SLOTS[1]
		local yaw = 0
		for _, site in Sites.all() do
			if site.id == id then
				yaw = site.yaw or 0
			end
		end
		local n = 0
		for _, p in Furniture.forSite(id) do
			for _, s in p.spots or {} do
				if s.name ~= "Seat" then
					n += 1
					local head = Spots.bunks(id)[n].head
					expect(head.x).toBeCloseTo(-s.faceX * math.cos(yaw) - s.faceZ * math.sin(yaw))
					expect(head.z).toBeCloseTo(s.faceX * math.sin(yaw) - s.faceZ * math.cos(yaw))
				end
			end
		end
		expect(#Spots.bunks(id)).toBe(n)
	end)
	it("is empty where nobody sleeps, and the same table each call", function()
		expect(#Spots.bunks("soccer_pitch")).toBe(0)
		expect(#Spots.bunks("mess_hall")).toBe(0)
		expect(#Spots.bunks("nowhere")).toBe(0)
		expect(Spots.bunks("lodge_1") == Spots.bunks("lodge_1")).toBe(true)
	end)
end)

describe("Spots.beside", function()
	it("is within a counselor's reach of a fight between any two spots on any raised floor", function()
		local far, floors = {}, 0
		for _, site in Sites.all() do
			local spots = Spots.forSite(site.id)
			for _, a in spots do
				for _, b in spots do
					local x, z = (a.x + b.x) / 2, (a.z + b.z) / 2
					local near = (a.x - b.x) ^ 2 + (a.z - b.z) ^ 2 <= Fights.FIGHT_RANGE ^ 2
					if near and Spots.siteAt(x, z) == site.id then
						floors += 1
						local by = Spots.beside(site.id, x, z, Fights.GATHER_RING, Fights.COUNSELOR_RANGE)
						if (by.x - x) ^ 2 + (by.z - z) ^ 2 > Fights.COUNSELOR_RANGE ^ 2 then
							table.insert(far, `{site.id} ({x}, {z})`)
						end
					end
				end
			end
		end
		expect(floors > 0).toBe(true)
		expect(far).toEqual({})
	end)
	it("is the nearest spot from gap to reach off", function()
		local s = Spots.forSite("waterfront_dock")[1]
		local by = Spots.beside("waterfront_dock", s.x, s.z, 6, 16)
		local byD = math.sqrt((by.x - s.x) ^ 2 + (by.z - s.z) ^ 2)
		expect(byD >= 6 and byD <= 16).toBe(true)
		for _, other in Spots.forSite("waterfront_dock") do
			local d = math.sqrt((other.x - s.x) ^ 2 + (other.z - s.z) ^ 2)
			expect(d < 6 or d >= byD).toBe(true)
		end
	end)
	it("is the spot closest to gap off when none is from gap to reach", function()
		-- The water blob's few spots stand close together: none is 6 to 16 off its first.
		local s = Spots.forSite("water_blob")[1]
		local by = Spots.beside("water_blob", s.x, s.z, Fights.GATHER_RING, Fights.COUNSELOR_RANGE)
		local byD = math.sqrt((by.x - s.x) ^ 2 + (by.z - s.z) ^ 2)
		expect(byD < Fights.GATHER_RING).toBe(true)
		for _, other in Spots.forSite("water_blob") do
			local d = math.sqrt((other.x - s.x) ^ 2 + (other.z - s.z) ^ 2)
			expect(math.abs(d - Fights.GATHER_RING) >= math.abs(byD - Fights.GATHER_RING)).toBe(true)
		end
	end)
	it("throws for a site with no standing spots", function()
		expect(function()
			Spots.beside("nowhere", 0, 0, 6, 16)
		end).toThrow()
	end)
end)

describe("Spots.openBeside", function()
	it("is gap off on the side the counselor comes from, over open ground", function()
		local at = byId.soccer_pitch
		local x, z = Spots.openBeside(at.x, at.z, at.x, at.z + 50, 6)
		expect(x).toBeCloseTo(at.x)
		expect(z).toBeCloseTo(at.z + 6)
	end)
	it("goes round to dry ground from a side that is water or a floor", function()
		local office = byId.camp_office
		-- Just outside the office's east wall, coming from its far side.
		local wx = office.x
		while Spots.siteAt(wx, office.z) do
			wx += 0.5
		end
		local x, z = Spots.openBeside(wx + 1, office.z, office.x - 40, office.z, 6)
		expect(Spots.siteAt(x, z)).toBe(nil)
		expect(Spots.openHop(x, z, wx + 1, office.z)).toBe(true)
		expect(math.sqrt((x - wx - 1) ^ 2 + (z - office.z) ^ 2)).toBeCloseTo(6)
	end)
	it("is the fight's own point when no side is open", function()
		local x, z = Spots.openBeside(-85, -70, 0, 0, 6)
		expect(x).toBe(-85)
		expect(z).toBe(-70)
	end)
end)

describe("Spots.openBeside on the footbridge", function()
	it("stands the counselor on the deck, not in the fight", function()
		local deck = assert(Treads.DECKS.welcome_bridge)
		local fx, fz = (deck.from.x + deck.to.x) / 2, deck.from.z
		for _, from in { { -40, 0 }, { 40, 0 }, { 0, 40 } } do
			local x, z = Spots.openBeside(fx, fz, fx + from[1], fz + from[2], 6)
			expect(math.sqrt((x - fx) ^ 2 + (z - fz) ^ 2)).toBeCloseTo(6)
			expect(Treads.height(x, z) ~= nil or Heightmap.water(x, z) == nil).toBe(true)
			expect(Spots.openHop(x, z, fx, fz)).toBe(true)
		end
	end)
end)

describe("Spots.openHop", function()
	it("is true over the soccer pitch", function()
		local at = byId.soccer_pitch
		expect(Spots.openHop(at.x, at.z, at.x + 6, at.z)).toBe(true)
		expect(Spots.openHop(at.x, at.z, at.x, at.z)).toBe(true)
	end)
	it("is false over water, onto a deck and through a walk-in shell", function()
		local landing = assert(Waterfront.landing("waterfront_dock"))
		local s = Spots.forSite("waterfront_dock")[1]
		expect(Heightmap.water(-85, -70) ~= nil).toBe(true)
		expect(Spots.siteAt(-85, -70)).toBe(nil)
		expect(Spots.openHop(-85, -70, -85, -70)).toBe(false)
		expect(Spots.openHop(landing.x + 4, landing.z, s.x, s.z)).toBe(false)
		-- Dry ground right through the camp office, so only its floor can stop the walk.
		local office = byId.camp_office
		for dx = -40, 40 do
			expect(Heightmap.water(office.x + dx, office.z)).toBe(nil)
		end
		expect(Spots.siteAt(office.x - 40, office.z)).toBe(nil)
		expect(Spots.siteAt(office.x + 40, office.z)).toBe(nil)
		expect(Spots.openHop(office.x - 40, office.z, office.x + 40, office.z)).toBe(false)
	end)
	it("is true along the footbridge and off its end, false over its rail", function()
		local deck = assert(Treads.DECKS.welcome_bridge)
		local x, z = (deck.from.x + deck.to.x) / 2, deck.from.z
		expect(Heightmap.water(x, z) ~= nil).toBe(true)
		expect(Spots.openHop(x - 3, z, x + 3, z)).toBe(true)
		expect(Spots.openHop(deck.to.x - 2, z, deck.to.x + 4, z)).toBe(true)
		expect(Spots.openHop(x, z, x, z + deck.width)).toBe(false)
	end)
	it("is true up and down a flight, false over its side", function()
		for _, f in Treads.FLIGHTS do
			local length = math.sqrt((f.high.x - f.low.x) ^ 2 + (f.high.z - f.low.z) ^ 2)
			local ux, uz = (f.high.x - f.low.x) / length, (f.high.z - f.low.z) / length
			local x, z = (f.low.x + f.high.x) / 2, (f.low.z + f.high.z) / 2
			expect(Spots.openHop(x - ux * 3, z - uz * 3, x + ux * 3, z + uz * 3)).toBe(true)
			local side = f.width / 2 + 3
			local drop = (Treads.height(x, z) :: number) - Heightmap.height(x - uz * side, z + ux * side)
			if math.abs(drop) > 4 then
				expect(Spots.openHop(x, z, x - uz * side, z + ux * side)).toBe(false)
			end
		end
	end)
end)

describe("Spots.floor", function()
	it("is nil off a site's raised floor and on the ground of an open site", function()
		local hall = byId.mess_hall
		expect(Spots.floor("mess_hall", hall.x + hall.w, hall.z)).toBe(nil)
		expect(Spots.floor("soccer_pitch", byId.soccer_pitch.x, byId.soccer_pitch.z)).toBe(nil)
		expect(Spots.floor("waterfront_dock", byId.waterfront_dock.x, byId.waterfront_dock.z - 200)).toBe(nil)
	end)

	it("covers the whole shell, walls included, so a walker steps up at the door", function()
		local hall = byId.mess_hall
		local door = assert(Spots.doorway("mess_hall"))
		local y = Spots.floor("mess_hall", hall.x, hall.z)
		expect(y ~= nil).toBe(true)
		expect(Spots.floor("mess_hall", door.x, door.z)).toBe(y)
	end)
end)

describe("Spots.doorway", function()
	it("is nil for a site without a walk-in shell", function()
		expect(Spots.doorway("campfire_ring")).toBe(nil)
	end)
end)

-- A lodge's four sites, and the frame of its room: the front wall's inner face is half the full depth in, and each
-- level's back wall stands its depth further back (Greybox.lodge).
local LODGES = { "lodge_1", "lodge_2", "lodge_3", "lodge_4" }
local BEDS = Economy.DEFAULT.lodgeBeds
local FRONT = -Scale.BUILDINGS.lodge.depth / 2
local SIDE = Scale.BUILDINGS.lodge.width / 2
local BODY = 1 -- a standing player's half width

local function backFace(beds: number): number
	return FRONT + Scale.lodgeShell(beds).depth
end

local function world(site: Sites.Site, lx: number, lz: number): (number, number)
	local yaw = site.yaw or 0
	local c, s = math.cos(yaw), math.sin(yaw)
	return site.x + lx * c + lz * s, site.z - lx * s + lz * c
end

describe("A lodge's spots at each of its levels", function()
	it("are the lodge's spots that stand in that level's room, clear of its back wall by 2", function()
		for _, id in LODGES do
			for _, beds in BEDS do
				local want = {}
				for _, s in Spots.forSite(id) do
					local _, lz = local_(byId[id], s.x, s.z)
					if lz <= backFace(beds) - WALL_CLEAR + EPS then
						table.insert(want, s)
					end
				end
				local got = Spots.forSite(id, beds)
				expect(#got).toBe(#want)
				for i, s in got do
					expect(s == want[i]).toBe(true) -- the same spot, so one held before an upgrade is still held
				end
			end
		end
	end)
	it("are all of them without beds, or at the top level", function()
		for _, id in LODGES do
			expect(#Spots.forSite(id, BEDS[#BEDS])).toBe(#Spots.forSite(id))
		end
	end)
	it("are enough for every camper the level sleeps", function()
		for _, id in LODGES do
			for _, beds in BEDS do
				expect(#Spots.forSite(id, beds) >= beds).toBe(true)
			end
		end
	end)
	it("don't depend on beds at a site that has no levels", function()
		for _, id in { "cabin_1", "mess_hall", "soccer_pitch" } do
			expect(Spots.forSite(id, 3)).toEqual(Spots.forSite(id))
			expect(Spots.bunks(id, 3) == Spots.bunks(id)).toBe(true)
		end
	end)
	it("beds the level's campers where the top level's first bunks are, each with a stand in the room", function()
		for _, id in LODGES do
			local all = Spots.bunks(id)
			for _, beds in BEDS do
				local bunks = Spots.bunks(id, beds)
				local stands = Spots.forSite(id, beds)
				local taken: { [Spots.Spot]: boolean } = {}
				expect(#bunks).toBe(beds)
				expect(Spots.bunks(id, beds) == bunks).toBe(true)
				for i, bunk in bunks do
					local top = all[i]
					expect({ bunk.x, bunk.y, bunk.z }).toEqual({ top.x, top.y, top.z })
					expect(bunk.head).toEqual(top.head)
					expect(bunk.stand == top.stand).toBe(true) -- kept through an upgrade
					expect(table.find(stands, bunk.stand) ~= nil).toBe(true)
					expect(taken[bunk.stand]).toBe(nil)
					taken[bunk.stand] = true
					expect(math.sqrt((bunk.x - bunk.stand.x) ^ 2 + (bunk.z - bunk.stand.z) ^ 2) <= 12).toBe(true)
				end
			end
		end
	end)
	it("stands a counselor by a fight anywhere in the room without leaving it", function()
		for _, id in LODGES do
			for _, beds in BEDS do
				local far = {}
				for _, a in Spots.forSite(id, beds) do
					local by = Spots.beside(id, a.x, a.z, Fights.GATHER_RING, Fights.COUNSELOR_RANGE, beds)
					local reach = (by.x - a.x) ^ 2 + (by.z - a.z) ^ 2 <= Fights.COUNSELOR_RANGE ^ 2
					if not reach or table.find(Spots.forSite(id, beds), by) == nil then
						table.insert(far, fmt(id, a))
					end
				end
				expect(far).toEqual({})
			end
		end
	end)
end)

describe("Spots.rebuilt", function()
	-- Where a player at (lx, y over the floor, lz) is put when the lodge is rebuilt with `beds`, in its frame.
	local function moved(id: string, beds: number, lx: number, lz: number, y: number?): { number }?
		local site = byId[id]
		local x, z = world(site, lx, lz)
		local floor = Spots.floor(id, Spots.forSite(id)[1].x, Spots.forSite(id)[1].z) :: number
		local to = Spots.rebuilt(id, beds, x, floor + (y or 3), z)
		if not to then
			return nil
		end
		return { local_(site, to.x, to.z) }
	end
	local function expectAt(got: { number }?, lx: number, lz: number)
		local at = assert(got, "left where it was")
		expect(at[1]).toBeCloseTo(lx, EPS)
		expect(at[2]).toBeCloseTo(lz, EPS)
	end
	local function each(check: (id: string, beds: number) -> ())
		for _, id in LODGES do
			for _, beds in BEDS do
				check(id, beds)
			end
		end
	end

	it("leaves a player free on the floor of the room", function()
		each(function(id, beds)
			expect(moved(id, beds, 0, backFace(beds) - BODY)).toBe(nil)
			expect(moved(id, beds, 0, FRONT + 2)).toBe(nil)
			for _, s in Spots.forSite(id, beds) do
				expect(Spots.rebuilt(id, beds, s.x, s.y :: number + 3, s.z)).toBe(nil)
			end
		end)
	end)
	it("brings a player caught in the back wall to the aisle, in front of the wall", function()
		each(function(id, beds)
			local face = backFace(beds)
			for _, lz in { face - 0.5, face + 0.5, face + 1.5 } do
				expectAt(moved(id, beds, 10, lz), 0, face - BODY)
			end
		end)
	end)
	it("brings a player caught in a side wall to the aisle at the same depth", function()
		each(function(id, beds)
			for _, side in { -1, 1 } do
				expectAt(moved(id, beds, side * (SIDE + 0.5), backFace(beds) - 3), 0, backFace(beds) - 3)
			end
		end)
	end)
	it("brings a player caught in a bunk to the aisle at the same depth", function()
		each(function(id, beds)
			for _, p in Furniture.forSite(id, beds) do
				expectAt(moved(id, beds, p.cx, p.cz), 0, p.cz)
			end
		end)
	end)
	it("leaves a player outside the walls", function()
		each(function(id, beds)
			local face = backFace(beds)
			expect(moved(id, beds, 0, face + Scale.WALL + BODY)).toBe(nil)
			expect(moved(id, beds, SIDE + Scale.WALL + BODY, face - 3)).toBe(nil)
			expect(moved(id, beds, 0, FRONT - Scale.WALL - 2)).toBe(nil)
		end)
	end)
	it("leaves a player on the roof or the balcony", function()
		each(function(id, beds)
			local ceiling = Scale.lodgeShell(beds).ceiling
			expect(moved(id, beds, 10, backFace(beds), ceiling + 3)).toBe(nil)
			expect(moved(id, beds, 17, FRONT - 3, ceiling)).toBe(nil)
		end)
	end)
	it("leaves a position that is no number, and a site that is no lodge", function()
		expect(Spots.rebuilt("lodge_1", 4, 0 / 0, 0 / 0, 0 / 0)).toBe(nil)
		expect(Spots.rebuilt("cabin_1", 3, byId.cabin_1.x, 0, byId.cabin_1.z)).toBe(nil)
	end)
	it("always puts a player somewhere it would leave them", function()
		each(function(id, beds)
			local site = byId[id]
			local y = Spots.floor(id, Spots.forSite(id)[1].x, Spots.forSite(id)[1].z) :: number + 3
			local bad = 0
			for lx = -SIDE - 2, SIDE + 2, 0.5 do
				for lz = FRONT, backFace(beds) + 3, 0.5 do
					local x, z = world(site, lx, lz)
					local to = Spots.rebuilt(id, beds, x, y, z)
					if to and Spots.rebuilt(id, beds, to.x, y, to.z) then
						bad += 1
					end
				end
			end
			expect(bad).toBe(0)
		end)
	end)
end)
