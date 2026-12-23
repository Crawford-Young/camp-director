--!strict
-- The camp's height function, built from the layout dataset (valley_sites.json): each contour band is a terrace
-- level eased into its neighbours, the lake sinks inside its water polygon behind a sand beach, the creek cuts a
-- channel from the headwall through the lake and out of the mouth, every flat site sits exactly at its dataset y,
-- and every path keeps a walkable profile between them (banks of at most BANK beside them). Pure and seeded (own
-- value noise, only outside the boundary fence), so Lune tests the terrain Studio builds.

local Boundary = require("./Boundary")
local Paths = require("./Paths")
local Scale = require("./Scale")
local Sites = require("./Sites")

export type Point = Sites.Point
export type Contour = { label: string, lo: number, hi: number, level: number, poly: { Point } }

local Heightmap = {}

Heightmap.SEED = 9
Heightmap.GRID = 4
Heightmap.X_HALF = 260
Heightmap.Z_MIN = -360
Heightmap.Z_MAX = 360
Heightmap.LAKE_WATER_Y = 16
Heightmap.LAKE_BED_Y = 4

local BLUR = 5 -- grid cells each side: a band edge eases over 2 * BLUR * GRID studs
local NOISE_AMP, NOISE_SCALE, NOISE_RAMP = 10, 60, 30 -- the ramp: studs outside the fence to full noise
local BANK = 1 -- steepest cut or fill (rise per run) beside a pad or a path
local BEACH_Y0, BEACH_Y1, BEACH_RUN = 16.5, 17.5, 12 -- the beach rises from the water's edge over BEACH_RUN
local FOOTHILL_FROM, FOOTHILL_EASE, FOOTHILL_RISE = 34, 60, 20 -- studs outside the fence, and up
local PEAK_RUN, PEAK_LOW, PEAK_RIDGE = 20, 60, 78 -- the peaks climb this near the map's edge, by low to low + ridge
local PASS_Z, PASS_HALF, PASS_EASE = 205, 120, 48 -- south of PASS_Z no mountain stands this near x = 0
local EDGE_FLOOR, EDGE_TOP, EDGE_THICK = -8, 320, 4 -- the walls round the map: from under the ground to over the peaks
local SHORE = 20 -- beyond the beach the ground eases from beach height to the band over SHORE studs
local BED_RUN = 12 -- the lake bed reaches LAKE_BED_Y this far inside the water's edge
local CREEK_HALF, CREEK_BANK, CREEK_DEPTH = 3, 6, 1.5
local INFLOW_HALF, INFLOW_BANK, INFLOW_DEPTH = 9, 5, 4.5
-- The river above the lake is a flight of level pools: the engine draws water that follows a slope as one tilted
-- slab. Each reach holds its surface from the last one's end to `till` studs down the creek (below 0 is up the
-- headwall from the creek's first point) and drops to the next over a waterfall.
local HEAD_X, HEAD_Z = -8, -260 -- the spring on the headwall
local REACHES = {
	{ name = "Headwall", till = -11, y = 69.5, half = 4, depth = 3 },
	{ name = "Plunge", till = 9, y = 45.5, half = INFLOW_HALF, depth = 6 },
	{ name = "Upper", till = 18, y = 37, half = INFLOW_HALF, depth = INFLOW_DEPTH },
	{ name = "Mid", till = 87, y = 28.5, half = INFLOW_HALF, depth = INFLOW_DEPTH },
	{ name = "Lower", till = 101, y = 24.5, half = INFLOW_HALF, depth = INFLOW_DEPTH },
	{ name = "Cove", till = 113, y = 20, half = INFLOW_HALF, depth = INFLOW_DEPTH },
}
local PLUNGE_AT, PLUNGE_RADIUS = -1, 11 -- the round pool under the headwall, on the same scale
local RIVER_REACH = PLUNGE_RADIUS + CREEK_BANK -- its widest water and its widest bank: nothing it shapes is farther out
local FREEBOARD, RIM_WIDE, RIM_SLOPE = 0.7, 2, 2.5 -- a bank lower than this over the water is raised to it
local LIP_SHOULDER = 5 -- a column and a bit
local RAISED_ROCK = 1 -- a bank raised by more than this is bare rock
local OUTLET_EASE = 24 -- under the lake, the river's bed narrows to the outlet creek's over this far
local FALL_PAST_BED = 3.75 -- the water meets its banks about this far past the bed: a curtain covers it all
local FALL_RUN = 3.5 -- a waterfall starts and lands this far either side of its lip
local CREEK_HEAD_GROUND = 56 -- the waterfall pool at the headwall
local CREEK_MOUTH_MIN = 12 -- the creek's surface never drops below this on its way out of the mouth
local CREEK_STEP = 2 -- studs between precomputed creek surface samples
local GROUND_PULL = 60 -- a free path node weighs its own ground like a neighbour this far along the path
local APRON_PAST = 1 -- a door apron reaches this far past the door's approach point

export type Fall = {
	name: string,
	top: { x: number, y: number, z: number }, -- on the water above the lip
	foot: { x: number, y: number, z: number }, -- on the water below it
	-- The curtain's two bends, as a Beam takes them: level out from the top, then straight down onto the foot.
	curve0: number,
	curve1: number,
	width: number,
}

local function points(list: { { number } }): { Point }
	local out: { Point } = {}
	for _, p in list do
		table.insert(out, table.freeze({ x = p[1], z = p[2] }))
	end
	return table.freeze(out)
end

-- hydrology, transcribed.
Heightmap.LAKE_WATER_POLY = points({
	{ -186, -125 },
	{ -145, -142 },
	{ -90, -138 },
	{ -55, -110 },
	{ -45, -60 },
	{ -45, -15 },
	{ -54, 6 },
	{ -85, 8 },
	{ -140, 4 },
	{ -182, -22 },
	{ -194, -75 },
})
Heightmap.LAKE_BEACH_POLY = points({
	{ -196, -135 },
	{ -150, -154 },
	{ -85, -152 },
	{ -42, -120 },
	{ -28, -65 },
	{ -30, -10 },
	{ -42, 18 },
	{ -82, 20 },
	{ -145, 16 },
	{ -195, -15 },
	{ -208, -75 },
})
-- Downstream order: the headwall, down the cascade into the lake, out past main street and through the mouth. The
-- dataset's (-46, 5) ran under the campfire ring's first pad and dammed it: the creek leaves the lake west of there.
Heightmap.CREEK = points({
	{ -12, -242 },
	{ -18, -195 },
	{ -34, -155 },
	{ -62, -128 },
	{ -55, -55 },
	{ -60, 9 },
	{ -60, 24 },
	{ -30, 48 },
	{ -26, 115 },
	{ -26, 182 },
	{ -28, 240 },
	{ -36, 358 },
})

