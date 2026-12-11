--!strict
-- The camp's one walkable network as centreline segments, transcribed from the layout dataset's roads_and_paths
-- (valley_sites.json): the county road, the drop-off loop, main street and every trail, plus the links the dataset
-- leaves out (a parking spur, two connectors and three stairs flights) so the network is one piece.
-- A "stairs" segment is a flight of Greybox.stairs: its rise over its length stays within the 1:2 step slope.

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

-- Main street first: the network's spine from the welcome bridge to the campfire.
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

-- Every dataset trail, 8 wide. A pair listed in `stairs` is a flight: its pad-to-pad run is too short for the
-- walk grade (creek bridge -> stair B -> cabin 4, cabin 6 -> stair C -> cabin 7).
local TRAILS: { { pts: { { number } }, stairs: { number }? } } = {
	{ pts = { { 0, 145 }, { 44, 142 } } },
	{ pts = { { 0, 110 }, { -82, 118 }, { -168, 118 } } },
	{ pts = { { -82, 118 }, { -115, 72 }, { -142, 45 } } },
	{ pts = { { 0, 85 }, { 48, 88 } } },
	{ pts = { { 0, 95 }, { -40, 98 } } },
	{ pts = { { -24, 4 }, { -38, 2 } } },
	{ pts = { { -38, 2 }, { -44, -55 } } },
	{ pts = { { -44, -55 }, { -52, -98 }, { -68, -122 } } },
	{ pts = { { 22, 72 }, { 58, 50 }, { 66, 42 } } },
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

-- Links the dataset leaves out. The terrace 1 trail starts at the mess hall's corner, short of main street.
seg("path", 22, 72, 0, 64, FOOT)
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

return table.freeze(Paths)
