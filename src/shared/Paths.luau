--!strict
-- The camp's one walkable network, hand-authored as polylines of explicit waypoints: the county road, the drop-off
-- loop, main street and every trail. No line enters a walk-in building: each trail passes in front of the doors and
-- round the buildings, a short door leg runs from every walk-in's porch out to it, and each open site's trail ends on
-- its pad's edge. A "stairs" segment is a flight of Greybox.stairs: its rise over its length stays within the 1:2 step
-- slope. CampBuilder builds exactly these segments (BUILT is SEGMENTS): the flights as parts, every other leg painted
-- into the terrain (raster, MATERIAL).

local Scale = require("./Scale")
local Sites = require("./Sites")

export type Point = Sites.Point
export type Kind = "road" | "drive" | "street" | "path" | "stairs"
export type Segment = { kind: Kind, a: Point, b: Point, width: number }
export type Rect = { xMin: number, xMax: number, zMin: number, zMax: number }
export type Door = { id: string, start: Point, approach: Point, segments: { Segment } }

local Paths = {}

local FOOT = Scale.FOOTPATH_WIDTH
-- The drop-off loop's drive runs midway between the dataset's outer (32 x 24) and inner (14 x 10) ellipses.
local LOOP = { cx = 0, cz = 208, rx = 23, rz = 17, width = 16, sides = 12 }
local SPUR_WIDTH = 10
local MARGIN = 1 -- a footprint's margin round a shell's outer walls
-- A door leg starts this far out of the door: at the outer edge of the porch deck (Greybox.exterior's, 5 deep) every
-- walk-in here has. The gatehouse, the one shell without a porch, is CampBuilder's arch dressing, not a walk-in here.
local DOOR_OUT = 5

local segments: { Segment } = {}

local function point(x: number, z: number): Point
	return table.freeze({ x = x, z = z })
end

local function seg(kind: Kind, a: Point, b: Point, width: number): Segment
	local s = table.freeze({ kind = kind, a = a, b = b, width = width })
	table.insert(segments, s)
	return s
end

-- A polyline of waypoints { x, z } (a Point passes through as is); the legs listed in `stairs` are flights.
local function line(kind: Kind, width: number, pts: { any }, stairs: { number }?)
	local prev: Point? = nil
	for i, p in pts do
		local q: Point = if p.x ~= nil then p else point(p[1], p[2])
		if prev then
			seg(if stairs and table.find(stairs, i - 1) then "stairs" else kind, prev, q, width)
		end
		prev = q
	end
end

-- The county road from the arch out to the world edge.
line("road", Scale.ROAD_WIDTH, { { 0, 232 }, { 0, 360 } })

-- The drop-off loop, and a spur from its east side into the parking bay. Paths.LOOP: its corners in order, from the
-- east side round by +Z.
local corners: { Point } = {}
for i = 0, LOOP.sides - 1 do
	local t0, t1 = 2 * math.pi * i / LOOP.sides, 2 * math.pi * (i + 1) / LOOP.sides
	local s = seg(
		"drive",
		point(LOOP.cx + LOOP.rx * math.cos(t0), LOOP.cz + LOOP.rz * math.sin(t0)),
		point(LOOP.cx + LOOP.rx * math.cos(t1), LOOP.cz + LOOP.rz * math.sin(t1)),
		LOOP.width
	)
	table.insert(corners, s.a)
end
Paths.LOOP = table.freeze(corners) :: { Point }
line("drive", SPUR_WIDTH, { corners[1], { 42, 212 } })

-- The loop's two apexes: arriving cars stop on the -Z one's painted box (the drop-off); the +Z one meets the road.
local function apex(sign: number): Point
	local best: Point? = nil
	for _, s in segments do
		if s.kind == "drive" then
			for _, p in { s.a, s.b } do
				if best == nil or sign * p.z > sign * best.z then
					best = p
				end
			end
		end
	end
	return best :: Point
end
Paths.DROP_OFF = apex(-1)
line("drive", LOOP.width, { apex(1), { 0, 232 } })

-- Main street: from the drop-off down to the mess hall's porch, east along it and down the corridor between the hall
-- and lodge 1 (13.5 wall to wall, so 9 wide), back west along the hall's back wall and down to the lake shore.
line("street", Scale.MAIN_STREET_WIDTH, { Paths.DROP_OFF, { 0, 114 } })
line("street", 10, { { 0, 114 }, { 40, 114 } })
line("street", 9, { { 40, 114 }, { 44, 110 }, { 44, 47 }, { 41, 44 } })
line("street", 10, { { 41, 44 }, { 4, 44 }, { -1, 38 }, { -2, 17 }, { -6, 12 }, { -24, 4 } })

-- The trails, FOOT wide but where `width` says a gap is too tight for it.
local TRAILS: { { pts: { { number } }, stairs: { number }?, width: number? } } = {
	-- the camp office, along the flagpole green's north side
	{ pts = { { 0, 166 }, { 44, 166 } } },
	-- the athletics: over the welcome bridge, past the snack shack, across the basketball pavilion (between its side posts) to the soccer pitch
	{ pts = { { 0, 114 }, { -40, 116 }, { -48, 116 }, { -55, 111 }, { -109, 111 }, { -115, 111 }, { -122, 116 } } },
	{ pts = { { -115, 111 }, { -115, 88 }, { -122, 81 } } },
	-- arts & crafts, east off the corridor into the pavilion between its west posts
	{ pts = { { 44, 93 }, { 62, 93 } }, width = 8 },
	-- terrace 1: lodge 1's front and on to lodge 2's
	{ pts = { { 44, 68 }, { 48, 68 } }, width = 9 },
	{ pts = { { 48, 68 }, { 70, 68 }, { 92, 68 }, { 104, 59 }, { 112, 55 } } },
	-- the washhouse, between lodge 1's back and its porch
	{ pts = { { 44, 47 }, { 44, 25 }, { 48, 21 }, { 82, 21 } } },
	-- lodge 3's front, and on south past it to archery and staircase B
	{ pts = { { 44, 25 }, { 43, -2 }, { 47, -6 }, { 62, -6 } } },
	{ pts = { { 43, -2 }, { 40, -14 }, { 40, -52 }, { 48, -62 }, { 68, -72 } } },
	{ pts = { { 68, -72 }, { 80, -78 } } },
	-- the south loop round lodge 4 up to staircase A, and back down to lodge 4's front from the north; its front sits in
	-- a cut below cabin 3's bank, so from the east a flight climbs out of it to the loop
	{
		pts = { { 68, -72 }, { 90, -64 }, { 136, -64 }, { 140, -60 }, { 140, 1 }, { 138, 10 }, { 148, 22 } },
		stairs = { 6 },
	},
	{ pts = { { 140, 1 }, { 108, 1 }, { 100, -4 }, { 100, -10 }, { 104, -14 }, { 112, -14 } } },
	{ pts = { { 112, -14 }, { 126, -14 }, { 140, -14 } }, stairs = { 2 } },
	-- terrace 2A: cabins 1 and 2 face each other across one trail; cabin 3's front
	{ pts = { { 148, 22 }, { 154, 24 }, { 168, 24 } } },
	{ pts = { { 148, 22 }, { 150, 16 }, { 150, -4 }, { 154, -8 }, { 158, -8 } } },
	-- staircase B up to terrace 2B and along cabin 4's and cabin 5's fronts
	{
		pts = {
			{ 68, -72 },
			{ 40, -104 },
			{ 36, -124 },
			{ 44, -143 },
			{ 56, -148 },
			{ 74, -141 },
			{ 86, -142 },
			{ 100, -146 },
			{ 118, -152 },
		},
		stairs = { 5 },
	},
	-- off staircase B's pad, between it and cabin 4 (the terrace above holds no grade down to it), to the guitar clearing
	-- and cabin 6's front, 9 wide between the clearing and cabin 4
	{
		pts = { { 56, -148 }, { 57, -153.5 }, { 64, -157 }, { 68.5, -162 }, { 68.5, -173.5 }, { 72.5, -178 } },
		width = 9,
	},
	{ pts = { { 68.5, -172 }, { 64, -176 } }, width = 9 },
	{ pts = { { 72.5, -178 }, { 94, -178 } } },
	-- staircase C: a flight up to just below its level pad, and from there one on to cabin 7 and
	-- (DOOR_FLIGHTS) one to cabin 8
	{
		pts = { { 76, -178 }, { 76, -190 }, { 76, -209 }, { 80, -214 }, { 93, -215 }, { 97, -215 }, { 116, -214 } },
		stairs = { 2, 6 },
	},
	{ pts = { { 93, -215 }, { 97, -225 } } },
	-- the summit: from cabin 8's door leg along its terrace to the flight up to the stargazing deck
	{ pts = { { 82, -233 }, { 72, -232 }, { 33, -268 } }, stairs = { 2 } },
	-- the lake shore: past the dock and its canoe rack to the creek mouth, facing the waterslide; and the campfire ring's trail
	{ pts = { { -24, 4 }, { -34, 2 }, { -39, -4 }, { -42, -55 }, { -42.6, -57.5 }, { -43, -88 }, { -48, -100 } } },
	{ pts = { { -42, -55 }, { -44, -55 } } },
	{ pts = { { -2, 17 }, { 0, -3 } }, width = 8 },
}
for _, trail in TRAILS do
	line("path", trail.width or FOOT, trail.pts, trail.stairs)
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

-- Each walk-in's door leg: from its porch's outer edge out to this point on the trail passing its front.
local DOOR_ENDS: { [string]: { number } } = {
	mess_hall = { 7, 114 },
	camp_office = { 44, 166 },
	snack_shack = { -40, 116 },
	lodge_1 = { 70, 68 },
	lodge_2 = { 112, 55 },
	washhouse = { 82, 21 },
	lodge_3 = { 62, -6 },
	lodge_4 = { 112, -14 },
	cabin_1 = { 156, 24 },
	cabin_2 = { 168, 24 },
	cabin_3 = { 158, -8 },
	cabin_4 = { 86, -142 },
	cabin_5 = { 118, -152 },
	cabin_6 = { 94, -178 },
	cabin_7 = { 116, -214 },
	cabin_8 = { 82, -233 },
}
-- Doors on a terrace too close to another for the walk grade: a flight runs on from the door leg's end to a point on
-- that terrace (lodge 2 up to the hammock grove's south edge; cabin 8 down to staircase C's pad).
type DoorFlight = { to: { number }, width: number? }
local DOOR_FLIGHTS: { [string]: DoorFlight } = {
	lodge_2 = { to = { 144, 57 }, width = 8 }, -- slanted and narrower to pass between the grove's south hammock posts
	cabin_8 = { to = { 97, -225 } },
}

-- The point `out` studs straight out of a walk-in shell's door (local -Z turned by its yaw).
local function outOfDoor(w: WalkIn, out: number): Point
	local yaw = w.site.yaw or 0
	local reach = w.shell.depth / 2 + Scale.WALL + out
	return point(w.site.x - math.sin(yaw) * reach, w.site.z - math.cos(yaw) * reach)
end

local doors: { Door } = {}
for _, w in walkIns do
	local id = w.site.id
	local e = assert(DOOR_ENDS[id], `{id} has no door leg`)
	local start, approach = outOfDoor(w, DOOR_OUT), point(e[1], e[2])
	local legs = { seg("path", start, approach, FOOT) }
	local flight = DOOR_FLIGHTS[id]
	if flight then
		table.insert(legs, seg("stairs", approach, point(flight.to[1], flight.to[2]), flight.width or FOOT))
	end
	table.insert(doors, table.freeze({ id = id, start = start, approach = approach, segments = table.freeze(legs) }))
end

Paths.SEGMENTS = table.freeze(segments)
Paths.BUILT = Paths.SEGMENTS
Paths.DOORS = table.freeze(doors)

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

local built = segments

-- What the terrain paints ------------------------------------------------------------------------------------------
-- The walkable network is painted into the terrain: every leg's columns take its kind's material; a stairs flight is
-- a built part and paints nothing.

export type Grid = { size: number, xHalf: number, zMin: number, zMax: number }

-- The terrain material (an Enum.Material name) each painted kind's columns take.
Paths.MATERIAL = table.freeze({ path = "Ground", street = "Cobblestone", drive = "Asphalt", road = "Asphalt" }) :: {
	[string]: string,
}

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

-- Whether (x, z) is under a flight's treads.
local function underFlight(x: number, z: number): boolean
	for _, s in built do
		if s.kind == "stairs" then
			local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
			local len2 = dx * dx + dz * dz
			local along = (x - s.a.x) * dx + (z - s.a.z) * dz
			local side = math.abs((x - s.a.x) * dz - (z - s.a.z) * dx) / math.sqrt(len2)
			if along > 0 and along < len2 and side < s.width / 2 then
				return true
			end
		end
	end
	return false
end

-- The key raster() files column (i, k) under: i counts columns along x from 1, k along z.
function Paths.columnKey(i: number, k: number): number
	return i * 65536 + k
end

-- Every grid column whose centre (x = -xHalf + (i - 0.5) * size, z = zMin + (k - 0.5) * size) is within a strip's
-- half width + PAINT_PAST, by columnKey, with the kind surface() names there (the highest RANK within PAINT_PAST
-- otherwise, but never under a flight's side). Each strip visits only the columns round it; a column inside a walk-in
-- footprint is never painted.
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
					if d <= s.width / 2 or (d <= reach and not underFlight(x, z)) then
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