-- contours, outermost first; `level` is the terrace height chosen inside each band's labelled range.
local function contour(label: string, lo: number, hi: number, level: number, poly: { { number } }): Contour
	return table.freeze({ label = label, lo = lo, hi = hi, level = level, poly = points(poly) })
end
Heightmap.CONTOURS = table.freeze({
	contour("Outer Peaks (Y=90+)", 90, math.huge, 95, { { -260, -360 }, { 260, -360 }, { 260, 360 }, { -260, 360 } }),
	contour(
		"Ridges & Forest (Y=60-85)",
		60,
		85,
		72,
		{ { -238, -338 }, { 238, -338 }, { 238, 300 }, { 160, 355 }, { -160, 355 }, { -238, 300 } }
	),
	contour(
		"Upper Terraces (Y=40-58)",
		40,
		58,
		50,
		{ { -215, -305 }, { 215, -305 }, { 215, 225 }, { 125, 345 }, { -125, 345 }, { -215, 225 } }
	),
	contour(
		"Terrace 1 & Mid Slopes (Y=25-35)",
		25,
		35,
		31,
		{ { -195, -245 }, { 165, -245 }, { 165, 190 }, { 95, 340 }, { -95, 340 }, { -195, 190 } }
	),
	contour(
		"Valley Floor & Meadow (Y=17-22)",
		17,
		22,
		20,
		{ { -190, -145 }, { 82, -145 }, { 82, 185 }, { 65, 355 }, { -65, 355 }, { -190, 185 } }
	),
	contour("Valley Mouth Apron (Y=14-16)", 14, 16, 15, { { -58, 185 }, { 58, 185 }, { 58, 360 }, { -58, 360 } }),
}) :: { Contour }

-- Geometry ------------------------------------------------------------------------------------------------------

local function inPoly(poly: { Point }, x: number, z: number): boolean
	local inside = false
	local j = #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a.z > z) ~= (b.z > z) and x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x then
			inside = not inside
		end
		j = i
	end
	return inside
end

-- Distance from p to the segment a-b and the parameter of the nearest point.
local function toSegment(px: number, pz: number, ax: number, az: number, bx: number, bz: number): (number, number)
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 == 0 then 0 else math.clamp(((px - ax) * dx + (pz - az) * dz) / len2, 0, 1)
	return math.sqrt((px - ax - t * dx) ^ 2 + (pz - az - t * dz) ^ 2), t
end

-- Distance to a closed polygon's outline.
local function toOutline(poly: { Point }, x: number, z: number): number
	local best = math.huge
	local j = #poly
	for i = 1, #poly do
		best = math.min(best, (toSegment(x, z, poly[j].x, poly[j].z, poly[i].x, poly[i].z)))
		j = i
	end
	return best
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local function smoothstep(t: number): number
	return smooth(math.clamp(t, 0, 1))
end

-- Squares -----------------------------------------------------------------------------------------------------------

-- What is slow to ask at every point (which outline, anchor or stretch of river is near) is asked once per CELL-stud
-- square, on its first use, of the square's middle; ROUND is as far as any point of it lies from there (and a hair
-- more, for rounding).
local CELL = 8
local ROUND = CELL * math.sqrt(0.5) + 1e-6

-- The key of (x, z)'s square and its middle.
local function cellOf(x: number, z: number): (number, number, number)
	local ix, iz = x // CELL, z // CELL
	return ix * 65536 + iz, (ix + 0.5) * CELL, (iz + 0.5) * CELL
end

-- Noise ---------------------------------------------------------------------------------------------------------

-- Integer hash of a seed and lattice cell to a value in [-1, 1].
local function lattice(ix: number, iz: number, seed: number): number
	local h = (ix * 374761393 + iz * 668265263 + seed * 1274126177) % 4294967296
	h = (bit32.bxor(h, bit32.rshift(h, 13)) * 1103515245) % 4294967296
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h / 2147483647.5 - 1
end

-- Smooth value noise in [-1, 1]; deterministic per seed.
function Heightmap.noise(x: number, z: number, seed: number): number
	local ix, iz = math.floor(x), math.floor(z)
	local fx, fz = smooth(x - ix), smooth(z - iz)
	local a = lattice(ix, iz, seed)
	local b = lattice(ix + 1, iz, seed)
	local c = lattice(ix, iz + 1, seed)
	local d = lattice(ix + 1, iz + 1, seed)
	local top = a + (b - a) * fx
	local bottom = c + (d - c) * fx
	return top + (bottom - top) * fz
end

-- Bands: each grid node takes its innermost contour's level, then a box blur eases the edges -------------------

local GRID = Heightmap.GRID
local NX = (2 * Heightmap.X_HALF) // GRID + 1
local NZ = (Heightmap.Z_MAX - Heightmap.Z_MIN) // GRID + 1

