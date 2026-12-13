--!strict
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Props = require("../src/shared/Props")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")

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

describe("Routes stops", function()
	it("has a stop for the drop-off, every activity and every cabin slot", function()
		expect(#STOPS).toBe(1 + 6 + 12)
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
	it("stands a walk-in's stop a few studs inside its door, on the door's line", function()
		for _, s in SHELLS do
			if table.find(STOPS, s.id) then
				local site = byId[s.id]
				local p = Routes.stop(s.id)
				expect(inside(s, p)).toBe(true)
				local along = (p.x - site.x) * s.fx + (p.z - site.z) * s.fz
				local side = (p.x - site.x) * -s.fz + (p.z - site.z) * s.fx
				local reach = math.abs((s.xMax - s.xMin) * s.fx + (s.zMax - s.zMin) * s.fz) / 2
				-- 2 to 5 inside the door wall's inner face
				local inward = reach - Scale.WALL - along
				expect(inward >= 2 and inward <= 5).toBe(true)
				expect(math.abs(side) < 1e-6).toBe(true)
			end
		end
	end)
	it("stands an open site's stop on its pad, clear of its props", function()
		for _, id in STOPS do
			local site = byId[id]
			if site and not Sites.shellKind(id) then
				local p = Routes.stop(id)
				local hx, hz = Sites.halves(site)
				expect(math.abs(p.x - site.x) <= hx and math.abs(p.z - site.z) <= hz).toBe(true)
				for _, prop in Props.at(id) do
					local px, pz = Props.halves(prop)
					expect(math.abs(p.x - prop.x) > px + 1 or math.abs(p.z - prop.z) > pz + 1).toBe(true)
				end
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
			expect(#route >= 2).toBe(true)
			local a, b = Routes.stop(r.from), Routes.stop(r.to)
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
	-- Sampled a terrain voxel (Heightmap.GRID) apart: TerrainBuilder smooths any step within one.
	it("leaves the built strips only on ground a camper can walk", function()
		expect(Routes.MAX_GRADE <= 1).toBe(true)
		for _, r in allRoutes() do
			for _, l in legs(r.route) do
				if not alongStrip(l[1], l[2]) then
					local pts = samples(l[1], l[2], Heightmap.GRID)
					for k = 1, #pts - 1 do
						local a, b = pts[k], pts[k + 1]
						local rise = math.abs(Heightmap.height(a.x, a.z) - Heightmap.height(b.x, b.z))
						if rise / dist(a, b) > Routes.MAX_GRADE + 1e-9 then
							error(`{r.from} -> {r.to}: {rise} rise at {a.x}, {a.z}`)
						end
					end
				end
			end
		end
	end)
	it("walks at most 1.85 times the straight line between the drop-off, main street and terrace 1 stops", function()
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
				-- 1.85: a walk-in whose door faces away can sit on the straight line (lodge_2 -> lodge_4 walks 1.808).
				if ratio > 1.85 then
					error(`{r.from} -> {r.to}: {ratio} times the straight line`)
				end
			end
		end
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
