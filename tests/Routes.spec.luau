--!strict
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Props = require("../src/shared/Props")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Treads = require("../src/shared/Treads")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

type Point = Sites.Point

local byId: { [string]: Sites.Site } = {}
for _, site in Sites.all() do
	byId[site.id] = site
end

-- The camper stops CampService sends campers between: every activity, every cabin slot and the drop-off.
local function siteIdAt(p: Point): string
	for _, site in Sites.all() do
		if site.w > 0 and site.x == p.x and site.z == p.z then
			return site.id
		end
	end
	error(`no site at {p.x}, {p.z}`)
end
local STOPS: { string } = { Routes.DROP_OFF }
for _, p in Sites.ACTIVITIES do
	table.insert(STOPS, siteIdAt(p))
end
local HOMES: { string } = {}
for _, p in Sites.CABINS do
	table.insert(STOPS, siteIdAt(p))
	table.insert(HOMES, siteIdAt(p))
end
table.sort(STOPS)

local function dist(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Each leg of a route: consecutive waypoints.
local function legs(route: { Point }): { { Point } }
	local out = {}
	for i = 1, #route - 1 do
		table.insert(out, { route[i], route[i + 1] })
	end
	return out
end

-- Every route between two different camper stops, built on first use.
type Route = { from: string, to: string, route: { Point } }
local cached: { Route }? = nil
local function allRoutes(): { Route }
	if cached == nil then
		local out: { Route } = {}
		for _, a in STOPS do
			for _, b in STOPS do
				if a ~= b then
					table.insert(out, { from = a, to = b, route = Routes.between(a, b) })
				end
			end
		end
		cached = out
	end
	return cached :: { Route }
end

-- A walk-in shell's outer walls as a rectangle, its door facing and its door's half width.
type Shell =
	{ id: string, xMin: number, xMax: number, zMin: number, zMax: number, fx: number, fz: number, half: number }
local SHELLS: { Shell } = {}
for _, site in Sites.all() do
	local kind = Sites.shellKind(site.id)
	if kind then
		local shell = Scale.BUILDINGS[kind]
		local hx, hz = shell.width / 2 + Scale.WALL, shell.depth / 2 + Scale.WALL
		if math.abs(math.sin(site.yaw or 0)) > 0.7 then
			hx, hz = hz, hx
		end
		local yaw = site.yaw or 0
		table.insert(SHELLS, {
			id = site.id,
			xMin = site.x - hx,
			xMax = site.x + hx,
			zMin = site.z - hz,
			zMax = site.z + hz,
			fx = -math.sin(yaw),
			fz = -math.cos(yaw),
			half = Scale.doorSize(shell.door or "single").width / 2,
		})
	end
end

local function inside(s: Shell, p: Point): boolean
	return p.x > s.xMin and p.x < s.xMax and p.z > s.zMin and p.z < s.zMax
end

-- Every point where a -> b enters or leaves the rectangle, sampled finely.
local function crossings(s: Shell, a: Point, b: Point): { Point }
	local out = {}
	if
		math.max(a.x, b.x) < s.xMin
		or math.min(a.x, b.x) > s.xMax
		or math.max(a.z, b.z) < s.zMin
		or math.min(a.z, b.z) > s.zMax
	then
		return out
	end
	local n = math.max(1, math.ceil(dist(a, b) / 0.05))
	local was = inside(s, a)
	for k = 1, n do
		local p = { x = a.x + (b.x - a.x) * k / n, z = a.z + (b.z - a.z) * k / n }
		local now = inside(s, p)
		if now ~= was then
			table.insert(out, p)
		end
		was = now
	end
	return out
end

-- Whether p is in the doorway of s: on its door wall, within the door's width of its middle.
local function inDoorway(s: Shell, p: Point): boolean
	local site = byId[s.id]
	local along = (p.x - site.x) * s.fx + (p.z - site.z) * s.fz
	local side = (p.x - site.x) * -s.fz + (p.z - site.z) * s.fx
	local reach = math.abs((s.xMax - s.xMin) * s.fx + (s.zMax - s.zMin) * s.fz) / 2
	return math.abs(along - reach) < 0.2 and math.abs(side) <= s.half
end

-- The bridges over water.
local BRIDGES: { Sites.Site } = {}
for _, site in Sites.all() do
	if site.kind == "bridge" then
		table.insert(BRIDGES, site)
	end
end
local function onBridge(p: Point): boolean
	for _, b in BRIDGES do
		local hx, hz = Sites.halves(b)
		if math.abs(p.x - b.x) <= hx and math.abs(p.z - b.z) <= hz then
			return true
		end
	end
	return false
end

local function samples(a: Point, b: Point, step: number): { Point }
	local n = math.max(1, math.ceil(dist(a, b) / step))
	local out = {}
	for k = 0, n do
		table.insert(out, { x = a.x + (b.x - a.x) * k / n, z = a.z + (b.z - a.z) * k / n })
	end
	return out
end

-- Whether a leg runs along one built strip: both ends on its centreline.
local function alongStrip(a: Point, b: Point): boolean
	for _, s in Paths.BUILT do
		if Paths.pointToSegment(a.x, a.z, s.a, s.b) < 2 and Paths.pointToSegment(b.x, b.z, s.a, s.b) < 2 then
			return true
		end
	end
	return false
end

-- Whether p is on the built network: within half a strip's width (and half a stud) of its centreline.
local function onStrip(p: Point): boolean
	for _, s in Paths.BUILT do
		if Paths.pointToSegment(p.x, p.z, s.a, s.b) <= s.width / 2 + 0.5 then
			return true
		end
	end
	return false
end

describe("Routes stops", function()
	it("has a stop for the drop-off, every activity and every cabin slot", function()
		expect(#STOPS).toBe(1 + 15 + 12)
		for _, id in STOPS do
			local p = Routes.stop(id)
			expect(type(p.x)).toBe("number")
			expect(type(p.z)).toBe("number")
		end
		local drop = Routes.stop(Routes.DROP_OFF)
		expect(drop.x).toBe(Paths.DROP_OFF.x)
		expect(drop.z).toBe(Paths.DROP_OFF.z)
	end)
	it("lists every camper stop in STOP_IDS", function()
		local listed: { [string]: boolean } = {}
		for _, id in Routes.STOP_IDS do
			listed[id] = true
		end
		for _, id in STOPS do
			expect(listed[id]).toBe(true)
		end
	end)
	it("stands every stop on the built network", function()
		for _, id in Routes.STOP_IDS do
			local p = Routes.stop(id)
			if not onStrip(p) then
				error(`{id}'s stop {p.x}, {p.z} is off the paths`)
			end
		end
	end)
	it("stands a walk-in's stop on its door leg's porch end", function()
		local doors = 0
		for _, door in Paths.DOORS do
			if table.find(Routes.STOP_IDS, door.id) then
				doors += 1
				local p = Routes.stop(door.id)
				expect(p.x == door.start.x and p.z == door.start.z).toBe(true)
			end
		end
		expect(doors >= 12).toBe(true)
	end)
	it("stands an open site's stop at the network point nearest its pad's middle", function()
		for _, id in Routes.STOP_IDS do
			local site = byId[id]
			if site and not Sites.shellKind(id) then
				local nearest = math.huge
				for _, s in Paths.BUILT do
					nearest = math.min(nearest, Paths.pointToSegment(site.x, site.z, s.a, s.b))
				end
				expect(dist(Routes.stop(id), site)).toBeCloseTo(nearest, 1e-6)
			end
		end
	end)
	it("rejects an unknown site", function()
		expect(function()
			Routes.stop("nowhere")
		end).toThrow("no stop")
		expect(function()
			Routes.between("nowhere", Routes.DROP_OFF)
		end).toThrow("no stop")
	end)
end)

describe("Routes.between", function()
	it("connects every pair of camper stops, from the one stop to the other", function()
		for _, r in allRoutes() do
			local route = r.route
			local a, b = Routes.stop(r.from), Routes.stop(r.to)
			-- The swim-up sites (high dive, water blob) share the swim dock's stop, the dock trail's end: no walk between.
			local dock = { waterfront_dock = true, high_dive = true, water_blob = true }
			local same = dock[r.from] and dock[r.to] and a.x == b.x and a.z == b.z
			expect(`{r.from}-{r.to} {#route >= 2 or same == true}`).toBe(`{r.from}-{r.to} true`)
			expect(route[1].x == a.x and route[1].z == a.z).toBe(true)
			expect(route[#route].x == b.x and route[#route].z == b.z).toBe(true)
		end
	end)
	it("reaches every lodge and cabin from the drop-off", function()
		expect(#HOMES).toBe(12)
		for _, id in HOMES do
			local route = Routes.between(Routes.DROP_OFF, id)
			local last = route[#route]
			expect(dist(last, Routes.stop(id)) < 1e-9).toBe(true)
		end
	end)
	it("is the same route reversed either way, and cached", function()
		local there = Routes.between("mess_hall", "cabin_8")
		expect(Routes.between("mess_hall", "cabin_8")).toBe(there)
		expect(table.isfrozen(there)).toBe(true)
		local back = Routes.between("cabin_8", "mess_hall")
		expect(Routes.length(back)).toBeCloseTo(Routes.length(there), 1e-6)
	end)
	it("is a single point between a stop and itself", function()
		local route = Routes.between("lodge_1", "lodge_1")
		expect(#route).toBe(1)
	end)
	it("keeps every leg at most 60 studs and longer than zero", function()
		for _, r in allRoutes() do
			for _, l in legs(r.route) do
				local d = dist(l[1], l[2])
				if d > 60 or d <= 0 then
					error(`{r.from} -> {r.to}: a {d} leg`)
				end
			end
		end
	end)
	it("crosses no walk-in shell's walls except through its doorway", function()
		for _, r in allRoutes() do
			for _, l in legs(r.route) do
				for _, s in SHELLS do
					for _, at in crossings(s, l[1], l[2]) do
						if not inDoorway(s, at) then
							error(`{r.from} -> {r.to}: {l[1].x},{l[1].z} -> {l[2].x},{l[2].z} crosses {s.id}'s wall`)
						end
					end
					if inside(s, l[1]) and inside(s, l[2]) then
						error(`{r.from} -> {r.to}: a leg inside {s.id}`)
					end
				end
			end
		end
	end)
	it("crosses water only on a bridge", function()
		for _, r in allRoutes() do
			for _, l in legs(r.route) do
				for _, p in samples(l[1], l[2], 1) do
					if Heightmap.water(p.x, p.z) ~= nil and not onBridge(p) then
						error(`{r.from} -> {r.to}: wet at {p.x}, {p.z}`)
					end
				end
			end
		end
	end)
	it("walks through no solid prop", function()
		local props = Props.all()
		for _, r in allRoutes() do
			for _, l in legs(r.route) do
				for _, p in samples(l[1], l[2], 0.5) do
					for _, prop in props do
						local px, pz = Props.halves(prop)
						if math.abs(p.x - prop.x) < px and math.abs(p.z - prop.z) < pz then
							error(`{r.from} -> {r.to}: through {prop.site}'s {prop.name} at {p.x}, {p.z}`)
						end
					end
				end
			end
		end
	end)
	it("walks every leg along a built strip, never across open ground", function()
		for _, r in allRoutes() do
			for _, l in legs(r.route) do
				if not alongStrip(l[1], l[2]) then
					error(`{r.from} -> {r.to}: {l[1].x},{l[1].z} -> {l[2].x},{l[2].z} leaves the paths`)
				end
			end
		end
	end)
	it("walks at most 6 times the straight line between the drop-off, main street and terrace 1 stops", function()
		local common: { [string]: boolean } = {
			[Routes.DROP_OFF] = true,
			mess_hall = true,
			arts_crafts = true,
			snack_shack = true,
			lodge_1 = true,
			lodge_2 = true,
			lodge_3 = true,
			lodge_4 = true,
		}
		for _, r in allRoutes() do
			if common[r.from] and common[r.to] then
				local straight = dist(Routes.stop(r.from), Routes.stop(r.to))
				local ratio = Routes.length(r.route) / straight
				-- 6: routes keep to the built network, and lodge 3's front reaches lodge 4's only round the south loop:
				-- the washhouse leaves 9 between its back and lodge 3's front (lodge_4 -> lodge_3 walks 5.73).
				if ratio > 6 then
					error(`{r.from} -> {r.to}: {ratio} times the straight line`)
				end
			end
		end
	end)

	-- Walk-ins within 60 of each other walk at most 3.5 times the straight line between their door stops, but for the
	-- pairs no legal link joins, each held to its own ceiling so it can only get shorter.
	it("walks at most 3.5 times the straight line between walk-ins within 60 studs, named exceptions aside", function()
		local EXCEPTIONS: { [string]: number } = {
			-- lodge 2's door reaches cabin 1 only by the grove: the bank below the grove's south edge drops 5 in 5,
			-- and cabin 1's corner stands 8 off where a flight down it would start
			["cabin_1|lodge_2"] = 8,
			-- the washhouse's back and lodge 3's front leave 9 between them, under a trail's 10 and its 1 off each:
			-- lodge 3 and the washhouse reach lodge 4 round the south loop
			["lodge_4|washhouse"] = 6.7,
			["lodge_3|lodge_4"] = 5.9,
			-- cabin 4 and cabin 5 leave 8 between them: cabin 6's front reaches cabin 5's round staircase B's pad
			["cabin_5|cabin_6"] = 4,
			-- lodge 1, lodge 2 and the washhouse leave no gap a trail fits between terrace 1's two trails
			["lodge_2|washhouse"] = 3.6,
		}
		local ids = {}
		for _, door in Paths.DOORS do
			table.insert(ids, door.id)
		end
		table.sort(ids)
		local problems, near = {}, 0
		for i = 1, #ids do
			for j = i + 1, #ids do
				local a, b = ids[i], ids[j]
				local straight = dist(Routes.stop(a), Routes.stop(b))
				if straight <= 60 then
					near += 1
					local ratio = Routes.length(Routes.between(a, b)) / straight
					local bound = EXCEPTIONS[`{a}|{b}`] or 3.5
					if ratio > bound then
						table.insert(problems, `{a} -> {b}: {ratio} times the straight line (at most {bound})`)
					end
				end
			end
		end
		if #problems > 0 then
			error(table.concat(problems, "\n"))
		end
		expect(near).toBe(18)
	end)
end)

describe("Routes.length", function()
	it("sums the legs", function()
		expect(Routes.length({ { x = 0, z = 0 }, { x = 3, z = 4 }, { x = 3, z = 10 } })).toBe(11)
		expect(Routes.length({ { x = 1, z = 1 } })).toBe(0)
		expect(Routes.length({})).toBe(0)
	end)
end)

describe("Routes.nearest and Routes.from", function()
	it("finds the network node nearest a point on main street", function()
		local node = Routes.nearest(0, 120)
		expect(dist(node, { x = 0, z = 120 }) <= 15).toBe(true)
		expect(Paths.pointToSegment(node.x, node.z, { x = 0, z = 188 }, { x = 0, z = 85 }) < 2).toBe(true)
	end)
	it("routes from anywhere near a path to a stop, starting near the point", function()
		for _, here in { { x = 6, z = 120 }, { x = -60, z = 120 }, { x = 120, z = 0 }, { x = 30, z = -120 } } do
			for _, to in { "mess_hall", "cabin_8", "stargazing", Routes.DROP_OFF } do
				local route = Routes.from(here.x, here.z, to)
				expect(#route >= 1).toBe(true)
				expect(dist(route[1], here) <= 30).toBe(true)
				expect(dist(route[#route], Routes.stop(to)) < 1e-9).toBe(true)
			end
		end
	end)
	it("walks a camper inside a walk-in out through its own door", function()
		local lodge = byId.lodge_3
		local route = Routes.from(lodge.x, lodge.z + 4, Routes.DROP_OFF)
		local s: Shell? = nil
		for _, shell in SHELLS do
			if shell.id == "lodge_3" then
				s = shell
			end
		end
		local shell = s :: Shell
		expect(inside(shell, route[1])).toBe(true)
		for _, l in legs(route) do
			for _, at in crossings(shell, l[1], l[2]) do
				expect(inDoorway(shell, at)).toBe(true)
			end
		end
	end)
end)

-- The point `out` studs straight out of a walk-in's door, where CampService stands a camper at it.
local function doorFront(id: string, out: number): Point
	local site = byId[id]
	local shell = Scale.BUILDINGS[assert(Sites.shellKind(id))]
	local yaw = site.yaw or 0
	local reach = shell.depth / 2 + Scale.WALL + out
	return { x = site.x - math.sin(yaw) * reach, z = site.z - math.cos(yaw) * reach }
end

local function shellOf(id: string): Shell
	for _, s in SHELLS do
		if s.id == id then
			return s
		end
	end
	error(`no shell {id}`)
end

-- Real walks CampService sends campers on: from, to, the destination site's stop (nil: none), and the network length
-- they are held to (the stop-to-stop route plus the two straight hops onto and off it).
type Walk = { name: string, from: Point, to: Point, site: string?, base: number }
local function walks(): { Walk }
	local drop = Routes.stop(Routes.DROP_OFF)
	local hall = doorFront("mess_hall", 4)
	local ring = { x = byId.campfire_ring.x + 5, z = byId.campfire_ring.z }
	local lodge = doorFront("lodge_1", 4)
	-- The first dry ground on the dock's line north of its site, where a camper walks down to it.
	local dock = { x = byId.waterfront_dock.x, z = byId.waterfront_dock.z }
	while Heightmap.water(dock.x, dock.z) ~= nil do
		dock.z += 1
	end
	local toDock = Routes.from(dock.x, dock.z, "lodge_1")
	return {
		{
			name = "drop-off -> mess hall door",
			from = drop,
			to = hall,
			site = "mess_hall",
			base = Routes.length(Routes.between(Routes.DROP_OFF, "mess_hall")) + dist(Routes.stop("mess_hall"), hall),
		},
		{
			name = "mess hall door -> campfire ring",
			from = hall,
			to = ring,
			site = "campfire_ring",
			base = dist(hall, Routes.stop("mess_hall"))
				+ Routes.length(Routes.between("mess_hall", "campfire_ring"))
				+ dist(Routes.stop("campfire_ring"), ring),
		},
		{
			name = "lodge 1 door -> waterfront dock",
			from = lodge,
			to = dock,
			site = nil,
			base = dist(lodge, Routes.stop("lodge_1")) + Routes.length(toDock) + dist(toDock[1], dock),
		},
	}
end

describe("Routes.path", function()
	it("starts where the camper stands and ends on the target spot", function()
		for _, w in walks() do
			local path = Routes.path(w.from.x, w.from.z, w.to.x, w.to.z, w.site)
			expect(#path >= 3).toBe(true)
			expect(path[1].x == w.from.x and path[1].z == w.from.z).toBe(true)
			expect(path[#path].x == w.to.x and path[#path].z == w.to.z).toBe(true)
		end
	end)
	it("keeps every waypoint at least a stud from the one before", function()
		for _, w in walks() do
			for _, l in legs(Routes.path(w.from.x, w.from.z, w.to.x, w.to.z, w.site)) do
				if dist(l[1], l[2]) < 1 then
					error(`{w.name}: a {dist(l[1], l[2])} leg`)
				end
			end
		end
	end)
	it("goes round the water onto the network and off it where a dry way isn't far", function()
		-- By the lake and west of the creek: the nearest trail is across the water from each.
		local gate = Paths.DROP_OFF
		for _, spot in { { x = -98, z = 18 }, { x = -56, z = 48 } } do
			for _, path in { Routes.path(spot.x, spot.z, gate.x, gate.z), Routes.path(gate.x, gate.z, spot.x, spot.z) } do
				local first = path[1].x == spot.x and path[1].z == spot.z
				local a = if first then path[1] else path[#path - 1]
				local b = if first then path[2] else path[#path]
				local n = math.ceil(dist(a, b))
				for k = 0, n do
					local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
					if Heightmap.water(x, z) then
						error(`the hop at {spot.x}, {spot.z} is in the water at {x}, {z}`)
					end
				end
			end
		end
	end)
	it("wades where the dry way is far longer", function()
		-- Eight studs of water, or 400 more round by the bridge.
		local toy = Routes.stop("high_dive")
		expect(Routes.length(Routes.path(-72, 23, toy.x, toy.z, "high_dive")) < 120).toBe(true)
	end)
	it("still walks from dry ground with no dry way to the trails", function()
		local gate = Paths.DROP_OFF
		expect(Heightmap.water(-150, -200)).toBe(nil)
		expect(#Routes.path(-150, -200, gate.x, gate.z) > 2).toBe(true)
	end)
	it("walks the built paths between the two end hops", function()
		for _, w in walks() do
			local path = Routes.path(w.from.x, w.from.z, w.to.x, w.to.z, w.site)
			for i = 2, #path - 1 do
				if not onStrip(path[i]) then
					error(`{w.name}: waypoint {path[i].x}, {path[i].z} is off the paths`)
				end
			end
		end
	end)
	-- The real walks between sites, from and to each site's own stop and a spot on it (a walk-in's door front; on an
	-- open site's pad, 10 studs in from where its trail meets it): the hop onto the network and the hop off it are each
	-- at most 20 studs. A big pad's middle is further: the trail ends on its edge (the campfire ring's 30, the tennis
	-- court's 41).
	it("hops at most 20 studs onto the network and off it between real sites", function()
		local function isStop(id: string): boolean
			return table.find(Routes.STOP_IDS, id) ~= nil
		end
		local function spots(id: string): { Point }
			local site = byId[id]
			if site == nil then
				return { Routes.stop(id) }
			elseif Sites.shellKind(id) then
				return { Routes.stop(id), doorFront(id, 4) }
			end
			local nearest, best = math.huge, nil :: Point?
			for _, s in Paths.BUILT do
				local d = Paths.pointToSegment(site.x, site.z, s.a, s.b)
				if d < nearest then
					local t = math.clamp(
						((site.x - s.a.x) * (s.b.x - s.a.x) + (site.z - s.a.z) * (s.b.z - s.a.z))
							/ ((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2),
						0,
						1
					)
					nearest, best = d, { x = s.a.x + (s.b.x - s.a.x) * t, z = s.a.z + (s.b.z - s.a.z) * t }
				end
			end
			local edge = best :: Point
			local k = math.min(1, 10 / math.max(nearest, 1e-9))
			local onPad = { x = edge.x + (site.x - edge.x) * k, z = edge.z + (site.z - edge.z) * k }
			return if isStop(id) then { Routes.stop(id), onPad } else { onPad }
		end
		local real = {
			{ Routes.DROP_OFF, "mess_hall" },
			{ "flagpole_green", "arts_crafts" },
			{ "mess_hall", "campfire_ring" },
			{ "lodge_1", "cabin_8" },
			{ "camp_office", "tennis_court" },
		}
		for _, pair in real do
			for _, a in spots(pair[1]) do
				for _, b in spots(pair[2]) do
					local path = Routes.path(a.x, a.z, b.x, b.z, if isStop(pair[2]) then pair[2] else nil)
					local first, last = dist(path[1], path[2]), dist(path[#path - 1], path[#path])
					if first > 20 or last > 20 then
						error(`{pair[1]} -> {pair[2]}: hops {first} on and {last} off`)
					end
					for i = 2, #path - 1 do
						if not onStrip(path[i]) then
							error(`{pair[1]} -> {pair[2]}: waypoint {path[i].x}, {path[i].z} is off the paths`)
						end
					end
				end
			end
		end
	end)
	it("walks at most 1.6 times the stop-to-stop route plus the end hops, 1.8 where the short hop wades", function()
		for _, w in walks() do
			local ratio = Routes.length(Routes.path(w.from.x, w.from.z, w.to.x, w.to.z, w.site)) / w.base
			-- The network's nearest point to the dock is 38 off across the lake, 23 of it water.
			local most = if w.name == "lodge 1 door -> waterfront dock" then 1.8 else 1.6
			if ratio >= most then
				error(`{w.name}: {ratio} times the network route`)
			end
		end
	end)
	it("stops at a walk-in's door instead of walking in and back out", function()
		for _, out in { 3, 4.5, 6 } do
			local front = doorFront("mess_hall", out)
			local path = Routes.path(Paths.DROP_OFF.x, Paths.DROP_OFF.z, front.x, front.z, "mess_hall")
			for _, p in path do
				expect(inside(shellOf("mess_hall"), p)).toBe(false)
			end
		end
	end)
	it("never starts by walking back to the node behind a camper already on the leg", function()
		local route = Routes.between(Routes.DROP_OFF, "cabin_8")
		for i = 1, #route - 1 do
			local a, b = route[i], route[i + 1]
			if dist(a, b) >= 6 then
				local mid = { x = (a.x + b.x) / 2, z = (a.z + b.z) / 2 }
				local path = Routes.path(mid.x, mid.z, route[#route].x, route[#route].z, "cabin_8")
				if path[2].x == a.x and path[2].z == a.z then
					error(`from the middle of leg {i}: walks back to {a.x}, {a.z}`)
				end
			end
		end
	end)
	it("with no site, walks the network to the point on it nearest the target, then straight off it", function()
		local woods = { x = 120, z = 110 }
		for _, s in SHELLS do
			expect(inside(s, woods)).toBe(false)
		end
		local path = Routes.path(Paths.DROP_OFF.x, Paths.DROP_OFF.z, woods.x, woods.z)
		local nearest = math.huge
		for _, s in Paths.BUILT do
			nearest = math.min(nearest, Paths.pointToSegment(woods.x, woods.z, s.a, s.b))
		end
		expect(onStrip(path[#path - 1])).toBe(true)
		expect(dist(path[#path - 1], woods)).toBeCloseTo(nearest, 1e-6)
		expect(path[#path].x == woods.x and path[#path].z == woods.z).toBe(true)
	end)
	it("goes round to the end of a flight whose side is the nearest point", function()
		local woods, nearest, kind = { x = 130, z = 90 }, math.huge, ""
		for _, s in Paths.BUILT do
			local d = Paths.pointToSegment(woods.x, woods.z, s.a, s.b)
			if d < nearest then
				nearest, kind = d, s.kind
			end
		end
		expect(kind).toBe("stairs")
		local path = Routes.path(Paths.DROP_OFF.x, Paths.DROP_OFF.z, woods.x, woods.z)
		local last = path[#path - 1]
		expect(onStrip(last)).toBe(true)
		expect(dist(last, woods) > nearest).toBe(true)
		expect(Treads.overSide(last.x, last.z, woods.x, woods.z)).toBe(false)
	end)
	it("is just the two points for a step shorter than a stud, and the one point to itself", function()
		local p = Routes.path(10, 120, 10.5, 120)
		expect(#p).toBe(2)
		expect(p[2].x).toBe(10.5)
		expect(#Routes.path(10, 120, 10, 120)).toBe(1)
	end)
	it("rejects an unknown site", function()
		expect(function()
			Routes.path(0, 120, 0, 100, "nowhere")
		end).toThrow("no stop")
	end)
end)
