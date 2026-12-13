--!strict
-- The walk graph campers follow between their stops, built from what CampBuilder builds (Paths.BUILT): nodes at
-- every strip's ends, junctions and crossings (points within MERGE are one node), strips cut into legs of at most
-- SPAN, flights left whole. Paths cuts the strips out of every walk-in shell and off every prop site's pad and lets
-- people walk round, so a loose strip end, a corner CORNER out from every shell and every open stop also link
-- straight to any node within REACH over dry, walkable ground clear of every shell and prop (weighted OFF_PATH, so a
-- strip wins a near tie). A walk-in's stop is INSIDE studs in from its door, reached from its door stub's start.
-- Routes are Dijkstra's shortest, built on first use and cached.

local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Props = require("./Props")
local Scale = require("./Scale")
local Sites = require("./Sites")

type Point = Sites.Point
export type Node = { id: number, x: number, z: number }
type Rect = { xMin: number, xMax: number, zMin: number, zMax: number }

local Routes = {}

-- The drop-off's stop id: Paths.DROP_OFF, where arriving cars stop.
Routes.DROP_OFF = "drop_off"
-- Steepest rise over run a leg off the strips may climb, sampled a terrain voxel apart (TerrainBuilder smooths any
-- step within one).
Routes.MAX_GRADE = 0.9

local MERGE = 1.5
local SPAN = 20
local REACH = 55
local CORNER = 3
local INSIDE = 3
local SHELL_CLEAR = 1 -- a link keeps this far off a shell's outer walls: Paths cuts strips this far off them
local PROP_CLEAR = 1 -- and off a prop
local OFF_PATH = 1.25
local GRADE_STEP = Heightmap.GRID

