--!strict
-- The camp's one walkable network as centreline segments, transcribed from the layout dataset's roads_and_paths
-- (valley_sites.json): the county road, the drop-off loop, main street and every trail, plus the links the dataset
-- leaves out (a parking spur, two connectors and three stairs flights) so the network is one piece.
-- A "stairs" segment is a flight of Greybox.stairs: its rise over its length stays within the 1:2 step slope.

local Greybox = require("./Greybox")
local Props = require("./Props")
local Scale = require("./Scale")
local Sites = require("./Sites")

export type Point = Sites.Point
export type Kind = "road" | "drive" | "street" | "path" | "stairs"
export type Segment = { kind: Kind, a: Point, b: Point, width: number }

local Paths = {}

local FOOT = Scale.FOOTPATH_WIDTH
-- The drop-off loop's drive runs midway between the dataset's outer (32 x 24) and inner (14 x 10) ellipses.
local LOOP = { cx = 0, cz = 208, rx = 23, rz = 17, width = 16, sides = 12 }
local SPUR_WIDTH = 10

local segments: { Segment } = {}

local function seg(kind: Kind, ax: number, az: number, bx: number, bz: number, width: number)
	table.insert(
		segments,
		table.freeze({
			kind = kind,
			a = table.freeze({ x = ax, z = az }),
			b = table.freeze({ x = bx, z = bz }),
			width = width,
		})
	)
end

-- Main street first: the network's spine from the drop-off loop down to the lake shore.
seg("street", 0, 188, 0, 85, Scale.MAIN_STREET_WIDTH)
seg("street", 0, 85, -2, 15, 10)
seg("street", -2, 15, -24, 4, 10)

-- The county road from the arch out to the world edge.
seg("road", 0, 232, 0, 360, Scale.ROAD_WIDTH)

-- The drop-off loop, and a spur from its east side into the parking bay.
for i = 0, LOOP.sides - 1 do
	local t0, t1 = 2 * math.pi * i / LOOP.sides, 2 * math.pi * (i + 1) / LOOP.sides
	seg(
		"drive",
		LOOP.cx + LOOP.rx * math.cos(t0),
		LOOP.cz + LOOP.rz * math.sin(t0),
		LOOP.cx + LOOP.rx * math.cos(t1),
		LOOP.cz + LOOP.rz * math.sin(t1),
		LOOP.width
	)
end
seg("drive", LOOP.cx + LOOP.rx, LOOP.cz, 42, 212, SPUR_WIDTH)

-- The drop-off zone at the loop's -Z apex: arriving cars stop on its painted box.
Paths.DROP_OFF = (function(): Point
	local apex: Point? = nil
	for _, s in segments do
		if s.kind == "drive" then
			for _, p in { s.a, s.b } do
				if apex == nil or p.z < apex.z then
					apex = p
				end
			end
		end
	end
	return apex :: Point
end)()

-- Every dataset trail, 8 wide. A pair listed in `stairs` is a flight: its pad-to-pad run is too short for the
-- walk grade (creek bridge -> stair B -> cabin 4, cabin 6 -> stair C -> cabin 7).
local TRAILS: { { pts: { { number } }, stairs: { number }? } } = {
	{ pts = { { 0, 145 }, { 44, 142 } } },
	{ pts = { { 0, 110 }, { -82, 118 }, { -168, 118 } } },
	{ pts = { { -82, 118 }, { -115, 72 }, { -142, 45 } } },
	{ pts = { { 0, 85 }, { 54, 88 } } },
	{ pts = { { 0, 95 }, { -40, 98 } } },
	-- The dock trail from main street's end; the campfire ring's own trail leaves main street at its bend.
	{ pts = { { -24, 4 }, { -38, 2 } } },
	{ pts = { { -38, 2 }, { -44, -55 } } },
	{ pts = { { -2, 15 }, { 0, -33 } } },
	{ pts = { { -44, -55 }, { -52, -98 }, { -68, -122 } } },
	{ pts = { { 40, 62 }, { 58, 50 }, { 66, 42 } } },
	{ pts = { { 66, 42 }, { 112, 32 } } },
	{ pts = { { 66, 42 }, { 82, 2 }, { 66, -32 }, { 112, -40 } } },
	{ pts = { { 82, 2 }, { 122, 12 }, { 148, 12 } } },
	{ pts = { { 156, 40 }, { 168, 8 }, { 158, -24 } } },
	{ pts = { { 142, 68 }, { 156, 40 } } },
	{ pts = { { 66, -32 }, { 68, -72 }, { 82, -105 } } },
	{ pts = { { 68, -72 }, { 32, -112 }, { 32, -142 }, { 52, -148 } }, stairs = { 3 } },
	{ pts = { { 58, -152 }, { 86, -162 }, { 118, -172 } }, stairs = { 1 } },
	{ pts = { { 86, -162 }, { 94, -196 } } },
	{ pts = { { 86, -162 }, { 52, -182 } } },
	-- cabin 8 -> stargazing bends at (46, -274), too steep to walk: the straight flight below carries the climb.
	{
		pts = { { 94, -196 }, { 92, -220 }, { 116, -236 }, { 82, -252 }, { 46, -274 }, { 18, -282 } },
		stairs = { 1, 2 },
	},
}
for _, trail in TRAILS do
	for i = 1, #trail.pts - 1 do
		local a, b = trail.pts[i], trail.pts[i + 1]
		local kind: Kind = if trail.stairs and table.find(trail.stairs, i) then "stairs" else "path"
		seg(kind, a[1], a[2], b[1], b[2], FOOT)
	end
