--!strict
-- A camper's trip on a water toy: the swim out to it, and each turn from its waiting spot up to the launch, through the
-- ride and back. Held to the valley and to Waterfront's parts, so a reshaped lake or tower keeps these honest.
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local MissingRules = require("../src/shared/MissingRules")
local Routes = require("../src/shared/Routes")
local Spots = require("../src/shared/Spots")
local ToyMotion = require("../src/shared/ToyMotion")
local ToyTrip = require("../src/shared/ToyTrip")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local W = Heightmap.LAKE_WATER_Y
local SPEED = 8
local DT = 1 / 30
local EPS = 1e-6
local ACROSS = { "high_dive", "water_blob", "waterslide" }
local SWIM_Y = W - ToyMotion.DEFAULT.dip

local function dist(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

local function waiting(site: string): { Spots.Spot }
	local out = {}
	for _, spot in Spots.forSite(site) do
		if ToyTrip.queues(site, spot.x) then
			table.insert(out, spot)
		end
	end
	return out
end

-- Every turn of every toy: each of its rides from each spot its riders wait at.
local function turns(visit: (site: string, spot: Spots.Spot, turn: ToyTrip.Turn, ride: number) -> ())
	for site, rides in ToyMotion.BY_SITE do
		for _, spot in waiting(site) do
			for ride = 1, #rides do
				visit(site, spot, ToyTrip.turn(site, spot, ride, SPEED), ride)
			end
		end
	end
end

-- Points a stud or less apart along a lane.
local function along(lane: { ToyTrip.Point }): { ToyTrip.Point }
	local out = {}
	for i = 2, #lane do
		local a, b = lane[i - 1], lane[i]
		local n = math.ceil(dist(a.x, a.z, b.x, b.z))
		for k = 0, n do
			table.insert(out, { x = a.x + (b.x - a.x) * k / n, z = a.z + (b.z - a.z) * k / n })
		end
	end
	return out
end

describe("ToyTrip.lane", function()
	it("leads to the toys across the water and to no other site", function()
		for _, site in ACROSS do
			expect(#ToyTrip.lane(site) >= 3).toBe(true)
		end
		expect(ToyTrip.lane("waterfront_dock")).toEqual({})
		expect(ToyTrip.lane("campfire_ring")).toEqual({})
	end)

	it("starts on dry shore, a dry walk from the site's stop", function()
		for _, site in ACROSS do
			local shore = ToyTrip.lane(site)[1]
			local route = Routes.path(0, 0, shore.x, shore.z, site)
			for _, p in along({ route[#route - 1], route[#route] }) do
				expect(`{site} {Heightmap.water(p.x, p.z)}`).toBe(`{site} nil`)
			end
		end
	end)

	it("goes to the shore clear of the dock's gangway", function()
		for _, site in ACROSS do
			local shore = ToyTrip.lane(site)[1]
			local route = Routes.path(0, 0, shore.x, shore.z, site)
			for _, p in along({ route[#route - 1], route[#route] }) do
				local y = Heightmap.height(p.x, p.z)
				for _, q in Waterfront.PARTS do
					local inside = math.abs(p.x - q.cx) < q.sx / 2 and math.abs(p.z - q.cz) < q.sz / 2
					if q.solid and inside and q.cy - q.sy / 2 < y + 5 and q.cy + q.sy / 2 > y + EPS then
						error(`{site}: through {q.site} {q.name} at {p.x}, {p.z}`)
					end
				end
			end
		end
	end)

	it("swims in clear water: no solid part of any site within 1.5 of the line but the ladder it ends at", function()
		local bad = {}
		for _, site in ACROSS do
			local lane = ToyTrip.lane(site)
			for _, p in along(lane) do
				local y = ToyTrip.height(site, p.x, p.z)
				for _, q in Waterfront.PARTS do
					local dx = math.max(math.abs(p.x - q.cx) - q.sx / 2, 0)
					local dz = math.max(math.abs(p.z - q.cz) - q.sz / 2, 0)
					local over = q.cy - q.sy / 2 < (y or -math.huge) + 5 and q.cy + q.sy / 2 > (y or math.huge) + EPS
					local own = q.site == site and (q.climb or q.deck)
					if q.solid and over and not own and dx * dx + dz * dz < 1.5 ^ 2 then
						bad[`{site} by {q.site} {q.name}`] = true
					end
				end
			end
		end
		expect(bad :: any).toEqual({})
	end)

	it("stays inside the fence, so nobody on it counts as missing", function()
		for _, site in ACROSS do
			for _, p in along(ToyTrip.lane(site)) do
				expect(MissingRules.stage(p.x, p.z) ~= "outside").toBe(true)
			end
		end
	end)
end)

describe("ToyTrip.height", function()
	it("carries a swimmer at the surface, wades it in the shallows and walks it on dry ground", function()
		local swum, dry = 0, 0
		for _, site in ACROSS do
			for _, p in along(ToyTrip.lane(site)) do
				local y, ground = ToyTrip.height(site, p.x, p.z), Heightmap.height(p.x, p.z)
				if Heightmap.water(p.x, p.z) then
					expect(y).toBeCloseTo(math.max(SWIM_Y, ground))
					swum += 1
				else
					expect(y).toBeCloseTo(ground)
					dry += 1
				end
			end
		end
		expect(swum > 100 and dry > 10).toBe(true)
	end)

	it("is nil off the lane and for a site without one", function()
		expect(ToyTrip.height("high_dive", -110, -120)).toBe(nil)
		expect(ToyTrip.height("waterfront_dock", -110, -94)).toBe(nil)
	end)
end)

describe("ToyTrip.onLane", function()
	it("is true on every lane, false on shore, on a waiting deck and in open water", function()
		for _, site in ACROSS do
			local lane = ToyTrip.lane(site)
			local a, b = lane[1], lane[2]
			expect(ToyTrip.onLane((a.x + b.x) / 2, (a.z + b.z) / 2)).toBe(true)
			for _, spot in Spots.forSite(site) do
				expect(ToyTrip.onLane(spot.x, spot.z)).toBe(false)
			end
		end
		expect(ToyTrip.onLane(-44, -55)).toBe(false)
		expect(ToyTrip.onLane(-110, -120)).toBe(false)
	end)
end)

describe("ToyTrip.wayBack", function()
	it("returns along the lane from any point of it to the shore, never cutting across", function()
		for _, site in ACROSS do
			local lane = ToyTrip.lane(site)
			for i = 2, #lane do
				local a, b = lane[i - 1], lane[i]
				local back = ToyTrip.wayBack(site, (a.x + b.x) / 2, (a.z + b.z) / 2)
				if i < #lane then
					expect(#back).toBe(i - 1)
				else -- one more from the deck at its end: back to the ladder first
					expect(#back >= i - 1).toBe(true)
				end
				for k = 1, i - 1 do
					expect(back[#back + 1 - k]).toEqual(lane[k])
				end
			end
		end
	end)

	it("takes the whole lane from a waiting spot", function()
		for _, site in ACROSS do
			for _, spot in Spots.forSite(site) do
				local back, lane = ToyTrip.wayBack(site, spot.x, spot.z), ToyTrip.lane(site)
				expect(back[#back]).toEqual(lane[1])
				expect(#back >= #lane - 1).toBe(true)
			end
		end
	end)
end)

describe("ToyTrip.queues", function()
	it("has everyone at an offshore toy or the slide queue, and at the dock only the low dive's arm", function()
		for _, site in ACROSS do
			expect(#waiting(site)).toBe(#Spots.forSite(site))
		end
		local n = #waiting("waterfront_dock")
		expect(n >= 20 and n < #Spots.forSite("waterfront_dock")).toBe(true)
		expect(ToyTrip.queues("campfire_ring", 0)).toBe(false)
	end)
end)

describe("ToyTrip.turn", function()
	it("starts and ends standing on the rider's own waiting spot", function()
		turns(function(_, spot, turn)
			for _, t in { 0, turn.seconds, turn.seconds + 5 } do
				local p = ToyTrip.at(turn, t)
				expect(dist(p.x, p.z, spot.x, spot.z) < 1e-3).toBe(true)
				expect(p.y).toBeCloseTo(spot.y :: number)
			end
		end)
	end)

	it("moves without a jump: never faster than its ride, and at walking speed on foot and in the water", function()
		turns(function(site, _, turn)
			local last, lastOn = ToyTrip.at(turn, 0)
			for t = DT, turn.seconds, DT do
				local p, on = ToyTrip.at(turn, t)
				local flat = dist(p.x, p.z, last.x, last.z)
				if on ~= "toy" and lastOn ~= "toy" then
					-- The bank stands about a stud over the water's edge: one step up or down there.
					local bank = (Heightmap.water(p.x, p.z) == nil) ~= (Heightmap.water(last.x, last.z) == nil)
					local rise = if bank then 1.1 else 1.2 * SPEED * DT
					expect(flat <= SPEED * DT + 1e-3 and math.abs(p.y - last.y) <= rise).toBe(true)
				else
					local moved = math.sqrt(flat ^ 2 + (p.y - last.y) ^ 2)
					if moved > 75 * DT then
						error(`{site} jumps {moved} at {t}`)
					end
				end
				last, lastOn = p, on
			end
		end)
	end)

	it("rides the toy's own motion from launch to splash", function()
		turns(function(site, _, turn, ride)
			local m = ToyMotion.BY_SITE[site][ride]
			local d = ToyMotion.duration(ToyMotion.DEFAULT, m)
			expect(turn.splash - turn.launch).toBeCloseTo(d)
			for _, u in { 0, 0.3, 0.7, 0.999 } do
				local p, on = ToyTrip.at(turn, turn.launch + u * d)
				local want = ToyMotion.position(ToyMotion.DEFAULT, m, u * d)
				expect(dist(p.x, p.z, want.x, want.z) < 1e-3 and math.abs(p.y - want.y) < 1e-3).toBe(true)
				expect(on).toBe("toy")
			end
		end)
	end)

	it("touches water only on the toy or swimming, and never walks in it", function()
		turns(function(site, _, turn)
			local swam = false
			for t = 0, turn.seconds, DT do
				local p, on = ToyTrip.at(turn, t)
				local water = Heightmap.water(p.x, p.z)
				if on == "water" then
					swam = true
					expect(t >= turn.splash - EPS).toBe(true)
				elseif on == "foot" and water and p.y < water then
					error(`{site} on foot in the water at {t}`)
				end
			end
			expect(swam).toBe(true)
		end)
	end)

	it("passes through no deck, tower, rail or board", function()
		local bad = {}
		turns(function(site, _, turn)
			for t = 0, turn.seconds, DT do
				local p = ToyTrip.at(turn, t)
				for _, q in Waterfront.PARTS do
					-- A ladder is climbed through its rungs; the chute's plan box is not built.
					if q.solid and not q.climb then
						local inside = math.abs(p.x - q.cx) < q.sx / 2 - 0.01
							and math.abs(p.z - q.cz) < q.sz / 2 - 0.01
							and q.cy + q.sy / 2 > p.y + 0.05
							and q.cy - q.sy / 2 < p.y + 4
						if inside then
							bad[`{site} in {q.site} {q.name}`] = true
						end
					end
				end
			end
		end)
		expect(bad :: any).toEqual({})
	end)

	it("is over within half a minute, so a bell or the ride home waits no longer", function()
		turns(function(site, _, turn)
			if turn.seconds > 30 then
				error(`{site} {turn.seconds}`)
			end
		end)
	end)
end)

describe("ToyTrip.clears", function()
	it("keeps one rider at a time on each toy and riders apart on the way up, whoever follows whom", function()
		for site, rides in ToyMotion.BY_SITE do
			local spots = waiting(site)
			local near, far = spots[1], spots[1]
			for _, spot in spots do
				local foot = ToyTrip.turn(site, spot, 1, SPEED).foot
				near = if foot < ToyTrip.turn(site, near, 1, SPEED).foot then spot else near
				far = if foot > ToyTrip.turn(site, far, 1, SPEED).foot then spot else far
			end
			for _, order in { { near, far }, { far, near }, { near, near } } do
				for i = 1, #rides do
					for j = 1, #rides do
						local first = ToyTrip.turn(site, order[1], i, SPEED)
						local second = ToyTrip.turn(site, order[2], j, SPEED)
						-- The soonest the second may set off after the first did.
						local start = math.max(ToyTrip.clears(first) - second.foot, 0)
						if i == j then
							expect(start + second.board >= first.splash - EPS).toBe(true)
						end
						for t = start + second.foot, first.launch, DT do
							local a, b = ToyTrip.at(first, t), ToyTrip.at(second, t - start)
							local apart = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
							if apart < 3 then
								error(`{site} riders {i}, {j} {apart} apart`)
							end
						end
					end
				end
			end
		end
	end)
end)
