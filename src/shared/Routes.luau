--!strict
-- The walk graph campers follow between their stops: the built network (Paths.BUILT) and nothing else. Nodes sit at
-- every leg's ends, junctions, crossings and stops (points within MERGE are one node); legs are cut into edges of at
-- most SPAN, flights left whole. Every stop is on the network: a walk-in's is its door leg's porch end, the drop-off's
-- Paths.DROP_OFF, any other site's the network point nearest its pad's middle. Routes are Dijkstra's shortest, built on
-- first use and cached; Routes.path wraps one in a camper's hops onto and off the network.

local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Scale = require("./Scale")
local Sites = require("./Sites")
local Treads = require("./Treads")

type Point = Sites.Point
export type Node = { id: number, x: number, z: number }
type Rect = { xMin: number, xMax: number, zMin: number, zMax: number }

local Routes = {}

-- The drop-off's stop id: Paths.DROP_OFF, where arriving cars stop.
Routes.DROP_OFF = "drop_off"

local MERGE = 1.5
local SPAN = 20
local INSIDE = 3 -- a camper inside a walk-in leaves by the point this far in from its door, on the door's line
local ON_LEG = Scale.FOOTPATH_WIDTH / 2 -- a point this near a leg is on it

local function dist(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

local function point(x: number, z: number): Point
	return table.freeze({ x = x, z = z })
end

-- The point on a -> b nearest (x, z), and its parameter along a -> b.
local function project(x: number, z: number, a: Point, b: Point): (Point, number)
	local dx, dz = b.x - a.x, b.z - a.z
	local len2 = dx * dx + dz * dz
	local t = if len2 == 0 then 0 else math.clamp(((x - a.x) * dx + (z - a.z) * dz) / len2, 0, 1)
	return point(a.x + t * dx, a.z + t * dz), t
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

-- Every walk-in: its outer walls, its door leg's porch end, and the point INSIDE in from the door wall's inner face on
-- the door's line that a camper inside walks out by.
type Shell = { id: string, walls: Rect, door: Point, exit: Point }
local doorStarts: { [string]: Point } = {}
for _, door in Paths.DOORS do
	doorStarts[door.id] = door.start
end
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
			door = assert(doorStarts[site.id], `{site.id} has no door leg`),
			exit = point(site.x - math.sin(yaw) * reach, site.z - math.cos(yaw) * reach),
		})
	end
end

-- The point on the built network nearest (x, z).
local function onNetwork(x: number, z: number): Point
	local best, bestDistance = point(x, z), math.huge
	for _, s in Paths.BUILT do
		local p = project(x, z, s.a, s.b)
		local d = dist(p.x, p.z, x, z)
		if d < bestDistance then
			best, bestDistance = p, d
		end
	end
	return best
end

local stops: { [string]: Point } = {}
for _, id in stopIds do
	if id == Routes.DROP_OFF then
		stops[id] = Paths.DROP_OFF
	elseif doorStarts[id] then
		stops[id] = doorStarts[id]
	else
		stops[id] = onNetwork(byId[id].x, byId[id].z)
	end
end

-- The stop a camper heads for at a site (see STOP_IDS).
function Routes.stop(id: string): Point
	-- parenthesised: assert returns its message too, which would land in a table constructor
	return (assert(stops[id], `no stop for {id}`))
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

local function crossesShell(a: Point, b: Point): boolean
	for _, s in shells do
		if hits(a.x, a.z, b.x, b.z, s.walls) then
			return true
		end
	end
	return false
end

-- How many studs of the straight walk a -> b are in the water, sampled every stud. The ends aren't counted: a camper
-- may be standing at the water's edge.
local function wading(a: Point, b: Point): number
	local n, wet = math.ceil(dist(a.x, a.z, b.x, b.z)), 0
	for k = 1, n - 1 do
		if Heightmap.water(a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n) then
			wet += 1
		end
	end
	return wet