local function dist(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

local function point(x: number, z: number): Point
	return table.freeze({ x = x, z = z })
end

-- Stops ---------------------------------------------------------------------------------------------------------------

local byId: { [string]: Sites.Site } = {}
for _, site in Sites.all() do
	byId[site.id] = site
end

local function siteIdAt(p: Point): string
	for _, site in Sites.all() do
		if site.w > 0 and site.x == p.x and site.z == p.z then
			return site.id
		end
	end
	error(`no site at {p.x}, {p.z}`)
end

-- Camper stops: the drop-off, the green, every activity, every cabin slot, the office and the washhouse.
local stopIds: { string } = { Routes.DROP_OFF, "flagpole_green", "camp_office", "washhouse" }
for _, p in Sites.ACTIVITIES do
	table.insert(stopIds, siteIdAt(p))
end
for _, p in Sites.CABINS do
	table.insert(stopIds, siteIdAt(p))
end
table.sort(stopIds)
Routes.STOP_IDS = table.freeze(stopIds)

-- Every walk-in shell: its outer walls, and its stop INSIDE in from the door wall's inner face on the door's line.
type Shell = { id: string, walls: Rect, stop: Point }
local shells: { Shell } = {}
for _, site in Sites.all() do
	local kind = Sites.shellKind(site.id)
	if kind then
		local shell = Scale.BUILDINGS[kind]
		local hx, hz = shell.width / 2 + Scale.WALL, shell.depth / 2 + Scale.WALL
		if math.abs(math.sin(site.yaw or 0)) > 0.7 then
			hx, hz = hz, hx
		end
		local yaw = site.yaw or 0
		local reach = shell.depth / 2 - INSIDE
		table.insert(shells, {
			id = site.id,
			walls = { xMin = site.x - hx, xMax = site.x + hx, zMin = site.z - hz, zMax = site.z + hz },
			stop = point(site.x - math.sin(yaw) * reach, site.z - math.cos(yaw) * reach),
		})
	end
end

local stops: { [string]: Point } = {}
for _, id in stopIds do
	stops[id] = if id == Routes.DROP_OFF then Paths.DROP_OFF else point(byId[id].x, byId[id].z)
end
for _, s in shells do
	if stops[s.id] then
		stops[s.id] = s.stop
	end
end

-- The stop a camper heads for at a site (see STOP_IDS).
function Routes.stop(id: string): Point
	return assert(stops[id], `no stop for {id}`)
end

-- Obstacles -------------------------------------------------------------------------------------------------------

local function grown(r: Rect, by: number): Rect
	return { xMin = r.xMin - by, xMax = r.xMax + by, zMin = r.zMin - by, zMax = r.zMax + by }
end

local blocks: { Rect } = {}
for _, s in shells do
	table.insert(blocks, grown(s.walls, SHELL_CLEAR))
end
for _, p in Props.all() do
	local hx, hz = Props.halves(p)
	table.insert(blocks, grown({ xMin = p.x - hx, xMax = p.x + hx, zMin = p.z - hz, zMax = p.z + hz }, PROP_CLEAR))
end

-- Whether a -> b passes through the open rectangle (Liang-Barsky).
local function hits(ax: number, az: number, bx: number, bz: number, r: Rect): boolean
	local dx, dz = bx - ax, bz - az
	local t0, t1 = 0, 1
	for _, pq in { { -dx, ax - r.xMin }, { dx, r.xMax - ax }, { -dz, az - r.zMin }, { dz, r.zMax - az } } do
		local p, q = pq[1], pq[2]
		if p == 0 then
			if q <= 0 then
				return false
			end
		elseif p < 0 then
			t0 = math.max(t0, q / p)
		else
			t1 = math.min(t1, q / p)
		end
	end
	return t1 - t0 > 1e-9
end

-- Whether a camper can walk straight from a to b off the strips.
local function walkable(a: Point, b: Point): boolean
	for _, r in blocks do
		if hits(a.x, a.z, b.x, b.z, r) then
			return false
		end
	end
	local len = dist(a.x, a.z, b.x, b.z)
	local n = math.max(1, math.ceil(len / GRADE_STEP))
	local prev = Heightmap.height(a.x, a.z)
	for k = 1, n do
		local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
		local h = Heightmap.height(x, z)
		if math.abs(h - prev) / (len / n) > Routes.MAX_GRADE then
			return false
		end
		prev = h
	end
	local m = math.max(1, math.ceil(len))
	for k = 0, m do
		if Heightmap.water(a.x + (b.x - a.x) * k / m, a.z + (b.z - a.z) * k / m) ~= nil then
			return false
		end
	end
	return true
end

-- The graph ---------------------------------------------------------------------------------------------------------

type Edge = { to: number, w: number }
local nodes: { Node } = {}
local edges: { { Edge } } = {}
local stopNode: { [string]: number } = {}
local insideNode: { [number]: boolean } = {}

local function add(x: number, z: number, merge: boolean): number
	if merge then
		for i, n in nodes do
			if not insideNode[i] and dist(n.x, n.z, x, z) <= MERGE then
				return i
			end
		end
	end
	table.insert(nodes, table.freeze({ id = #nodes + 1, x = x, z = z }))
	table.insert(edges, {})
	return #nodes
end

local function link(i: number, j: number, weight: number)
	if i == j then
		return
	end
	for _, e in edges[i] do
		if e.to == j then
			return
		end
	end
	table.insert(edges[i], { to = j, w = weight })
	table.insert(edges[j], { to = i, w = weight })
end

local function edgeLength(i: number, j: number): number
	return dist(nodes[i].x, nodes[i].z, nodes[j].x, nodes[j].z)
end

-- The parameter along a -> b where it properly crosses c -> d, if it does.
local function crossAt(a: Point, b: Point, c: Point, d: Point): number?
	local rx, rz, sx, sz = b.x - a.x, b.z - a.z, d.x - c.x, d.z - c.z
	local den = rx * sz - rz * sx
	if math.abs(den) < 1e-9 then
		return nil
	end
	local t = ((c.x - a.x) * sz - (c.z - a.z) * sx) / den
	local u = ((c.x - a.x) * rz - (c.z - a.z) * rx) / den
	if t > 0 and t < 1 and u > 0 and u < 1 then
		return t
	end
	return nil
end

local built = false
local function build()
	if built then
		return
	end
	built = true
	-- Stops first, so a strip end on an open stop merges into it and the stop keeps its exact point.
	for _, id in stopIds do
		local p = stops[id]
		local inside = false
		for _, s in shells do
			inside = inside or s.id == id
		end
		stopNode[id] = add(p.x, p.z, not inside)
		if inside then
			insideNode[stopNode[id]] = true
		end
	end
	-- Every strip, split at the junctions on it and into legs of at most SPAN; a flight is never split.
	local strips = Paths.BUILT
	for i, s in strips do
		local ts = { 0, 1 }
		if s.kind ~= "stairs" then
			local len2 = (s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2
			for j, o in strips do
				if j ~= i then
					for _, e in { o.a, o.b } do
						if Paths.pointToSegment(e.x, e.z, s.a, s.b) <= MERGE then
							local t = ((e.x - s.a.x) * (s.b.x - s.a.x) + (e.z - s.a.z) * (s.b.z - s.a.z)) / len2
							table.insert(ts, math.clamp(t, 0, 1))
						end
					end
					if o.kind ~= "stairs" then
						local t = crossAt(s.a, s.b, o.a, o.b)
						if t then
							table.insert(ts, t)
						end
					end
				end
			end
		end
		table.sort(ts)
		local len = dist(s.a.x, s.a.z, s.b.x, s.b.z)
		local prev = add(s.a.x, s.a.z, true)
		for k = 2, #ts do
			local t0, t1 = ts[k - 1], ts[k]
			local parts = if s.kind == "stairs" then 1 else math.max(1, math.ceil((t1 - t0) * len / SPAN))
			for q = 1, parts do
				local t = t0 + (t1 - t0) * q / parts
				local here = add(s.a.x + (s.b.x - s.a.x) * t, s.a.z + (s.b.z - s.a.z) * t, true)
				link(prev, here, edgeLength(prev, here))
				prev = here
			end
		end
	end
	-- Walk-in stops: in from the door stub's start.
	for _, door in Paths.DOORS do
		local id = stopNode[door.id]
		if id then
			local start = add(door.start.x, door.start.z, true)
			link(start, id, edgeLength(start, id))
		end
	end
	-- Links over open ground from loose strip ends, shell corners and open stops.
	local from: { number } = {}
	for i in nodes do
		if #edges[i] <= 1 and not insideNode[i] then
			table.insert(from, i)
		end
	end
	for _, s in shells do
		local r = grown(s.walls, CORNER)
		for _, c in { { r.xMin, r.zMin }, { r.xMin, r.zMax }, { r.xMax, r.zMin }, { r.xMax, r.zMax } } do
			if Heightmap.water(c[1], c[2]) == nil then
				table.insert(from, add(c[1], c[2], true))
			end
		end
	end
	-- An open stop, and the middle of each side of its pad when props stand on it (a way out between them).
	for _, id in stopIds do
		if not insideNode[stopNode[id]] then
			table.insert(from, stopNode[id])
			local site = byId[id]
			if site and #Props.at(id) > 0 then
				local hx, hz = Sites.halves(site)
				hx, hz = hx + CORNER, hz + CORNER
				for _, c in
					{
						{ site.x - hx, site.z },
						{ site.x + hx, site.z },
						{ site.x, site.z - hz },
						{ site.x, site.z + hz },
					}
				do
					if Heightmap.water(c[1], c[2]) == nil then
						table.insert(from, add(c[1], c[2], true))
					end
				end
			end
		end
	end
	for _, i in from do
		local a = nodes[i]
		for j, b in nodes do
			if j ~= i and not insideNode[j] then
				local d = dist(a.x, a.z, b.x, b.z)
				if d <= REACH and walkable(a, b) then
					link(i, j, d * OFF_PATH)
				end
			end
		end
	end
end

-- Dijkstra from one node: each node's previous node on its shortest route.
local trees: { [number]: { [number]: number } } = {}
local function tree(source: number): { [number]: number }
	local cached = trees[source]
	if cached then
		return cached
	end
	local cost: { [number]: number } = { [source] = 0 }
	local prev: { [number]: number } = {}
	local done: { [number]: boolean } = {}
	while true do
		local best, bestCost = nil :: number?, math.huge
		for i, c in cost do
			if not done[i] and c < bestCost then
				best, bestCost = i, c
			end
		end
		if best == nil then
			break
		end
		done[best] = true
		-- A walk-in's inside stop is an end, never a way through.
		if best == source or not insideNode[best] then
			for _, e in edges[best] do
				local c = bestCost + e.w
				if c < (cost[e.to] or math.huge) then
					cost[e.to], prev[e.to] = c, best
				end
			end
		end
	end
	trees[source] = prev
	return prev
end

local function walk(from: number, to: number): { Point }
	local out: { Point } = {}
	local prev = tree(from)
	local at: number? = to
	while at ~= nil do
		local n = nodes[at]
		table.insert(out, 1, point(n.x, n.z))
		at = if at == from then nil else prev[at]
	end
	assert(out[1].x == nodes[from].x and out[1].z == nodes[from].z, `no route from node {from} to node {to}`)
	return out
end

local cache: { [string]: { Point } } = {}

-- Waypoints from one stop to another (STOP_IDS), both stops included; a stop to itself is that one point.
function Routes.between(fromId: string, toId: string): { Point }
	Routes.stop(fromId)
	Routes.stop(toId)
	local key = `{fromId}>{toId}`
	local route = cache[key]
	if route == nil then
		build()
		route = table.freeze(walk(stopNode[fromId], stopNode[toId]))
		cache[key] = route
	end
	return route :: { Point }
end

local function inWalls(x: number, z: number): Shell?
	for _, s in shells do
		local r = s.walls
		if x > r.xMin and x < r.xMax and z > r.zMin and z < r.zMax then
			return s
		end
	end
	return nil
end

-- The node nearest (x, z) that a straight walk reaches without crossing a shell; the nearest of all if none does.
function Routes.nearest(x: number, z: number): Node
	build()
	local best, bestDistance = 1, math.huge
	local clear, clearDistance = nil :: number?, math.huge
	for i, n in nodes do
		if not insideNode[i] then
			local d = dist(n.x, n.z, x, z)
			if d < bestDistance then
				best, bestDistance = i, d
			end
			if d < clearDistance then
				local ok = true
				for _, s in shells do
					ok = ok and not hits(x, z, n.x, n.z, s.walls)
				end
				if ok then
					clear, clearDistance = i, d
				end
			end
		end
	end
	return nodes[clear or best]
end

-- Waypoints from a camper standing at (x, z) to a stop: from inside a walk-in, out through its door from its stop;
-- otherwise from the nearest node.
function Routes.from(x: number, z: number, toId: string): { Point }
	Routes.stop(toId)
	build()
	local shell = inWalls(x, z)
	local start = if shell and stopNode[shell.id] then stopNode[shell.id] else Routes.nearest(x, z).id
	return walk(start, stopNode[toId])
end

-- The distance walked along the waypoints.
function Routes.length(route: { Point }): number
	local total = 0
	for i = 2, #route do
		total += dist(route[i - 1].x, route[i - 1].z, route[i].x, route[i].z)
	end
	return total
end

return table.freeze(Routes)