end

-- Links the dataset leaves out. The terrace 1 trail starts beside the mess hall's east wall, reached from main street
-- along the hall's back wall and up its east side.
seg("path", -1, 43, 40, 43, FOOT)
seg("path", 40, 43, 40, 62, FOOT)
-- Staircase A's flight from its pad (33) up to cabin 2's pad (40), and across the pad to the terrace 2A trail.
seg("stairs", 142, 12, 158, 12, FOOT)
seg("path", 158, 12, 168, 8, FOOT)
-- The summit flight from cabin 8's pad (58) to the stargazing deck (76): two flights and a landing, 42 run.
seg("path", 82, -252, 72, -257, FOOT)
seg("stairs", 72, -257, 32, -275, FOOT)

Paths.SEGMENTS = table.freeze(segments)

-- Distance from p to the segment a-b.
local function pointToSegment(px: number, pz: number, a: Point, b: Point): number
	local dx, dz = b.x - a.x, b.z - a.z
	local len2 = dx * dx + dz * dz
	local t = if len2 == 0 then 0 else math.clamp(((px - a.x) * dx + (pz - a.z) * dz) / len2, 0, 1)
	return math.sqrt((px - a.x - t * dx) ^ 2 + (pz - a.z - t * dz) ^ 2)
end
Paths.pointToSegment = pointToSegment

local function cross(o: Point, a: Point, b: Point): number
	return (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x)
end

-- Shortest distance between two centrelines (0 when they cross).
local function segmentDistance(s1: Segment, s2: Segment): number
	local d1, d2 = cross(s2.a, s2.b, s1.a), cross(s2.a, s2.b, s1.b)
	local d3, d4 = cross(s1.a, s1.b, s2.a), cross(s1.a, s1.b, s2.b)
	if ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0)) then
		return 0
	end
	return math.min(
		pointToSegment(s1.a.x, s1.a.z, s2.a, s2.b),
		pointToSegment(s1.b.x, s1.b.z, s2.a, s2.b),
		pointToSegment(s2.a.x, s2.a.z, s1.a, s1.b),
		pointToSegment(s2.b.x, s2.b.z, s1.a, s1.b)
	)
end

-- Whether two segments' surfaces meet: centrelines within the sum of their half widths.
function Paths.touches(s1: Segment, s2: Segment): boolean
	return segmentDistance(s1, s2) <= (s1.width + s2.width) / 2
end

-- The segment whose centreline is nearest p, and that distance.
function Paths.nearest(p: Point): (number, number)
	local best, bestDistance = 1, math.huge
	for i, s in segments do
		local d = pointToSegment(p.x, p.z, s.a, s.b)
		if d < bestDistance then
			best, bestDistance = i, d
		end
	end
	return best, bestDistance
end

-- Segment indices reachable from the segment nearest the spawn.
function Paths.reachable(): { [number]: boolean }
	local start = Paths.nearest(Sites.SPAWN)
	local seen: { [number]: boolean } = { [start] = true }
	local queue = { start }
	while #queue > 0 do
		local i = table.remove(queue) :: number
		for j, s in segments do
			if not seen[j] and Paths.touches(segments[i], s) then
				seen[j] = true
				table.insert(queue, j)
			end
		end
	end
	return seen
end

-- What CampBuilder builds -------------------------------------------------------------------------------------------
-- The dataset ends trails at building centres and runs some through buildings. The built network is SEGMENTS with
-- every part inside a walk-in shell's footprint cut away (the terrain is walkable everywhere, so people walk round),
-- trails ended at the edge of every site with solid props, and one door stub per walk-in shell.

export type Rect = { xMin: number, xMax: number, zMin: number, zMax: number }
export type Door = { id: string, start: Point, approach: Point, segments: { Segment } }