end

-- The graph ---------------------------------------------------------------------------------------------------------

type Edge = { to: number, w: number }
type Leg = { i: number, j: number }
local nodes: { Node } = {}
local edges: { { Edge } } = {}
local legs: { Leg } = {}
local stopNode: { [string]: number } = {}
local doorNode: { [string]: number } = {}

local function add(x: number, z: number): number
	for i, n in nodes do
		if dist(n.x, n.z, x, z) <= MERGE then
			return i
		end
	end
	table.insert(nodes, table.freeze({ id = #nodes + 1, x = x, z = z }))
	table.insert(edges, {})
	return #nodes
end

local function link(i: number, j: number)
	if i == j then
		return
	end
	for _, e in edges[i] do
		if e.to == j then
			return
		end
	end
	local w = dist(nodes[i].x, nodes[i].z, nodes[j].x, nodes[j].z)
	table.insert(edges[i], { to = j, w = w })
	table.insert(edges[j], { to = i, w = w })
	table.insert(legs, { i = i, j = j })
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
	-- Stops first, so a leg's point on a stop merges into it and the stop keeps its exact point.
	for _, id in stopIds do
		stopNode[id] = add(stops[id].x, stops[id].z)
	end
	-- Every leg, split at the junctions, crossings and stops on it and into edges of at most SPAN; a flight is whole.
	local strips = Paths.BUILT
	for i, s in strips do
		local ts = { 0, 1 }
		if s.kind ~= "stairs" then
			local function cut(p: Point)
				if Paths.pointToSegment(p.x, p.z, s.a, s.b) <= MERGE then
					local _, t = project(p.x, p.z, s.a, s.b)
					table.insert(ts, t)
				end
			end
			for j, o in strips do
				if j ~= i then
					cut(o.a)
					cut(o.b)
					if o.kind ~= "stairs" then
						local t = crossAt(s.a, s.b, o.a, o.b)
						if t then
							table.insert(ts, t)
						end
					end
				end
			end
			for _, id in stopIds do
				cut(stops[id])
			end
		end
		table.sort(ts)
		local len = dist(s.a.x, s.a.z, s.b.x, s.b.z)
		local prev = add(s.a.x, s.a.z)
		for k = 2, #ts do
			local t0, t1 = ts[k - 1], ts[k]
			local parts = if s.kind == "stairs" then 1 else math.max(1, math.ceil((t1 - t0) * len / SPAN))
			for q = 1, parts do
				local t = t0 + (t1 - t0) * q / parts
				local here = add(s.a.x + (s.b.x - s.a.x) * t, s.a.z + (s.b.z - s.a.z) * t)
				link(prev, here)
				prev = here
			end
		end
	end
	for _, s in shells do
		doorNode[s.id] = add(s.door.x, s.door.z)
	end
end

-- Dijkstra from one node: each node's previous node on its shortest route, and its cost.
type Tree = { prev: { [number]: number }, cost: { [number]: number } }
local trees: { [number]: Tree } = {}
local function tree(source: number): Tree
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
		for _, e in edges[best] do
			local c = bestCost + e.w
			if c < (cost[e.to] or math.huge) then
				cost[e.to], prev[e.to] = c, best
			end
		end
	end
	local t = { prev = prev, cost = cost }
	trees[source] = t
	return t
end

local function walk(from: number, to: number): { Point }
	local out: { Point } = {}
	local prev = tree(from).prev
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
	local here = point(x, z)
	local best, bestDistance = 1, math.huge
	local clear, clearDistance = nil :: number?, math.huge
	for i, n in nodes do
		local d = dist(n.x, n.z, x, z)
		if d < bestDistance then
			best, bestDistance = i, d
		end
		if d < clearDistance and not crossesShell(here, n) then
			clear, clearDistance = i, d
		end
	end
	return nodes[clear or best]
end

-- Waypoints from a camper standing at (x, z) to a stop: from inside a walk-in, out through its door to its door leg;
-- otherwise from the nearest node.
function Routes.from(x: number, z: number, toId: string): { Point }
	Routes.stop(toId)
	build()
	local shell = inWalls(x, z)
	if shell then
		local route = walk(doorNode[shell.id], stopNode[toId])
		table.insert(route, 1, shell.exit)
		return route
	end
	return walk(Routes.nearest(x, z).id, stopNode[toId])
end

-- One end of a walk: a network node, the waypoints between it and the camper's spot (nearest the spot first), the other
-- end of the edge it joins (nil at a door or a stop) and what the hop's wading adds to its length (WADE).
type End = { node: number, via: { Point }, other: number?, toll: number }

-- A stud waded counts as this many walked, so a camper goes round the water when that isn't absurdly far.
local WADE = 8

-- Whether the straight walk a -> b stays dry: no stud `wading` would count. Every eighth stud first, so a wide stretch
-- of water shows at once.
local function dry(a: Point, b: Point): boolean
	local n = math.ceil(dist(a.x, a.z, b.x, b.z))
	for first = 8, 1, -1 do
		for k = first, n - 1, 8 do
			if Heightmap.water(a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n) then
				return false
			end
		end
	end
	return true
end

-- The point on the network nearest (x, z) that a straight hop reaches without crossing a shell or the side of the
-- stairs or the bridge, and the leg it is on; if none does, the nearest leg's end one reaches so, then the nearest
-- without a shell in the way, then the nearest of all. With `dryOnly`, one the hop also reaches dry, or nil. Looks from the nearest leg outward and stops at the first that will do: asking about water is
-- the slow part.
local function join(x: number, z: number, dryOnly: boolean): (Leg?, Point)
	local here = point(x, z)
	local near: { { leg: Leg, p: Point, d: number, at: number } } = {}
	for at, l in legs do
		local p = project(x, z, nodes[l.i], nodes[l.j])
		near[at] = { leg = l, p = p, d = dist(p.x, p.z, x, z), at = at }
	end
	table.sort(near, function(a, b)
		return if a.d == b.d then a.at < b.at else a.d < b.d
	end)
	local over = near[1]
	local walled = true
	for _, n in near do
		if not crossesShell(here, n.p) then
			if not Treads.overSide(x, z, n.p.x, n.p.z) then
				if not dryOnly or dry(here, n.p) then
					return n.leg, n.p
				end
			elseif walled then
				over, walled = n, false
			end
		end
	end
	if dryOnly then
		return nil, here
	end
	local corner: Leg?, cornerPoint, cornerDistance = nil, here, math.huge
	for _, l in legs do
		for _, i in { l.i, l.j } do
			local n = nodes[i]
			local d = dist(n.x, n.z, x, z)
			if d < cornerDistance and not crossesShell(here, n) and not Treads.overSide(x, z, n.x, n.z) then
				corner, cornerPoint, cornerDistance = l, point(n.x, n.z), d
			end
		end
	end
	if corner then
		return corner, cornerPoint
	end
	return over.leg, over.p
end

-- Where a camper at (x, z) can join the network: out through its door from inside a walk-in; otherwise a hop to the
-- nearest point on it, then either end of the edge that is on. Where that hop leaves dry ground and wades, also one to
-- the nearest point it reaches dry, if there is one: the whole walk decides (Routes.path). That slower look runs only
-- when the nearest is wet: a bell sets the whole camp walking at once.
local function ends(x: number, z: number): { End }
	local shell = inWalls(x, z)
	if shell then
		return { { node = doorNode[shell.id], via = { shell.exit }, toll = 0 } }
	end
	local out: { End } = {}
	local function joinBy(leg: Leg, p: Point, toll: number)
		table.insert(out, { node = leg.i, via = { p }, other = leg.j, toll = toll })
		table.insert(out, { node = leg.j, via = { p }, other = leg.i, toll = toll })
	end
	local leg, p = join(x, z, false)
	local wet = if Heightmap.water(x, z) then 0 else wading(point(x, z), p)
	joinBy(leg :: Leg, p, wet * WADE)
	if wet > 0 then
		local dryLeg, dryPoint = join(x, z, true)
		if dryLeg then
			joinBy(dryLeg, dryPoint, 0)
		end
	end
	return out
end

local function hops(via: { Point }, n: Node, spot: Point): number
	local total, at = 0, spot
	for _, p in via do
		total += dist(at.x, at.z, p.x, p.z)
		at = p
	end
	return total + dist(at.x, at.z, n.x, n.z)
end

-- Waypoints for a camper at (fromX, fromZ) walking to (toX, toZ): a hop onto the network (out through the door from
-- inside a walk-in), along it to the site's stop when siteId is given (else to the network point nearest the target),
-- then the last hop to the target. A target on the network's last edge ends the walk there instead of past it and
-- back; points within a stud of the one before are dropped. Starts at the from point, ends at the target.
function Routes.path(fromX: number, fromZ: number, toX: number, toZ: number, siteId: string?): { Point }
	if siteId then
		Routes.stop(siteId)
	end
	local from, to = point(fromX, fromZ), point(toX, toZ)
	if dist(fromX, fromZ, toX, toZ) < 1 then
		return if fromX == toX and fromZ == toZ then { from } else { from, to }
	end
	build()
	local starts = ends(fromX, fromZ)
	local finishes = if siteId then { { node = stopNode[siteId], via = {}, toll = 0 } } else ends(toX, toZ)
	local route: { Point } = {}
	local bestCost = math.huge
	for _, s in starts do
		for _, f in finishes do
			-- Both ends on one edge: straight along it.
			local straight = s.other ~= nil
				and f.other ~= nil
				and ((s.node == f.node and s.other == f.other) or (s.node == f.other and s.other == f.node))
			local cost = s.toll + f.toll
			if straight then
				local a, b = s.via[1], f.via[1]
				cost += dist(from.x, from.z, a.x, a.z) + dist(a.x, a.z, b.x, b.z) + dist(b.x, b.z, to.x, to.z)
			else
				cost += hops(s.via, nodes[s.node], from) + (tree(s.node).cost[f.node] or math.huge) + hops(
					f.via,
					nodes[f.node],
					to
				)
			end
			if cost < bestCost then
				bestCost = cost
				route = table.clone(s.via)
				for _, p in if straight then {} else walk(s.node, f.node) do
					table.insert(route, p)
				end
				for k = #f.via, 1, -1 do
					table.insert(route, f.via[k])
				end
			end
		end
	end
	-- A target on the last edge: stop on it there rather than walk on to the stop and back, unless that cuts the corner
	-- of the stairs or the bridge.
	local n = #route
	if n >= 2 then
		local last, before = route[n], route[n - 1]
		local turn = (last.x - before.x) * (toX - last.x) + (last.z - before.z) * (toZ - last.z)
		if
			turn < 0
			and Paths.pointToSegment(toX, toZ, before, last) <= ON_LEG
			and not Treads.overSide(before.x, before.z, toX, toZ)
		then
			table.remove(route)
		end
	end
	local out = { from }
	for _, p in route do
		if dist(p.x, p.z, out[#out].x, out[#out].z) >= 1 then
			table.insert(out, p)
		end
	end
	-- The last hop from a point within a stud of where it was meant to start can still cut a corner of the stairs.
	local leave = route[#route]
	if #out > 1 and leave and Treads.overSide(out[#out].x, out[#out].z, toX, toZ) then
		out[#out] = leave
	end
	while #out > 1 and dist(toX, toZ, out[#out].x, out[#out].z) < 1 do
		table.remove(out)
	end
	table.insert(out, to)
	return out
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