local function blurred(src: { number }, stride: number, count: number, lines: number, step: number): { number }
	local out = table.create(#src, 0)
	for line = 0, lines - 1 do
		local base = line * step
		for i = 0, count - 1 do
			local sum = 0
			for k = -BLUR, BLUR do
				sum += src[base + math.clamp(i + k, 0, count - 1) * stride + 1]
			end
			out[base + i * stride + 1] = sum / (2 * BLUR + 1)
		end
	end
	return out
end

local levels = table.create(NX * NZ, 0)
for iz = 0, NZ - 1 do
	local z = Heightmap.Z_MIN + iz * GRID
	for ix = 0, NX - 1 do
		local x = -Heightmap.X_HALF + ix * GRID
		local level = Heightmap.CONTOURS[1].level
		for _, c in Heightmap.CONTOURS do
			if inPoly(c.poly, x, z) then
				level = c.level
			end
		end
		levels[iz * NX + ix + 1] = level
	end
end
-- Rows along x (stride 1, NZ rows of NX), then columns along z (stride NX, NX columns of NZ).
local bands = blurred(blurred(levels, 1, NX, NZ, NX), NX, NZ, NX, 1)

local function band(x: number, z: number): number
	local gx = math.clamp((x + Heightmap.X_HALF) / GRID, 0, NX - 1)
	local gz = math.clamp((z - Heightmap.Z_MIN) / GRID, 0, NZ - 1)
	local ix, iz = math.min(math.floor(gx), NX - 2), math.min(math.floor(gz), NZ - 2)
	local fx, fz = gx - ix, gz - iz
	local i = iz * NX + ix + 1
	local top = bands[i] + (bands[i + 1] - bands[i]) * fx
	local bottom = bands[i + NX] + (bands[i + NX + 1] - bands[i + NX]) * fx
	return top + (bottom - top) * fz
end

-- Natural ground: bands, noise beyond the fence, the lake bed and the beach -----------------------------------

local WATER, BEACH = Heightmap.LAKE_WATER_POLY, Heightmap.LAKE_BEACH_POLY

-- Whether a square lies all inside (true) or all outside (false) the lake and the beach, nil where the outline crosses
-- it, and whether any of it is within SHORE of the beach's outline.
type Shore = { lake: boolean?, beach: boolean?, near: boolean }
local shores: { [number]: Shore } = {}
local function shoreAt(x: number, z: number): Shore
	local key, mx, mz = cellOf(x, z)
	local known = shores[key]
	if known == nil then
		local toBeach = toOutline(BEACH, mx, mz)
		known = {
			lake = if toOutline(WATER, mx, mz) > ROUND then inPoly(WATER, mx, mz) else nil,
			beach = if toBeach > ROUND then inPoly(BEACH, mx, mz) else nil,
			near = toBeach <= SHORE + ROUND,
		}
		shores[key] = known
	end
	return known
end

local function inside(known: boolean?, poly: { Point }, x: number, z: number): boolean
	return if known == nil then inPoly(poly, x, z) else known
end

local function inLake(x: number, z: number): boolean
	return inside(shoreAt(x, z).lake, WATER, x, z)
end

local function lakeBed(x: number, z: number): number
	local top = Heightmap.LAKE_WATER_Y - 0.5
	return top - (top - Heightmap.LAKE_BED_Y) * smoothstep(toOutline(WATER, x, z) / BED_RUN)
end

local function beachHeight(x: number, z: number): number
	return BEACH_Y0 + (BEACH_Y1 - BEACH_Y0) * smoothstep(toOutline(WATER, x, z) / BEACH_RUN)
end

-- 0 where the county road leaves through the mountains, 1 clear of its pass.
local function offPass(x: number, z: number): number
	return if z > PASS_Z then smoothstep((math.abs(x) - PASS_HALF) / PASS_EASE) else 1
end

-- The mountains' crest line, 0 to 1.
local function ridge(x: number, z: number, seed: number): number
	local broad = 1 - math.abs(Heightmap.noise(x / 88, z / 88, seed + 17))
	local fine = 1 - math.abs(Heightmap.noise(x / 42, z / 42, seed + 31))
	return broad * broad * 0.72 + fine * fine * 0.28
end

-- How far the peaks along the map's edge stand over the ground below them.
local function peakRise(x: number, z: number, seed: number): number
	local edge = math.min(Heightmap.X_HALF - math.abs(x), Heightmap.Z_MAX - math.abs(z))
	local share = (1 - smoothstep((edge - Heightmap.GRID / 2) / PEAK_RUN)) * offPass(x, z)
	return if share > 0 then (PEAK_LOW + PEAK_RIDGE * ridge(x, z, seed)) * share else 0
end

local function natural(x: number, z: number, seed: number): number
	local shore = shoreAt(x, z)
	if inside(shore.lake, WATER, x, z) then
		return lakeBed(x, z)
	elseif inside(shore.beach, BEACH, x, z) then
		return beachHeight(x, z)
	end
	local h = band(x, z)
	if not Boundary.inside(x, z) then
		local outDist = toOutline(Boundary.POLYGON, x, z)
		local weight = smoothstep(outDist / NOISE_RAMP)
		h += Heightmap.noise(x / NOISE_SCALE, z / NOISE_SCALE, seed) * NOISE_AMP * weight

		local foothill = smoothstep((outDist - FOOTHILL_FROM) / FOOTHILL_EASE) * offPass(x, z)
		if foothill > 0 then
			h += FOOTHILL_RISE * foothill * (0.5 + 0.5 * ridge(x, z, seed))
		end
	end
	local toBeach = if shore.near then toOutline(BEACH, x, z) else SHORE
	if toBeach < SHORE then
		local beach = beachHeight(x, z)
		h = beach + (h - beach) * smoothstep(toBeach / SHORE)
	end
	return h
end

-- Anchors: flat pads and path profiles hold the ground; between them it banks at most BANK --------------------

type Rect = { x: number, z: number, hx: number, hz: number, y: number }

local pads: { Rect } = {}
for _, site in Sites.flats() do
	local hx, hz = Sites.halves(site)
	table.insert(pads, { x = site.x, z = site.z, hx = hx, hz = hz, y = site.y })
end
-- Each walk-in's door apron: the pad's width on the door side, flat at the pad's y from the pad's edge out past the
-- door's approach point by APRON_PAST. After the pads, so a pad overlapping an apron keeps its own y.
do
	local byId: { [string]: Rect } = {}
	for i, site in Sites.flats() do
		byId[site.id] = pads[i]
	end
	for _, door in Paths.DOORS do
		local r = byId[door.id]
		local fx, fz = door.approach.x - r.x, door.approach.z - r.z
		if math.abs(fz) >= math.abs(fx) then
			local near, far = r.z + math.sign(fz) * r.hz, door.approach.z + math.sign(fz) * APRON_PAST
			table.insert(pads, { x = r.x, z = (near + far) / 2, hx = r.hx, hz = math.abs(far - near) / 2, y = r.y })
		else
			local near, far = r.x + math.sign(fx) * r.hx, door.approach.x + math.sign(fx) * APRON_PAST
			table.insert(pads, { x = (near + far) / 2, z = r.z, hx = math.abs(far - near) / 2, hz = r.hz, y = r.y })
		end
	end
end
-- The waterfall pool the creek springs from, at the top of the headwall.
local creekHead: Rect = { x = Heightmap.CREEK[1].x, z = Heightmap.CREEK[1].z, hx = 0, hz = 0, y = CREEK_HEAD_GROUND }

-- The pads that touch each square, in their order: the first that holds a point sets its height.
local padsOn: { [number]: { Rect } } = {}
local function padAt(x: number, z: number): Rect?
	local key, mx, mz = cellOf(x, z)
	local on = padsOn[key]
	if on == nil then
		on = {}
		for _, r in pads do
			if math.abs(mx - r.x) <= r.hx + ROUND and math.abs(mz - r.z) <= r.hz + ROUND then
				table.insert(on, r)
			end
		end
		padsOn[key] = on
	end
	for _, r in on do
		if math.abs(x - r.x) <= r.hx and math.abs(z - r.z) <= r.hz then
			return r
		end
	end
	return nil
end

-- The parameter interval of the segment a + t * (dx, dz) inside the closed rectangle, if any (Liang-Barsky).
local function clip(ax: number, az: number, dx: number, dz: number, r: Rect): (number?, number)
	local t0, t1 = 0, 1
	for _, pq in
		{ { -dx, ax - (r.x - r.hx) }, { dx, r.x + r.hx - ax }, { -dz, az - (r.z - r.hz) }, { dz, r.z + r.hz - az } }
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

-- A path's profile: heights at increasing parameters along it, linear between. A control point is held by a pad
-- (`fixed`) or is a free network node solved below.
type Node = {
	x: number,
	z: number,
	ground: number,
	value: number,
	links: { { node: Node?, fixed: number, run: number } },
}
type Control = { t: number, fixed: number?, node: Node? }
type Profile = {
	ax: number,
	az: number,
	dx: number,
	dz: number,
	len2: number,
	half: number, -- half the path's width
	ts: { number },
	ys: { number },
	grade: number, -- its steepest rise per run, infinite where it jumps
}

local nodes: { Node } = {}
local nodeAt: { [string]: Node } = {}

local function node(x: number, z: number): Node
	local key = string.format("%.3f,%.3f", x, z)
	local n = nodeAt[key]
	if n == nil then
		local ground = natural(x, z, Heightmap.SEED)
		n = { x = x, z = z, ground = ground, value = ground, links = {} }
		nodeAt[key] = n
		table.insert(nodes, n)
	end
	return n :: Node
end

local controls: { { Control } } = {}
local walked: { Paths.Segment } = {}
for _, s in Paths.SEGMENTS do
	if s.kind ~= "stairs" then
		local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
		local list: { Control } = {}
		for _, r in pads do
			local t0, t1 = clip(s.a.x, s.a.z, dx, dz, r)
			if t0 ~= nil then
				table.insert(list, { t = t0, fixed = r.y })
				table.insert(list, { t = t1, fixed = r.y })
			end
		end
		-- Its own ends and every other segment's end that lands on it, unless a pad holds the point.
		for _, other in Paths.SEGMENTS do
			for _, p in { other.a, other.b } do
				local d, t = toSegment(p.x, p.z, s.a.x, s.a.z, s.b.x, s.b.z)
				if d < 1e-6 and padAt(p.x, p.z) == nil then
					local n = node(p.x, p.z)
					local dup = false
					for _, c in list do
						dup = dup or c.node == n
					end
					if not dup then
						table.insert(list, { t = t, node = n })
					end
				end
			end
		end
		table.sort(list, function(a: Control, b: Control)
			return a.t < b.t
		end)
		local len = math.sqrt(dx * dx + dz * dz)
		for i = 1, #list - 1 do
			local c1, c2 = list[i], list[i + 1]
			local run = (c2.t - c1.t) * len
			if c1.node then
				table.insert(c1.node.links, { node = c2.node, fixed = c2.fixed or 0, run = run })
			end
			if c2.node then
				table.insert(c2.node.links, { node = c1.node, fixed = c1.fixed or 0, run = run })
			end
		end
		table.insert(controls, list)
		table.insert(walked, s)
	end
end

-- The height minimising the steepest grade to every neighbour (value, run): the classic weighted minimax.
local function minimax(values: { number }, runs: { number }): number
	local function worst(v: number): number
		local w = 0
		for i, y in values do
			w = math.max(w, math.abs(v - y) / runs[i])
		end
		return w
	end
	local best, bestWorst = values[1], math.huge
	for i, yi in values do
		for j = i, #values do
			local yj = values[j]
			local v = if i == j then yi else (yi * runs[j] + yj * runs[i]) / (runs[i] + runs[j])
			local w = worst(v)
			if w < bestWorst then
				best, bestWorst = v, w
			end
		end
	end
	return best
end

-- Free nodes settle between their neighbours and their own ground (Gauss-Seidel sweeps).
for _ = 1, 200 do
	for _, n in nodes do
		local values, runs = { n.ground }, { GROUND_PULL }
		for _, link in n.links do
			table.insert(values, if link.node then link.node.value else link.fixed)
			table.insert(runs, math.max(link.run, 1e-6))
		end
		n.value = minimax(values, runs)
	end
end

local function profile(s: { a: Point, b: Point, width: number }, ts: { number }, ys: { number }): Profile
	local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
	local len2 = dx * dx + dz * dz
	local grade = 0
	for k = 2, #ts do
		if ys[k] ~= ys[k - 1] then
			grade = math.max(grade, math.abs(ys[k] - ys[k - 1]) / ((ts[k] - ts[k - 1]) * math.sqrt(len2)))
		end
	end
	return { ax = s.a.x, az = s.a.z, dx = dx, dz = dz, len2 = len2, half = s.width / 2, ts = ts, ys = ys, grade = grade }
end

-- Each walkable profile becomes an anchor; a profile steeper than the walk grade (a dataset scramble that a stairs
-- flight carries) holds nothing.
local profiles: { Profile } = {}
for i, s in walked do
	local list = controls[i]
	local ts, ys = {}, {}
	for _, c in list do
		table.insert(ts, c.t)
		table.insert(ys, if c.node then c.node.value else c.fixed :: number)
	end
	local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
	local len = math.sqrt(dx * dx + dz * dz)
	local steep = false
	for k = 1, #ts - 1 do
		local run = (ts[k + 1] - ts[k]) * len
		steep = steep or (run > 1e-6 and math.abs(ys[k + 1] - ys[k]) / run > Scale.WALK_GRADE_MAX)
	end
	if not steep then
		table.insert(profiles, profile(s, ts, ys))
	end
end

local function profileAt(p: Profile, t: number): number
	local ts, ys = p.ts, p.ys
	if t <= ts[1] then
		return ys[1]
	end
	for k = 2, #ts do
		if t <= ts[k] then
			local span = ts[k] - ts[k - 1]
			return if span <= 0 then ys[k] else ys[k - 1] + (ys[k] - ys[k - 1]) * (t - ts[k - 1]) / span
		end
	end
	return ys[#ys]
end

local function padHold(r: Rect, x: number, z: number): (number, number)
	local dx = math.max(math.abs(x - r.x) - r.hx, 0)
	local dz = math.max(math.abs(z - r.z) - r.hz, 0)
	return r.y, math.sqrt(dx * dx + dz * dz)
end

-- The profile's height beside (x, z), how far (x, z) is past the path's edge, and how far from its middle: a path
-- is level from side to side and banks past its edges.
local function profileHold(p: Profile, x: number, z: number): (number, number, number)
	local t = if p.len2 == 0 then 0 else math.clamp(((x - p.ax) * p.dx + (z - p.az) * p.dz) / p.len2, 0, 1)
	local off = math.sqrt((x - p.ax - t * p.dx) ^ 2 + (z - p.az - t * p.dz) ^ 2)
	return profileAt(p, t), math.max(off - p.half, 0), off
end

-- The anchors that can set either side of the envelope somewhere in (x, z)'s square. What an anchor allows changes by
-- at most BANK a stud, plus its own grade: one that stays inside the others' all over the square is left out, unless
-- the two sides may cross there and it may be the one whose middle counts (envelope).
type Anchors = { pads: { Rect }, profiles: { Profile } }
local OVERTAKE = 1 -- an anchor short of the envelope's edge counts as this much further off for each stud
local anchors: { [number]: Anchors } = {}
local function anchorsNear(x: number, z: number): Anchors
	local key, mx, mz = cellOf(x, z)
	local known = anchors[key]
	if known then
		return known
	end
	local lo, hi = -math.huge, math.huge -- as tight as the envelope is all over the square, at least
	local loMost, hiLeast = -math.huge, math.huge -- as tight as it is anywhere in the square, at most
	local loOff, hiOff = math.huge, math.huge -- as near as a middle counts all over the square, at least
	local function tighten(grade: number, y: number, d: number, middle: number?)
		local slack = (BANK + grade) * ROUND
		local low, high, off = y - BANK * d, y + BANK * d, (middle or d) + ROUND
		lo, hi = math.max(lo, low - slack), math.min(hi, high + slack)
		loMost, hiLeast = math.max(loMost, low + slack), math.min(hiLeast, high - slack)
		loOff = math.min(loOff, off - OVERTAKE * (low - slack))
		hiOff = math.min(hiOff, off + OVERTAKE * (high + slack))
	end
	local function matters(grade: number, y: number, d: number, middle: number?): boolean
		local slack = (BANK + grade) * ROUND
		local low, high, off = y - BANK * d + slack, y + BANK * d - slack, (middle or d) - ROUND
		return low >= lo
			or high <= hi
			or loMost > hiLeast and (off - OVERTAKE * low <= loOff or off + OVERTAKE * high <= hiOff)
	end
	tighten(0, padHold(creekHead, mx, mz)) -- held everywhere
	for _, r in pads do
		tighten(0, padHold(r, mx, mz))
	end
	for _, p in profiles do
		tighten(p.grade, profileHold(p, mx, mz))
	end
	local near: Anchors = { pads = {}, profiles = {} }
	for _, r in pads do
		if matters(0, padHold(r, mx, mz)) then
			table.insert(near.pads, r)
		end
	end
	for _, p in profiles do
		if matters(p.grade, profileHold(p, mx, mz)) then
			table.insert(near.profiles, p)
		end
	end
	anchors[key] = near
	return near
end

-- The band every anchor allows at (x, z): no lower than any anchor minus BANK * distance, no higher than plus. Where two
-- ask for more than there is room for (paths at different heights side by side), the nearer one's middle counts more,
-- so each keeps its own height along its middle. An anchor that falls short of the band's edge counts as that much
-- further off, so the ground has no step where one takes over from another. (A pad is exact, so beside a path at
-- another height its edge can still be one.)
local function envelope(x: number, z: number): (number, number)
	local near = anchorsNear(x, z)
	local lo, hi = -math.huge, math.huge
	local loOff, hiOff = math.huge, math.huge
	local function hold(y: number, d: number, middle: number?)
		local off = middle or d
		local low, high = y - BANK * d, y + BANK * d
		lo, hi = math.max(lo, low), math.min(hi, high)
		loOff, hiOff = math.min(loOff, off - OVERTAKE * low), math.min(hiOff, off + OVERTAKE * high)
	end
	for _, r in near.pads do
		hold(padHold(r, x, z))
	end
	hold(padHold(creekHead, x, z))
	for _, p in near.profiles do
		hold(profileHold(p, x, z))
	end
	if lo > hi then
		local a, b = loOff + OVERTAKE * lo, hiOff - OVERTAKE * hi
		local y = if a + b > 0 then (lo * b + hi * a) / (a + b) else (lo + hi) / 2
		return y, y
	end
	return lo, hi
end

-- math.clamp with both corners eased over k, so banks meet the ground beside them without a crease.
local CREASE = 3.5
local function softClamp(v: number, lo: number, hi: number, k: number): number
	local span = hi - lo
	local kk = math.min(k, span * 0.45)
	if kk <= 1e-4 then
		return math.clamp(v, lo, hi)
	end
	if v < lo + kk then
		local t = math.clamp((v - (lo - kk)) / (2 * kk), 0, 1)
		return lo + (t * t) * kk
	elseif v > hi - kk then
		local t = math.clamp(((hi + kk) - v) / (2 * kk), 0, 1)
		return hi - (t * t) * kk
	end
	return v
end

-- The ground before the creek cuts it: natural ground held by the anchors, the lake bed below the water.
local function shaped(x: number, z: number, seed: number): number
	local n = natural(x, z, seed)
	local lo, hi = envelope(x, z)
	local h = softClamp(n, lo, hi, CREASE)
	if inLake(x, z) then
		return math.min(h, lakeBed(x, z))
	end
	-- After the anchors: nothing is built among the peaks, and a pad's banks would hold them down.
	return h + peakRise(x, z, seed)
end

-- Door stubs hold the ground like the paths: flat across the apron, then straight to the network's height where
-- they join it. Every end height is read before any stub is added, so the stubs do not shape each other.
do
	local stubs: { Profile } = {}
	for _, door in Paths.DOORS do
		for _, l in door.segments do
			local dx, dz = l.b.x - l.a.x, l.b.z - l.a.z
			local list: { { number } } = {}
			for _, r in pads do
				local t0, t1 = clip(l.a.x, l.a.z, dx, dz, r)
				if t0 ~= nil then
					table.insert(list, { t0, r.y })
					table.insert(list, { t1, r.y })
				end
			end
			for t = 0, 1 do
				local x, z = l.a.x + dx * t, l.a.z + dz * t
				if padAt(x, z) == nil then
					table.insert(list, { t, shaped(x, z, Heightmap.SEED) })
				end
			end
			table.sort(list, function(a: { number }, b: { number })
				return a[1] < b[1]
			end)
			local ts, ys = {}, {}
			for _, c in list do
				table.insert(ts, c[1])
				table.insert(ys, c[2])
			end
			table.insert(stubs, profile(l, ts, ys))
		end
	end
	for _, p in stubs do
		table.insert(profiles, p)
	end
	table.clear(anchors) -- worked out without the stubs
end

-- The creek: surface heights sampled downstream, never rising ------------------------------------------------

local CREEK = Heightmap.CREEK
local creekStart: { number } = {} -- distance along the creek at each point
do
	local s = 0
	for i, p in CREEK do
		creekStart[i] = s
		if i < #CREEK then
			s += math.sqrt((CREEK[i + 1].x - p.x) ^ 2 + (CREEK[i + 1].z - p.z) ^ 2)
		end
	end
end
local creekLength = creekStart[#CREEK]

local function creekPoint(s: number): (number, number)
	for i = 1, #CREEK - 1 do
		local s0, s1 = creekStart[i], creekStart[i + 1]
		if s <= s1 or i == #CREEK - 1 then
			local t = if s1 > s0 then math.clamp((s - s0) / (s1 - s0), 0, 1) else 0
			return CREEK[i].x + (CREEK[i + 1].x - CREEK[i].x) * t, CREEK[i].z + (CREEK[i + 1].z - CREEK[i].z) * t
		end
	end
	return CREEK[#CREEK].x, CREEK[#CREEK].z
end

local surfaces: { number } = {}
do
	local count = math.ceil(creekLength / CREEK_STEP)
	local ground, wet = {}, {}
	local first, last = math.huge, -math.huge
	for k = 0, count do
		local x, z = creekPoint(math.min(k * CREEK_STEP, creekLength))
		ground[k] = shaped(x, z, Heightmap.SEED) - CREEK_DEPTH
		wet[k] = inPoly(WATER, x, z)
		if wet[k] then
			first, last = math.min(first, k), math.max(last, k)
		end
	end
	local run = math.huge
	for k = 0, count do
		if k >= first and k <= last then
			surfaces[k + 1] = Heightmap.LAKE_WATER_Y
			run = Heightmap.LAKE_WATER_Y
		else
			run = math.min(run, ground[k])
			surfaces[k + 1] = if k < first
				then math.max(Heightmap.LAKE_WATER_Y, run)
				else math.max(CREEK_MOUTH_MIN, math.min(Heightmap.LAKE_WATER_Y, run))
		end
	end
end

-- Distance along the creek where the river joins the lake's north cove.
local inflowLength = creekStart[4]

-- The reach a distance along the creek belongs to, or nil from the lake's level on.
local function reachAt(along: number): number?
	for i, r in REACHES do
		if along < r.till then
			return i
		end
	end
	return nil
end

local function surfaceAt(s: number): number
	local reach = reachAt(s)
	if reach then
		return REACHES[reach].y
	elseif s < inflowLength then
		return Heightmap.LAKE_WATER_Y
	end
	local f = math.clamp(s / CREEK_STEP, 0, #surfaces - 1)
	local i = math.min(math.floor(f), #surfaces - 2)
	return surfaces[i + 1] + (surfaces[i + 2] - surfaces[i + 1]) * (f - i)
end

-- The creek's line carried on up the headwall to the spring.
local headLength = math.sqrt((CREEK[1].x - HEAD_X) ^ 2 + (CREEK[1].z - HEAD_Z) ^ 2)
local function riverPoint(s: number): (number, number)
	if s >= 0 then
		return creekPoint(s)
	end
	local t = math.min(-s / headLength, 1)
	return CREEK[1].x + (HEAD_X - CREEK[1].x) * t, CREEK[1].z + (HEAD_Z - CREEK[1].z) * t
end

-- Distance to the creek's centreline and the distance downstream of the nearest point.
local function nearestCreek(x: number, z: number): (number, number)
	local best, t0 = toSegment(x, z, HEAD_X, HEAD_Z, CREEK[1].x, CREEK[1].z)
	local along = (t0 - 1) * headLength
	for i = 1, #CREEK - 1 do
		local a, b = CREEK[i], CREEK[i + 1]
		local d, t = toSegment(x, z, a.x, a.z, b.x, b.z)
		if d < best then
			best, along = d, creekStart[i] + t * (creekStart[i + 1] - creekStart[i])
		end
	end
	return best, along
end

-- Half-width, depth and bank width at distance `along` downstream: the river's reaches, easing into the narrow
-- outlet creek under the lake.
local function creekShape(along: number): (number, number, number)
	local reach = reachAt(along)
	if reach then
		local r = REACHES[reach]
		local round = PLUNGE_RADIUS ^ 2 - (along - PLUNGE_AT) ^ 2
		local half = if r.name == "Plunge" and round > 0 then math.max(r.half, math.sqrt(round)) else r.half
		return half, r.depth, INFLOW_BANK
	end
	local t = smoothstep((along - inflowLength) / OUTLET_EASE)
	return INFLOW_HALF + (CREEK_HALF - INFLOW_HALF) * t,
		INFLOW_DEPTH + (CREEK_DEPTH - INFLOW_DEPTH) * t,
		INFLOW_BANK + (CREEK_BANK - INFLOW_BANK) * t
end

-- Each reach's own stretch of the line, for the banks that hold it in.
type Stretch = { y: number, reach: number, line: { Point } }
local stretches: { Stretch } = {}
do
	local from = -headLength
	for _, r in REACHES do
		local plunge = r.name == "Plunge"
		local s0, s1 = if plunge then PLUNGE_AT else from, if plunge then PLUNGE_AT else r.till
		local line = {}
		local function add(s: number)
			local x, z = riverPoint(s)
			table.insert(line, { x = x, z = z })
		end
		add(s0)
		for _, s in creekStart do
			if s > s0 and s < s1 then
				add(s)
			end
		end
		add(s1)
		table.insert(stretches, {
			y = r.y + FREEBOARD,
			reach = (if plunge then PLUNGE_RADIUS else r.half) + INFLOW_BANK + RIM_WIDE,
			line = line,
		})
		from = r.till
	end
end

-- The lowest the ground may stand at (x, z) for every reach nearby to be held in.
local function rimAt(x: number, z: number): number
	local rim = -math.huge
	for _, r in stretches do
		local best = math.huge
		for i = 1, #r.line - 1 do
			local a, b = r.line[i], r.line[i + 1]
			best = math.min(best, (toSegment(x, z, a.x, a.z, b.x, b.z)))
		end
		rim = math.max(rim, r.y - RIM_SLOPE * math.max(best - r.reach, 0))
	end
	return rim
end

-- Whether any of a square is within reach of the river, its banks and the outlet creek, whether all of it is clear of
-- those and of the lake, and the highest rimAt asks for anywhere in it.
type River = { near: boolean, dry: boolean, rim: number }
local rivers: { [number]: River } = {}
local function riverAt(x: number, z: number): River
	local key, mx, mz = cellOf(x, z)
	local known = rivers[key]
	if known == nil then
		local near = nearestCreek(mx, mz) <= RIVER_REACH + ROUND
		known = {
			near = near,
			dry = not near and shoreAt(mx, mz).lake == false,
			rim = rimAt(mx, mz) + RIM_SLOPE * ROUND,
		}
		rivers[key] = known
	end
	return known
end

do
	local x, z = riverPoint(PLUNGE_AT)
	local plunge = REACHES[2]
	Heightmap.PLUNGE_POOL =
		table.freeze({ x = x, z = z, radius = PLUNGE_RADIUS, waterY = plunge.y, bedY = plunge.y - plunge.depth })
	local falls: { Fall } = {}
	for i, r in REACHES do
		local below = REACHES[i + 1]
		local footY = if below then below.y else Heightmap.LAKE_WATER_Y
		local tx, tz = riverPoint(r.till - FALL_RUN)
		local fx, fz = riverPoint(r.till + FALL_RUN)
		table.insert(falls, {
			name = r.name,
			top = table.freeze({ x = tx, y = r.y, z = tz }),
			foot = table.freeze({ x = fx, y = footY, z = fz }),
			curve0 = 2 * FALL_RUN,
			curve1 = (r.y - footY) * 0.75,
			width = 2 * (r.half + FALL_PAST_BED),
		})
	end
	Heightmap.FALLS = table.freeze(falls) :: { Fall }
end

-- The point a share `t` of the way down a waterfall's curtain (a Beam's cubic curve).
function Heightmap.fallPoint(f: Fall, t: number): (number, number, number)
	local dx, dz = f.foot.x - f.top.x, f.foot.z - f.top.z
	local run = math.sqrt(dx * dx + dz * dz)
	local u = 1 - t
	local out = 3 * u * u * t * f.curve0 / run + 3 * u * t * t + t ^ 3
	local down = 3 * u * t * t * (f.foot.y + f.curve1) + t ^ 3 * f.foot.y
	return f.top.x + dx * out, (u ^ 3 + 3 * u * u * t) * f.top.y + down, f.top.z + dz * out
end

-- Points along the river from the creek's first point to the lake, `step` studs apart.
export type InflowSample = { x: number, z: number, waterY: number, bedY: number, half: number }
function Heightmap.inflowSamples(step: number?): { InflowSample }
	local stride = step or 8
	local out: { InflowSample } = {}
	local s = 0
	while s < inflowLength do
		local x, z = creekPoint(s)
		local half, depth = creekShape(s)
		local waterY = surfaceAt(s)
		table.insert(out, { x = x, z = z, waterY = waterY, bedY = waterY - depth, half = half })
		s += stride
	end
	local ex, ez = creekPoint(inflowLength)
	table.insert(out, {
		x = ex,
		z = ez,
		waterY = Heightmap.LAKE_WATER_Y,
		bedY = Heightmap.LAKE_WATER_Y - CREEK_DEPTH,
		half = INFLOW_HALF,
	})
	return out
end

-- The river bed's or bank's material at (x, z), or nil off the river.
function Heightmap.inflowBank(x: number, z: number): string?
	local d, along = nearestCreek(x, z)
	if along <= inflowLength + 4 then
		local half = creekShape(along)
		if d <= half + 1 then
			return "Rock"
		elseif d <= half + INFLOW_BANK + 1 then
			return "Slate"
		elseif rimAt(x, z) > shaped(x, z, Heightmap.SEED) + RAISED_ROCK then
			return "Rock"
		end
	end
	return nil
end

-- Public -----------------------------------------------------------------------------------------------------

function Heightmap.height(x: number, z: number, seed: number?): number
	local pad = padAt(x, z)
	if pad then
		return pad.y
	end
	local h = shaped(x, z, seed or Heightmap.SEED)
	if not inLake(x, z) then
		local river = riverAt(x, z)
		if h < river.rim then
			h = math.max(h, rimAt(x, z))
		end
		if not river.near then
			return h
		end
		local d, along = nearestCreek(x, z)
		local half, depth, bank = creekShape(along)
		if d < half + bank then
			local bed = surfaceAt(along) - depth
			h = math.min(h, bed + (h - bed) * smoothstep((d - half) / bank))
			-- Beside a waterfall's lip the bank stands up to the pool above, or that pool would show its side there.
			local above = REACHES[(reachAt(along) or #REACHES + 1) - 1]
			if above and along - above.till < LIP_SHOULDER and d >= half and d < above.half + bank then
				h = math.max(h, above.y + FREEBOARD)
			end
		end
	end
	return h
end

-- The water surface y over a column, or nil when it is dry. The river fills its banks out to where they meet its
-- surface; the outlet keeps to its bed.
function Heightmap.water(x: number, z: number): number?
	if riverAt(x, z).dry then
		return nil
	elseif inLake(x, z) then
		return Heightmap.LAKE_WATER_Y
	end
	local d, along = nearestCreek(x, z)
	local half, _, bank = creekShape(along)
	if d < (if along < inflowLength + OUTLET_EASE then half + bank else half) then
		local surface = surfaceAt(along)
		if Heightmap.height(x, z) < surface then
			return surface
		end
	end
	return nil
end

-- One terrain column as TerrainBuilder writes it: its ground, its water surface or nil, and the river bed's or
-- bank's material or nil. The builder and the spec both read this, so nothing the builder leaves out goes unseen.
export type Column = { ground: number, water: number?, bank: string? }
function Heightmap.column(x: number, z: number): Column
	return { ground = Heightmap.height(x, z), water = Heightmap.water(x, z), bank = Heightmap.inflowBank(x, z) }
end

-- The ground as the engine draws it at (x, z): straight between the middles of the terrain's columns, so up to a few
-- studs off `height` where the slope bends within one.
local columnHeights: { [number]: number } = {} -- kept: a boulder's circle reads the same few columns over and over
function Heightmap.drawn(x: number, z: number): number
	local u, v = (x - Heightmap.GRID / 2) / Heightmap.GRID, (z - Heightmap.GRID / 2) / Heightmap.GRID
	local i, k = math.floor(u), math.floor(v)
	local fx, fz = u - i, v - k
	local function at(di: number, dk: number): number
		local key = (i + di) * 65536 + k + dk
		local known = columnHeights[key]
		if known == nil then
			known = Heightmap.height((i + di + 0.5) * Heightmap.GRID, (k + dk + 0.5) * Heightmap.GRID)
			columnHeights[key] = known
		end
		return known
	end
	return (1 - fx) * ((1 - fz) * at(0, 0) + fz * at(0, 1)) + fx * ((1 - fz) * at(1, 0) + fz * at(1, 1))
end

local SNOW_LINE = 135

-- Enum.Material name for the ground at a given height.
function Heightmap.material(height: number): string
	if height > SNOW_LINE then
		return "Snow"
	elseif height > 85 then
		return "Rock"
	elseif height > 45 then
		return "LeafyGrass"
	elseif height < 17 then
		return "Sand"
	end
	return "Grass"
end

-- Terrain colours (R, G, B) of every material the valley is painted with. Ground is packed dirt, light enough to
-- tell a footpath from the grass beside it.
Heightmap.PALETTE = table.freeze({
	Grass = { 92, 148, 66 },
	LeafyGrass = { 68, 114, 52 },
	Ground = { 196, 160, 110 },
	Sand = { 216, 194, 150 },
	Rock = { 118, 116, 112 },
	Slate = { 88, 92, 98 },
	Cobblestone = { 138, 130, 116 },
	Asphalt = { 68, 72, 78 },
	Snow = { 234, 240, 248 },
}) :: { [string]: { number } }

local CLIFF = 0.72 -- ground steeper than this (rise per run) is bare rock
local SLATE_LINE = 80 -- and slate above this

-- Every column of the terrain, [i][k] west to east and north to south: its ground, its water surface or false, and
-- the Enum.Material name of its topsoil.
export type Columns = { heights: { { number } }, waters: { { number | false } }, topsoils: { { string } } }
function Heightmap.columns(): Columns
	local columnsX, columnsZ = NX - 1, NZ - 1
	local painted =
		Paths.raster({ size = GRID, xHalf = Heightmap.X_HALF, zMin = Heightmap.Z_MIN, zMax = Heightmap.Z_MAX })
	local heights: { { number } } = table.create(columnsX)
	local waters: { { number | false } } = table.create(columnsX)
	local topsoils: { { string } } = table.create(columnsX)
	local kept: { { boolean } } = table.create(columnsX) -- columns that stay as painted however steep
	for i = 1, columnsX do
		local x = -Heightmap.X_HALF + (i - 0.5) * GRID
		local heightRow, waterRow, topsoilRow = table.create(columnsZ), table.create(columnsZ), table.create(columnsZ)
		local keptRow = table.create(columnsZ)
		for k = 1, columnsZ do
			local z = Heightmap.Z_MIN + (k - 0.5) * GRID
			local column = Heightmap.column(x, z)
			local kind = if column.water then nil else painted[Paths.columnKey(i, k)]
			heightRow[k] = column.ground
			waterRow[k] = column.water or false
			topsoilRow[k] = if kind then Paths.MATERIAL[kind] else column.bank or Heightmap.material(column.ground)
			local toCreek, along = nearestCreek(x, z)
			local half, _, bank = creekShape(along)
			keptRow[k] = kind ~= nil
				or column.water ~= nil
				or column.bank ~= nil
				or toCreek < half + bank
				or padAt(x, z) ~= nil
		end
		heights[i], waters[i], topsoils[i], kept[i] = heightRow, waterRow, topsoilRow, keptRow
	end
	for i = 2, columnsX - 1 do
		for k = 2, columnsZ - 1 do
			if not kept[i][k] and heights[i][k] <= SNOW_LINE then
				local rise = math.max(
					math.abs(heights[i + 1][k] - heights[i - 1][k]),
					math.abs(heights[i][k + 1] - heights[i][k - 1])
				)
				if rise / (2 * GRID) > CLIFF then
					topsoils[i][k] = if heights[i][k] > SLATE_LINE then "Slate" else "Rock"
				end
			end
		end
	end
	return { heights = heights, waters = waters, topsoils = topsoils }
end

-- The walls that keep players on the map: four boxes (centre and size) just inside the terrain's edge.
export type Wall = { x: number, y: number, z: number, sx: number, sy: number, sz: number }
function Heightmap.edgeWalls(): { Wall }
	local y, sy = (EDGE_FLOOR + EDGE_TOP) / 2, EDGE_TOP - EDGE_FLOOR
	local midZ, sz = (Heightmap.Z_MIN + Heightmap.Z_MAX) / 2, Heightmap.Z_MAX - Heightmap.Z_MIN
	local half = EDGE_THICK / 2
	return {
		{ x = half - Heightmap.X_HALF, y = y, z = midZ, sx = EDGE_THICK, sy = sy, sz = sz },
		{ x = Heightmap.X_HALF - half, y = y, z = midZ, sx = EDGE_THICK, sy = sy, sz = sz },
		{ x = 0, y = y, z = Heightmap.Z_MIN + half, sx = 2 * Heightmap.X_HALF, sy = sy, sz = EDGE_THICK },
		{ x = 0, y = y, z = Heightmap.Z_MAX - half, sx = 2 * Heightmap.X_HALF, sy = sy, sz = EDGE_THICK },
	}
end

return table.freeze(Heightmap)