local MARGIN = 1 -- a footprint's margin round a shell's outer walls
-- A door stub starts this far out of the door: at the outer edge of the porch deck (Greybox.exterior's, 5 deep) every
-- walk-in here has. The gatehouse, the one shell without a porch, is CampBuilder's arch dressing, not a walk-in here.
local DOOR_OUT = 5
local APPROACH_OUT = 8 -- a door's approach point, straight out of the door
local MIN_PIECE = 0.5 -- a cut piece shorter than this is dropped
local SAMPLE = 0.5 -- spacing of the points a door stub may join the network at

local function point(x: number, z: number): Point
	return table.freeze({ x = x, z = z })
end

local function piece(s: Segment, a: Point, b: Point): Segment
	return table.freeze({ kind = s.kind, a = a, b = b, width = s.width })
end

-- A door stub leg: footpath width.
local function leg(a: Point, b: Point): Segment
	return table.freeze({ kind = "path" :: Kind, a = a, b = b, width = FOOT })
end

-- The parameter interval of a -> b inside the closed rectangle, if any (Liang-Barsky).
local function span(a: Point, b: Point, r: Rect): (number?, number)
	local dx, dz = b.x - a.x, b.z - a.z
	local t0, t1 = 0, 1
	for _, pq in
		{
			{ -dx, a.x - r.xMin },
			{ dx, r.xMax - a.x },
			{ -dz, a.z - r.zMin },
			{ dz, r.zMax - a.z },
		}
	do
		local p, q = pq[1], pq[2]
		if p == 0 then
			if q < 0 then
				return nil, 0
			end
		elseif p < 0 then
			t0 = math.max(t0, q / p)
		else
			t1 = math.min(t1, q / p)
		end
	end
	if t0 > t1 then
		return nil, 0
	end
	return t0, t1
end

-- Whether the straight line a -> b stays out of every rectangle, touching allowed.
local function clear(a: Point, b: Point, rects: { Rect }): boolean
	for _, r in rects do
		local t0, t1 = span(a, b, r)
		if t0 ~= nil and t1 - t0 > 1e-9 then
			return false
		end
	end
	return true
end

-- The pieces of s outside every rectangle.
local function cut(s: Segment, rects: { Rect }): { Segment }
	local spans: { { number } } = {}
	for _, r in rects do
		local t0, t1 = span(s.a, s.b, r)
		if t0 ~= nil and t1 - t0 > 1e-9 then
			table.insert(spans, { t0, t1 })
		end
	end
	table.sort(spans, function(p, q)
		return p[1] < q[1]
	end)
	local len = math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
	local function at(t: number): Point
		return if t == 0
			then s.a
			elseif t == 1 then s.b
			else point(s.a.x + (s.b.x - s.a.x) * t, s.a.z + (s.b.z - s.a.z) * t)
	end
	local out: { Segment } = {}
	local function keep(t0: number, t1: number)
		if (t1 - t0) * len >= MIN_PIECE then
			table.insert(out, if t0 == 0 and t1 == 1 then s else piece(s, at(t0), at(t1)))
		end
	end
	local t = 0
	for _, p in spans do
		if p[1] > t then
			keep(t, p[1])
		end
		t = math.max(t, p[2])
	end
	if t < 1 then
		keep(t, 1)
	end
	return out
end

-- The segments with every part inside a footprint cut away: one crossing a footprint becomes two pieces, one
-- ending inside is shortened, one wholly inside is dropped.
function Paths.clip(list: { Segment }, rects: { Rect }): { Segment }
	local out: { Segment } = {}
	for _, s in list do
		for _, p in cut(s, rects) do
			table.insert(out, p)
		end
	end
	return out
end

-- Every walk-in shell's site and footprint: its outer walls grown by MARGIN, axis-aligned (every yaw is 0 or pi).
type WalkIn = { site: Sites.Site, shell: Scale.Building, footprint: Rect }
local walkIns: { WalkIn } = {}
local footprints: { Rect } = {}
for _, site in Sites.all() do
	local kind = Sites.shellKind(site.id)
	if kind then
		local shell = Scale.BUILDINGS[kind]
		local hx, hz = shell.width / 2 + Scale.WALL + MARGIN, shell.depth / 2 + Scale.WALL + MARGIN
		if math.abs(math.sin(site.yaw or 0)) > 0.7 then
			hx, hz = hz, hx
		end
		local footprint =
			table.freeze({ xMin = site.x - hx, xMax = site.x + hx, zMin = site.z - hz, zMax = site.z + hz })
		table.insert(walkIns, { site = site, shell = shell, footprint = footprint })
		table.insert(footprints, footprint)
	end
end

-- The point `out` studs straight out of a walk-in shell's door (local -Z turned by its yaw).
local function outOfDoor(w: WalkIn, out: number): Point
	local yaw = w.site.yaw or 0
	local reach = w.shell.depth / 2 + Scale.WALL + out
	return point(w.site.x - math.sin(yaw) * reach, w.site.z - math.cos(yaw) * reach)
end

-- A flight ending at a walk-in centre ends at that building's door approach instead when it reaches it without
-- crossing the footprint; then every segment, flights included, is clipped out of the footprints.
local retargeted: { Segment } = {}
for _, s in segments do
	local a, b = s.a, s.b
	if s.kind == "stairs" then
		for _, w in walkIns do
			local approach = outOfDoor(w, APPROACH_OUT)
			if a.x == w.site.x and a.z == w.site.z and clear(b, approach, { w.footprint }) then
				a = approach
			elseif b.x == w.site.x and b.z == w.site.z and clear(a, approach, { w.footprint }) then
				b = approach
			end
		end
	end
	table.insert(retargeted, piece(s, a, b))
end
-- A site with solid props (Props): a trail ends where its strip clears the pad by PROP_CLEAR, and the pad is walked
-- across between the props.
local cuts: { Rect } = table.clone(footprints)
local PROP_CLEAR = FOOT / 2 + 1
local propSites: { [string]: boolean } = {}
for _, p in Props.all() do
	propSites[p.site] = true
end
for _, site in Sites.all() do
	local hx, hz = Sites.halves(site)
	if propSites[site.id] then
		hx, hz = hx + PROP_CLEAR, hz + PROP_CLEAR
	elseif site.id ~= "creek_bridge_upper" then
		continue
	end
	-- The upper creek bridge lands on the snack shack's east wall, so the dataset's snack shack trail ends on the
	-- creek's east bank short of its deck; the shack's door stub serves the shack from the athletics trail.
	table.insert(cuts, table.freeze({ xMin = site.x - hx, xMax = site.x + hx, zMin = site.z - hz, zMax = site.z + hz }))
end
local built = Paths.clip(retargeted, cuts)

-- Points a door stub may join: along every strip, and a flight's two ends.
local joins: { Point } = {}
for _, s in built do
	if s.kind == "stairs" then
		table.insert(joins, s.a)
		table.insert(joins, s.b)
	else
		local len = math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
		local n = math.max(1, math.ceil(len / SAMPLE))
		for k = 0, n do
			table.insert(joins, point(s.a.x + (s.b.x - s.a.x) * k / n, s.a.z + (s.b.z - s.a.z) * k / n))
		end
	end
end

-- The join point nearest p, if `reachable`, only among those the straight line from p reaches clear of every
-- footprint. A stub is at least MIN_PIECE long, even from a door that opens onto the network.
local function nearestJoin(p: Point, reachable: boolean): Point?
	local best: Point?, bestDistance = nil, math.huge
	for _, q in joins do
		local d = math.sqrt((q.x - p.x) ^ 2 + (q.z - p.z) ^ 2)
		if d >= MIN_PIECE and d < bestDistance and (not reachable or clear(p, q, footprints)) then
			best, bestDistance = q, d
		end
	end
	return best
end

-- Doors whose nearest join is on another terrace too close for the walk grade: the stub runs out to the approach
-- point and on as a flight to a point on that terrace's pad (`site`), climbing from pad height to pad height (the
-- Sites y values the height function holds there). A flight onto a higher pad ends on its edge so no step is buried.
local DOOR_FLIGHTS: { [string]: { site: string, x: number, z: number } } = {
	lodge_2 = { site = "hammocks", x = 142, z = 57 }, -- the grove's south edge, 12 up
	cabin_8 = { site = "stair_c", x = 92, z = -220 }, -- staircase C's pad, 8 down
}
local byId: { [string]: Sites.Site } = {}
for _, site in Sites.all() do
	byId[site.id] = site
end

-- Each door stub runs from just outside the door straight to the nearest join, or, when that line would cross a
-- footprint, out to the approach point first and on to the nearest join reached from there.
local doors: { Door } = {}
for _, w in walkIns do
	local start, approach = outOfDoor(w, DOOR_OUT), outOfDoor(w, APPROACH_OUT)
	local legs: { Segment } = {}
	local near = nearestJoin(start, false) :: Point
	local flight = DOOR_FLIGHTS[w.site.id]
	if flight then
		local top = point(flight.x, flight.z)
		local _, run = Greybox.stairs(math.abs(byId[flight.site].y - w.site.y))
		local len = math.sqrt((top.x - approach.x) ^ 2 + (top.z - approach.z) ^ 2)
		assert(run <= len, `{w.site.id}'s door flight needs {run} of run and has {len}`)
		table.insert(legs, leg(start, approach))
		table.insert(legs, table.freeze({ kind = "stairs" :: Kind, a = approach, b = top, width = FOOT }))
		-- Across the pad to the network when the flight does not land on it (a prop site's trail stops short).
		local joined = false
		for _, s in built do
			joined = joined or pointToSegment(top.x, top.z, s.a, s.b) < 1e-6
		end
		if not joined then
			table.insert(legs, leg(top, nearestJoin(top, true) :: Point))
		end
	elseif clear(start, near, footprints) then
		table.insert(legs, leg(start, near))
	else
		local onward = nearestJoin(approach, true)
		assert(onward, `{w.site.id}'s door approach reaches no path`)
		table.insert(legs, leg(start, approach))
		table.insert(legs, leg(approach, onward))
	end
	for _, l in legs do
		table.insert(built, l)
	end
	table.insert(
		doors,
		table.freeze({ id = w.site.id, start = start, approach = approach, segments = table.freeze(legs) })
	)
end

Paths.BUILT = table.freeze(built)
Paths.DOORS = table.freeze(doors)

-- What a terrain painter paints ------------------------------------------------------------------------------------
-- The ground under every built strip takes its kind's material; a stairs flight is a built part and paints nothing.

export type Grid = { size: number, xHalf: number, zMin: number, zMax: number }

-- Which kind wins where strips overlap: the widest, most important one.
local RANK: { [string]: number } = { road = 4, drive = 3, street = 2, path = 1 }
local PAINT_PAST = 1 -- a column is painted when its centre is within a strip's half width plus this

-- The kind of strip covering (x, z): within half its width of its centreline, the highest RANK winning.
function Paths.surface(x: number, z: number): Kind?
	local best: Kind?, bestRank = nil, 0
	for _, s in built do
		local rank = RANK[s.kind]
		if rank and rank > bestRank and pointToSegment(x, z, s.a, s.b) <= s.width / 2 then
			best, bestRank = s.kind, rank
		end
	end
	return best
end

-- The key raster() files column (i, k) under: i counts columns along x from 1, k along z.
function Paths.columnKey(i: number, k: number): number
	return i * 65536 + k
end

-- Every grid column whose centre (x = -xHalf + (i - 0.5) * size, z = zMin + (k - 0.5) * size) is within a strip's
-- half width + PAINT_PAST, by columnKey, with the kind surface() names there (the highest RANK within PAINT_PAST
-- otherwise). Each strip visits only the columns round it; a column inside a walk-in footprint is never painted.
function Paths.raster(grid: Grid): { [number]: Kind }
	local size = grid.size
	local nx, nz = (2 * grid.xHalf) // size, (grid.zMax - grid.zMin) // size
	local score: { [number]: number } = {}
	local out: { [number]: Kind } = {}
	for _, s in built do
		local rank = RANK[s.kind]
		if rank then
			local reach = s.width / 2 + PAINT_PAST
			local i0 = math.max(1, math.floor((math.min(s.a.x, s.b.x) - reach + grid.xHalf) / size) + 1)
			local i1 = math.min(nx, math.floor((math.max(s.a.x, s.b.x) + reach + grid.xHalf) / size) + 1)
			local k0 = math.max(1, math.floor((math.min(s.a.z, s.b.z) - reach - grid.zMin) / size) + 1)
			local k1 = math.min(nz, math.floor((math.max(s.a.z, s.b.z) + reach - grid.zMin) / size) + 1)
			for i = i0, i1 do
				local x = -grid.xHalf + (i - 0.5) * size
				for k = k0, k1 do
					local z = grid.zMin + (k - 0.5) * size
					local d = pointToSegment(x, z, s.a, s.b)
					if d <= reach then
						-- a strip covering the centre outranks every strip that only comes within PAINT_PAST
						local value = rank + (if d <= s.width / 2 then 10 else 0)
						local key = Paths.columnKey(i, k)
						if value > (score[key] or 0) then
							score[key], out[key] = value, s.kind
						end
					end
				end
			end
		end
	end
	for key in out do
		local i, k = key // 65536, key % 65536
		local x, z = -grid.xHalf + (i - 0.5) * size, grid.zMin + (k - 0.5) * size
		for _, f in footprints do
			if x > f.xMin and x < f.xMax and z > f.zMin and z < f.zMax then
				out[key] = nil
				break
			end
		end
	end
	return out
end

return table.freeze(Paths)
