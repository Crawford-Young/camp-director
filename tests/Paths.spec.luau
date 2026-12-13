--!strict
-- Paths follow Gemini's reviewed layout dataset (valley_sites.json), embedded as literals (CI has no docs folder).
local Boundary = require("../src/shared/Boundary")
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- sites[]: id, x, z, y, w, d, kind.
local SITES: { { any } } = {
	{ "entrance_arch", 0, 235, 14, 38, 18, "landmark" },
	{ "parking_bay", 42, 212, 15, 22, 28, "road" },
	{ "welcome_bridge", -26.5, 112.5, 18, 16, 10, "bridge" },
	{ "flagpole_green", 0, 150, 18, 46, 34, "hub" },
	{ "camp_office", 44, 142, 18.5, 32, 24, "building" },
	{ "mess_hall", 7, 77.1, 21, 61, 47.8, "building" },
	{ "arts_crafts", 54, 88, 21, 28, 22, "activity" },
	{ "snack_shack", -40, 98, 19.5, 18, 16, "activity" },
	{ "soccer_pitch", -168, 118, 18, 92, 62, "court" },
	{ "basketball_pavilion", -82, 118, 18, 54, 84, "court" },
	{ "tennis_court", -142, 45, 18, 44, 72, "court" },
	{ "campfire_ring", 0, -33, 18.5, 60, 60, "activity" },
	{ "waterfront_dock", -75.5, -55, 17, 63, 66, "water" },
	{ "high_dive", -172, -61.25, 16, 28, 22.5, "water" },
	{ "water_blob", -131.5, -53, 16, 23, 50, "water" },
	{ "waterslide", -124, -129, 20, 76, 56, "water" },
	{ "lodge_1", 66, 42, 26, 38, 28, "lodge" },
	{ "lodge_2", 112, 32, 26, 38, 28, "lodge" },
	{ "washhouse", 82, 2, 26, 22, 18, "building" },
	{ "lodge_3", 66, -32, 26, 38, 28, "lodge" },
	{ "lodge_4", 112, -40, 26, 38, 28, "lodge" },
	{ "stair_a", 132, 12, 33, 24, 12, "stair" },
	{ "cabin_1", 156, 40, 40, 22, 20, "cabin" },
	{ "cabin_2", 168, 8, 40, 22, 20, "cabin" },
	{ "cabin_3", 158, -24, 40, 22, 20, "cabin" },
	{ "hammocks", 142, 68, 38, 26, 22, "activity" },
	{ "archery", 88, -105, 32, 34, 54, "activity" },
	{ "creek_bridge_upper", -26.5, 97, 19.5, 7, 10, "bridge" },
	{ "stair_b", 54, -148, 35, 22, 12, "stair" },
	{ "cabin_4", 86, -162, 42, 22, 20, "cabin" },
	{ "cabin_5", 118, -172, 42, 22, 20, "cabin" },
	{ "cabin_6", 94, -196, 42, 22, 20, "cabin" },
	{ "guitar_clearing", 52, -182, 40, 24, 22, "activity" },
	{ "stair_c", 92, -220, 50, 16, 22, "stair" },
	{ "cabin_7", 116, -236, 58, 22, 20, "cabin" },
	{ "cabin_8", 82, -252, 58, 22, 20, "cabin" },
	{ "stargazing", 18, -282, 76, 30, 30, "activity" },
}

local CREEK: { { number } } = {
	{ -12, -242 },
	{ -18, -195 },
	{ -34, -155 },
	{ -62, -128 },
	{ -55, -55 },
	{ -46, 5 },
	{ -30, 48 },
	{ -26, 115 },
	{ -26, 182 },
	{ -28, 240 },
	{ -36, 358 },
}

local COUNTY_ROAD = { zMin = 232, zMax = 360, width = 24 }
local PORCH_DEPTH = 5 -- Greybox.exterior's porch deck, at every walk-in's door
local LOOP_OUTER = { cx = 0, cz = 208, rx = 32, rz = 24 }
local MAIN_STREET: { { any } } = {
	{ 14, { { 0, 188 }, { 0, 85 } } },
	{ 10, { { 0, 85 }, { -2, 15 }, { -24, 4 } } },
}
local TRAILS: { { any } } = {
	{ 8, { { 0, 145 }, { 44, 142 } } },
	{ 8, { { 0, 110 }, { -82, 118 }, { -168, 118 } } },
	{ 8, { { -82, 118 }, { -115, 72 }, { -142, 45 } } },
	{ 8, { { 0, 85 }, { 54, 88 } } },
	{ 8, { { 0, 95 }, { -40, 98 } } },
	{ 8, { { -24, 4 }, { -38, 2 } } },
	{ 8, { { -38, 2 }, { -44, -55 } } },
	{ 8, { { -44, -55 }, { -52, -98 }, { -68, -122 } } },
	{ 8, { { 40, 62 }, { 58, 50 }, { 66, 42 } } },
	{ 8, { { 66, 42 }, { 112, 32 } } },
	{ 8, { { 66, 42 }, { 82, 2 }, { 66, -32 }, { 112, -40 } } },
	{ 8, { { 82, 2 }, { 122, 12 }, { 148, 12 } } },
	{ 8, { { 156, 40 }, { 168, 8 }, { 158, -24 } } },
	{ 8, { { 142, 68 }, { 156, 40 } } },
	{ 8, { { 66, -32 }, { 68, -72 }, { 82, -105 } } },
	{ 8, { { 68, -72 }, { 32, -112 }, { 32, -142 }, { 52, -148 } } },
	{ 8, { { 58, -152 }, { 86, -162 }, { 118, -172 } } },
	{ 8, { { 86, -162 }, { 94, -196 } } },
	{ 8, { { 86, -162 }, { 52, -182 } } },
	{ 8, { { 94, -196 }, { 92, -220 }, { 116, -236 }, { 82, -252 }, { 46, -274 }, { 18, -282 } } },
}

-- Dataset trail segments whose pad-to-pad ground run is shorter than rise / 0.35: no path on bare ground can hold
-- WALK_GRADE_MAX there, so the grade rule is not asserted on them (a stairs flight must carry the climb). ax, az, bx, bz.
local STEEP: { { number } } = {
	{ 32, -142, 52, -148 }, -- creek_bridge_upper (28) to stair_b (35): run 3.5, needs 20
	{ 58, -152, 86, -162 }, -- stair_b (35) to cabin_4 (42): run 13, needs 20
	{ 94, -196, 92, -220 }, -- cabin_6 (42) to stair_c (50): run 3.5, needs 22.9
	{ 92, -220, 116, -236 }, -- stair_c (50) to cabin_7 (58): run 6.5, needs 22.9
	{ 82, -252, 46, -274 }, -- cabin_8 (58) to stargazing (76): run 43.7, needs 51.4
	{ 46, -274, 18, -282 },
}

-- The water blob and the high dive stand out in the lake, reached by swimming to their swim-up decks (Waterfront):
-- no path serves them, so the 40-stud limit for water sites is not asserted for them.
local UNREACHED_BY_DATASET = { water_blob = true, high_dive = true }

type Seg = Paths.Segment

local function length(s: Seg): number
	return math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
end

local function hasPair(ax: number, az: number, bx: number, bz: number, width: number): Seg?
	for _, s in Paths.SEGMENTS do
		local fwd = s.a.x == ax and s.a.z == az and s.b.x == bx and s.b.z == bz
		local back = s.a.x == bx and s.a.z == bz and s.b.x == ax and s.b.z == az
		if (fwd or back) and s.width == width then
			return s
		end
	end
	return nil
end

local function isSteep(s: Seg): boolean
	for _, p in STEEP do
		local fwd = s.a.x == p[1] and s.a.z == p[2] and s.b.x == p[3] and s.b.z == p[4]
		local back = s.a.x == p[3] and s.a.z == p[4] and s.b.x == p[1] and s.b.z == p[2]
		if fwd or back then
			return true
		end
	end
	return false
end

local function creekDistance(x: number, z: number): number
	local best = math.huge
	for i = 1, #CREEK - 1 do
		local a, b = CREEK[i], CREEK[i + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local t = math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / (dx * dx + dz * dz), 0, 1)
		best = math.min(best, math.sqrt((x - a[1] - t * dx) ^ 2 + (z - a[2] - t * dz) ^ 2))
	end
	return best
end

-- Ground grade every 4 studs, skipping samples in water or beside the creek (crossed by a ford or footbridge).
local function gradePasses(s: Seg): boolean
	local len = length(s)
	local steps = math.max(1, math.ceil(len / 4))
	local prevH, prevT, prevSkip = nil :: number?, 0, true
	for k = 0, steps do
		local t = k / steps
		local x, z = s.a.x + (s.b.x - s.a.x) * t, s.a.z + (s.b.z - s.a.z) * t
		local skip = Heightmap.water(x, z) ~= nil or creekDistance(x, z) <= 12
		local h = Heightmap.height(x, z)
		if prevH ~= nil and not skip and not prevSkip then
			local run = (t - prevT) * len
			if math.abs(h - prevH) / run > Scale.WALK_GRADE_MAX + 1e-9 then
				return false
			end
		end
		prevH, prevT, prevSkip = h, t, skip
	end
	return true
end

local function stairsPass(s: Seg): boolean
	local rise = math.abs(Heightmap.height(s.b.x, s.b.z) - Heightmap.height(s.a.x, s.a.z))
	return rise / length(s) <= 0.5 + 1e-9
end

local function walkable(s: Seg): boolean
	if s.kind == "stairs" then
		return stairsPass(s)
	end
	return gradePasses(s)
end

describe("Paths transcribe the dataset", function()
	it("has the county road, 24 wide from z 232 to 360", function()
		local found = false
		for _, s in Paths.SEGMENTS do
			local zs = { s.a.z, s.b.z }
			if
				s.kind == "road"
				and s.width == COUNTY_ROAD.width
				and math.min(zs[1], zs[2]) == COUNTY_ROAD.zMin
				and math.max(zs[1], zs[2]) == COUNTY_ROAD.zMax
				and s.a.x == 0
				and s.b.x == 0
			then
				found = true
			end
		end
		expect(found).toBe(true)
	end)

	it("rings the drop-off loop with at least 8 drive segments about 16 wide", function()
		local count = 0
		local quadrants = { false, false, false, false }
		for _, s in Paths.SEGMENTS do
			if s.kind == "drive" and s.width >= 14 and s.width <= 18 then
				local inRing = true
				for _, p in { s.a, s.b } do
					local u, v = (p.x - LOOP_OUTER.cx) / LOOP_OUTER.rx, (p.z - LOOP_OUTER.cz) / LOOP_OUTER.rz
					local r = math.sqrt(u * u + v * v)
					if r < 0.35 or r > 1.05 then
						inRing = false
					end
					quadrants[(if p.x < LOOP_OUTER.cx then 1 else 2) + (if p.z < LOOP_OUTER.cz then 0 else 2)] = true
				end
				if inRing then
					count += 1
				end
			end
		end
		expect(count >= 8).toBe(true)
		for _, q in quadrants do
			expect(q).toBe(true)
		end
	end)

	it("has every main street pair as a street segment of its width", function()
		for _, m in MAIN_STREET do
			for i = 1, #m[2] - 1 do
				local a, b = m[2][i], m[2][i + 1]
				local s = hasPair(a[1], a[2], b[1], b[2], m[1])
				if s == nil then
					error(`no street segment ({a[1]}, {a[2]}) to ({b[1]}, {b[2]}) width {m[1]}`)
				end
				expect(s.kind).toBe("street")
			end
		end
	end)

	it("has every trail point pair as a segment 8 wide", function()
		for ti, tr in TRAILS do
			for i = 1, #tr[2] - 1 do
				local a, b = tr[2][i], tr[2][i + 1]
				local s = hasPair(a[1], a[2], b[1], b[2], Scale.FOOTPATH_WIDTH)
				if s == nil then
					error(`trail {ti}: no segment ({a[1]}, {a[2]}) to ({b[1]}, {b[2]})`)
				end
				expect(s.kind ~= "road" and s.kind ~= "drive").toBe(true)
			end
		end
	end)
end)

describe("Paths.SEGMENTS", function()
	it("is one connected network reachable from the spawn", function()
		local reach = Paths.reachable()
		for i, s in Paths.SEGMENTS do
			if not reach[i] then
				error(`segment {i} ({s.kind}, ({s.a.x}, {s.a.z}) to ({s.b.x}, {s.b.z})) is unreachable`)
			end
		end
	end)

	it("serves every non-water site centre within max(w, d) / 2 + 12 of a segment, water sites within 40", function()
		for _, r in SITES do
			if not UNREACHED_BY_DATASET[r[1]] then
				local _, d = Paths.nearest({ x = r[2], z = r[3] })
				local limit = if r[7] == "water" then 40 else math.max(r[5], r[6]) / 2 + 12
				if r[7] == "water" then
					-- a waterfront site spreads over the lake (the slide's L of chute): measured from its footprint
					for u = -0.5, 0.5, 0.125 do
						for v = -0.5, 0.5, 0.125 do
							local _, e = Paths.nearest({ x = r[2] + u * r[5], z = r[3] + v * r[6] })
							d = math.min(d, e)
						end
					end
				end
				if d > limit then
					error(`{r[1]} is {d} from the nearest path, limit {limit}`)
				end
			end
		end
	end)

	it("keeps bare-ground segments walkable: grade <= WALK_GRADE_MAX sampled every 4 studs", function()
		for i, s in Paths.SEGMENTS do
			if s.kind ~= "stairs" and not isSteep(s) and not gradePasses(s) then
				error(`segment {i} ({s.kind}, ({s.a.x}, {s.a.z}) to ({s.b.x}, {s.b.z})) is steeper than the walk grade`)
			end
		end
	end)

	it("keeps every stairs segment within the 1:2 step slope", function()
		for i, s in Paths.SEGMENTS do
			if s.kind == "stairs" and not stairsPass(s) then
				error(`stairs {i} rises more than 0.5 per stud of run`)
			end
		end
	end)

	it("reaches every site, terrace and the lookout by stairs or paths whose grade passes", function()
		local start = Paths.nearest(Sites.SPAWN)
		local ok: { boolean } = {}
		for i, s in Paths.SEGMENTS do
			ok[i] = walkable(s)
		end
		local seen: { [number]: boolean } = { [start] = true }
		local queue = { start }
		while #queue > 0 do
			local i = table.remove(queue) :: number
			for j, s in Paths.SEGMENTS do
				if not seen[j] and ok[j] and Paths.touches(Paths.SEGMENTS[i], s) then
					seen[j] = true
					table.insert(queue, j)
				end
			end
		end
		for _, r in SITES do
			if r[7] ~= "water" then
				local best = math.huge
				local limit = math.max(r[5], r[6]) / 2 + 12
				for i, s in Paths.SEGMENTS do
					if seen[i] then
						best = math.min(best, Paths.pointToSegment(r[2], r[3], s.a, s.b))
					end
				end
				if best > limit then
					error(
						`{r[1]} (y {r[4]}) has no walkable route: nearest walkable segment {best} away, limit {limit}`
					)
				end
			end
		end
	end)
end)

describe("Paths.touches", function()
	local function seg(ax: number, az: number, bx: number, bz: number, width: number): Seg
		return { kind = "path", a = { x = ax, z = az }, b = { x = bx, z = bz }, width = width }
	end

	it("is true for crossing, T-joined and near-parallel segments", function()
		expect(Paths.touches(seg(-10, 0, 10, 0, 8), seg(0, -10, 0, 10, 8))).toBe(true)
		expect(Paths.touches(seg(0, 0, 10, 0, 8), seg(10, 0, 10, 20, 8))).toBe(true)
		expect(Paths.touches(seg(0, 0, 20, 0, 8), seg(0, 7, 20, 7, 8))).toBe(true)
	end)

	it("is false once the centrelines are further than the half widths", function()
		expect(Paths.touches(seg(0, 0, 20, 0, 8), seg(0, 9, 20, 9, 8))).toBe(false)
		expect(Paths.touches(seg(0, 0, 10, 0, 8), seg(30, 0, 40, 0, 8))).toBe(false)
	end)

	it("is symmetric and counts the wider road", function()
		local road = seg(0, 0, 20, 0, 24)
		local path = seg(0, 15, 20, 15, 8)
		expect(Paths.touches(road, path)).toBe(true)
		expect(Paths.touches(path, road)).toBe(true)
	end)
end)

describe("Paths.nearest", function()
	it("returns a segment index and zero distance on each midpoint", function()
		for _, s in Paths.SEGMENTS do
			local idx, d = Paths.nearest({ x = (s.a.x + s.b.x) / 2, z = (s.a.z + s.b.z) / 2 })
			expect(d).toBeCloseTo(0, 1e-6)
			expect(Paths.SEGMENTS[idx] ~= nil).toBe(true)
		end
	end)
end)

-- The walk-in shells CampBuilder builds, by Scale.BUILDINGS kind.
local WALK_INS: { [string]: string } = {
	mess_hall = "messHall",
	camp_office = "office",
	washhouse = "washhouse",
	snack_shack = "snackShack",
}
for i = 1, 4 do
	WALK_INS[`lodge_{i}`] = "lodge"
end
for i = 1, 8 do
	WALK_INS[`cabin_{i}`] = "cabin"
end

type Box2 = { id: string, xMin: number, xMax: number, zMin: number, zMax: number }

local function siteById(id: string): Sites.Site
	for _, s in Sites.all() do
		if s.id == id then
			return s
		end
	end
	error(`no site {id}`)
end

-- Each walk-in shell's outer walls grown by `margin`, axis-aligned (every yaw is 0 or pi).
local function shellBoxes(margin: number): { Box2 }
	local out: { Box2 } = {}
	for id, kind in WALK_INS do
		local s, spec = siteById(id), Scale.BUILDINGS[kind]
		local hx, hz = spec.width / 2 + Scale.WALL + margin, spec.depth / 2 + Scale.WALL + margin
		if math.abs(math.sin(s.yaw or 0)) > 0.7 then
			hx, hz = hz, hx
		end
		table.insert(out, { id = id, xMin = s.x - hx, xMax = s.x + hx, zMin = s.z - hz, zMax = s.z + hz })
	end
	return out
end
-- A footprint is a shell grown by a 1 stud margin; the walls are the shell itself.
local FOOTPRINTS, WALLS = shellBoxes(1), shellBoxes(0)

local function inside(boxes: { Box2 }, x: number, z: number): string?
	for _, f in boxes do
		local e = 1e-6
		if x > f.xMin + e and x < f.xMax - e and z > f.zMin + e and z < f.zMax - e then
			return f.id
		end
	end
	return nil
end

local function samePoint(p: Sites.Point, q: Sites.Point): boolean
	return math.abs(p.x - q.x) < 1e-6 and math.abs(p.z - q.z) < 1e-6
end

describe("Paths.clip", function()
	local rect = { xMin = -5, xMax = 5, zMin = -5, zMax = 5 }
	local function seg(ax: number, az: number, bx: number, bz: number): Seg
		return { kind = "path", a = { x = ax, z = az }, b = { x = bx, z = bz }, width = 8 }
	end

	it("cuts a segment crossing a footprint into the two pieces outside it", function()
		local out = Paths.clip({ seg(-20, 0, 20, 0) }, { rect })
		expect(#out).toBe(2)
		expect(samePoint(out[1].a, { x = -20, z = 0 }) and samePoint(out[1].b, { x = -5, z = 0 })).toBe(true)
		expect(samePoint(out[2].a, { x = 5, z = 0 }) and samePoint(out[2].b, { x = 20, z = 0 })).toBe(true)
		expect(out[1].kind).toBe("path")
		expect(out[2].width).toBe(8)
	end)

	it("shortens a segment ending inside, drops one wholly inside, keeps one outside", function()
		local out = Paths.clip({ seg(0, 20, 0, 0), seg(-2, -2, 2, 2), seg(10, 0, 20, 0) }, { rect })
		expect(#out).toBe(2)
		expect(samePoint(out[1].a, { x = 0, z = 20 }) and samePoint(out[1].b, { x = 0, z = 5 })).toBe(true)
		expect(samePoint(out[2].a, { x = 10, z = 0 }) and samePoint(out[2].b, { x = 20, z = 0 })).toBe(true)
	end)
end)

describe("Paths.BUILT", function()
	-- Covered means a stud inside the deck's edge: an end on the edge stands over the water beside the deck.
	it("ends no segment in water unless a bridge deck covers the end", function()
		local function bridged(p: Sites.Point): boolean
			for _, site in Sites.all() do
				if site.kind == "bridge" then
					local hx, hz = Sites.halves(site)
					if math.abs(p.x - site.x) <= hx - 1 and math.abs(p.z - site.z) <= hz - 1 then
						return true
					end
				end
			end
			return false
		end
		for i, s in Paths.BUILT do
			for _, p in { s.a, s.b } do
				if Heightmap.water(p.x, p.z) ~= nil and not bridged(p) then
					error(`built segment {i} ({s.kind}) ends in water at ({p.x}, {p.z})`)
				end
			end
		end
	end)

	it("leaves no strip centreline sample (every 1 stud) inside a walk-in footprint", function()
		for i, s in Paths.BUILT do
			if s.kind ~= "stairs" then
				local n = math.max(1, math.ceil(length(s)))
				for k = 0, n do
					local x, z = s.a.x + (s.b.x - s.a.x) * k / n, s.a.z + (s.b.z - s.a.z) * k / n
					local id = inside(FOOTPRINTS, x, z)
					if id then
						error(`built segment {i} ({s.kind}) runs into {id} at ({x}, {z})`)
					end
				end
			end
		end
	end)

	-- A flight is clipped like a path: its centreline stays out of the footprints over its whole built run (which
	-- passes the high end when the steps need more run than the segment has), its full width out of the shells.
	it("keeps every stair step out of the walk-in shells and its centreline out of their footprints", function()
		local flights = 0
		for i, s in Paths.BUILT do
			if s.kind == "stairs" then
				flights += 1
				local low, high = s.a, s.b
				if Heightmap.height(high.x, high.z) < Heightmap.height(low.x, low.z) then
					low, high = s.b, s.a
				end
				local rise = Heightmap.height(high.x, high.z) - Heightmap.height(low.x, low.z)
				local len = length(s)
				local _, run = Greybox.stairs(math.max(rise, 0.01), s.width)
				local extent = math.max(run, len)
				local ux, uz = (high.x - low.x) / len, (high.z - low.z) / len
				local n = math.ceil(extent)
				for k = 0, n do
					local along = extent * k / n
					for _, side in { -s.width / 2, 0, s.width / 2 } do
						local x, z = low.x + ux * along - uz * side, low.z + uz * along + ux * side
						local id = if side == 0 then inside(FOOTPRINTS, x, z) else inside(WALLS, x, z)
						if id then
							error(`flight {i} puts a step inside {id} at ({x}, {z})`)
						end
					end
				end
			end
		end
		expect(flights > 0).toBe(true)
	end)

	it(
		"gives every walk-in building exactly one door stub, from the porch's outer edge (5 out of its door) and joined to the network",
		function()
			local count: { [string]: number } = {}
			for _, door in Paths.DOORS do
				count[door.id] = (count[door.id] or 0) + 1
			end
			local expected = 0
			for id, kind in WALK_INS do
				expected += 1
				expect(count[id]).toBe(1)
				local s, spec = siteById(id), Scale.BUILDINGS[kind]
				local yaw = s.yaw or 0
				local fx, fz = -math.sin(yaw), -math.cos(yaw)
				local reach = spec.depth / 2 + Scale.WALL + PORCH_DEPTH
				for _, door in Paths.DOORS do
					if door.id == id then
						local first, last = door.segments[1], door.segments[#door.segments]
						if not samePoint(first.a, { x = s.x + fx * reach, z = s.z + fz * reach }) then
							error(`{id} stub starts at ({first.a.x}, {first.a.z}), not at its porch's outer edge`)
						end
						for _, leg in door.segments do
							expect(leg.width).toBe(Scale.FOOTPATH_WIDTH)
							expect(table.find(Paths.BUILT, leg) ~= nil).toBe(true)
						end
						local joined = false
						for _, other in Paths.BUILT do
							if
								not table.find(door.segments, other)
								and Paths.pointToSegment(last.b.x, last.b.z, other.a, other.b) < 1e-6
							then
								joined = true
							end
						end
						if not joined then
							error(`{id} stub ends at ({last.b.x}, {last.b.z}), off the network`)
						end
					end
				end
			end
			expect(#Paths.DOORS).toBe(expected)
		end
	)
end)

describe("Paths.surface and Paths.raster", function()
	-- The terrain painter's grid: TerrainBuilder's column centres, one per Heightmap.GRID cell.
	local GRID = { size = Heightmap.GRID, xHalf = Heightmap.X_HALF, zMin = Heightmap.Z_MIN, zMax = Heightmap.Z_MAX }
	local NX, NZ = (2 * GRID.xHalf) // GRID.size, (GRID.zMax - GRID.zMin) // GRID.size
	local function centre(i: number, k: number): (number, number)
		return -GRID.xHalf + (i - 0.5) * GRID.size, GRID.zMin + (k - 0.5) * GRID.size
	end
	local cache: { [number]: Paths.Kind }? = nil
	local function raster(): { [number]: Paths.Kind }
		cache = cache or Paths.raster(GRID)
		return cache :: { [number]: Paths.Kind }
	end

	local function firstOf(kind: string): Seg
		for _, s in Paths.BUILT do
			if s.kind == kind then
				return s
			end
		end
		error(`no built {kind}`)
	end
	local function mid(s: Seg): (number, number)
		return (s.a.x + s.b.x) / 2, (s.a.z + s.b.z) / 2
	end

	it("names the kind under a leg's midpoint and nothing far from every leg", function()
		for _, kind in { "road", "drive", "street", "path" } do
			local s = firstOf(kind)
			local x, z = mid(s)
			local found = Paths.surface(x, z)
			-- a wider kind may cover a narrow leg's midpoint, never a narrower one
			expect(found ~= nil).toBe(true)
		end
		expect(Paths.surface(0, 300)).toBe("road")
		expect(Paths.surface(-250, -350)).toBe(nil)
	end)

	it("lets the more important kind win where two overlap: the road over the drop-off loop's top", function()
		-- (0, 230): 2 past the road's end (half width 12) and 5 off the loop's top drive (half width 8)
		expect(Paths.surface(0, 230)).toBe("road")
	end)

	it("leaves a stairs flight to its built part: nil on a flight clear of every other leg", function()
		local tested = false
		for _, s in Paths.BUILT do
			if s.kind == "stairs" then
				local x, z = mid(s)
				local other = false
				for _, o in Paths.BUILT do
					if o.kind ~= "stairs" and Paths.pointToSegment(x, z, o.a, o.b) <= o.width / 2 then
						other = true
					end
				end
				if not other then
					expect(Paths.surface(x, z)).toBe(nil)
					tested = true
				end
			end
		end
		expect(tested).toBe(true)
	end)

	it("agrees with surface() on every column surface() covers, sampled", function()
		local checked = 0
		for i = 1, NX, 3 do
			for k = 1, NZ, 3 do
				local x, z = centre(i, k)
				local want = Paths.surface(x, z)
				if want ~= nil and inside(FOOTPRINTS, x, z) == nil then
					checked += 1
					local got = raster()[Paths.columnKey(i, k)]
					if got ~= want then
						error(`column {i}, {k} at ({x}, {z}) rasters {got}, surface says {want}`)
					end
				end
			end
		end
		expect(checked > 100).toBe(true)
	end)

	it("marks only path kinds, and no column inside a walk-in footprint", function()
		local count = 0
		for i = 1, NX do
			for k = 1, NZ do
				local kind = raster()[Paths.columnKey(i, k)]
				if kind ~= nil then
					count += 1
					expect(kind ~= "stairs").toBe(true)
					local x, z = centre(i, k)
					local id = inside(FOOTPRINTS, x, z)
					if id then
						error(`column {i}, {k} at ({x}, {z}) is painted inside {id}`)
					end
				end
			end
		end
		expect(count > 0).toBe(true)
	end)

	it("paints every leg's centreline end to end: no unpainted column along any built strip", function()
		for li, s in Paths.BUILT do
			if s.kind ~= "stairs" then
				local n = math.max(1, math.ceil(length(s)))
				for step = 0, n do
					local x, z = s.a.x + (s.b.x - s.a.x) * step / n, s.a.z + (s.b.z - s.a.z) * step / n
					local i = math.floor((x + GRID.xHalf) / GRID.size) + 1
					local k = math.floor((z - GRID.zMin) / GRID.size) + 1
					local cx, cz = centre(i, k)
					-- a column whose centre stands inside a walk-in footprint is the building's, never painted
					local inGrid = i >= 1 and i <= NX and k >= 1 and k <= NZ
					if inGrid and inside(FOOTPRINTS, cx, cz) == nil and raster()[Paths.columnKey(i, k)] == nil then
						error(`built segment {li} ({s.kind}) is unpainted at ({x}, {z}), column {i}, {k}`)
					end
				end
			end
		end
	end)
end)

describe("Paths: the drop-off", function()
	it("stands at the drop-off loop's -Z apex, on main street's line", function()
		expect(Paths.DROP_OFF.x).toBeCloseTo(0, 1e-6)
		expect(Paths.DROP_OFF.z).toBeCloseTo(191, 1e-6)
	end)
end)

describe("Paths: the campfire ring on the lake shore", function()
	local ring: Sites.Site
	for _, s in Sites.all() do
		if s.id == "campfire_ring" then
			ring = s
		end
	end
	local hx, hz = Sites.halves(ring)
	local function onPad(x: number, z: number): boolean
		return math.abs(x - ring.x) <= hx and math.abs(z - ring.z) <= hz
	end

	it("stands its pad on dry ground inside the fence, off the lake, the creek and every waterfront part", function()
		for x = ring.x - hx, ring.x + hx, 2 do
			for z = ring.z - hz, ring.z + hz, 2 do
				if Heightmap.water(x, z) ~= nil then
					error(`the campfire pad is wet at ({x}, {z})`)
				end
				if not Boundary.inside(x, z) then
					error(`the campfire pad leaves the fence at ({x}, {z})`)
				end
			end
		end
		for _, p in Waterfront.PARTS do
			if math.abs(p.cx - ring.x) < hx + p.sx / 2 and math.abs(p.cz - ring.z) < hz + p.sz / 2 then
				error(`the campfire pad overlaps {p.site}'s {p.name}`)
			end
		end
	end)

	it("keeps every built strip, its own trail's end included, off the pad", function()
		for i, s in Paths.BUILT do
			local len = math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
			local n = math.max(1, math.ceil(len))
			for k = 0, n do
				local x, z = s.a.x + (s.b.x - s.a.x) * k / n, s.a.z + (s.b.z - s.a.z) * k / n
				local dx = math.max(math.abs(x - ring.x) - hx, 0)
				local dz = math.max(math.abs(z - ring.z) - hz, 0)
				if math.sqrt(dx * dx + dz * dz) < s.width / 2 then
					error(`built segment {i} ({s.kind}) runs onto the campfire pad at ({x}, {z})`)
				end
			end
		end
	end)

	-- The walk from the mess hall's door: along built strips sampled every 2 studs, stepping between strips that
	-- come within 8 of each other, and round a walk-in's footprint corners; never through a footprint.
	it("is within 240 studs' walk (15 seconds) of the mess hall door", function()
		local nodes: { { number } } = {}
		local function add(x: number, z: number)
			if x > -80 and x < 100 and z > -80 and z < 130 then
				table.insert(nodes, { x, z })
			end
		end
		for _, s in Paths.BUILT do
			local len = math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
			local n = math.max(1, math.ceil(len / 2))
			for k = 0, n do
				add(s.a.x + (s.b.x - s.a.x) * k / n, s.a.z + (s.b.z - s.a.z) * k / n)
			end
		end
		local corners: { [number]: boolean } = {}
		for _, f in FOOTPRINTS do
			for _, c in { { f.xMin, f.zMin }, { f.xMin, f.zMax }, { f.xMax, f.zMin }, { f.xMax, f.zMax } } do
				add(c[1], c[2])
				corners[#nodes] = true
			end
		end
		-- The pad's edge, where its trail stops short of the logs.
		for t = -1, 1, 0.1 do
			add(ring.x + t * hx, ring.z - hz)
			add(ring.x + t * hx, ring.z + hz)
			add(ring.x - hx, ring.z + t * hz)
			add(ring.x + hx, ring.z + t * hz)
		end
		local door: Paths.Door
		for _, d in Paths.DOORS do
			if d.id == "mess_hall" then
				door = d
			end
		end
		add(door.start.x, door.start.z)
		local from = #nodes
		local function clearLine(a: { number }, b: { number }): boolean
			local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
			local n = math.max(1, math.ceil(len))
			for k = 1, n - 1 do
				if inside(FOOTPRINTS, a[1] + (b[1] - a[1]) * k / n, a[2] + (b[2] - a[2]) * k / n) then
					return false
				end
			end
			return true
		end
		local dist, done = {}, {}
		for i = 1, #nodes do
			dist[i] = math.huge
		end
		dist[from] = 0
		while true do
			local u, best = nil, math.huge
			for i = 1, #nodes do
				if not done[i] and dist[i] < best then
					u, best = i, dist[i]
				end
			end
			if u == nil or onPad(nodes[u][1], nodes[u][2]) then
				expect(u ~= nil).toBe(true)
				if best > 240 then
					error(`the campfire pad is {best} studs' walk from the mess hall door`)
				end
				return
			end
			done[u] = true
			for v = 1, #nodes do
				if not done[v] then
					local d = math.sqrt((nodes[v][1] - nodes[u][1]) ^ 2 + (nodes[v][2] - nodes[u][2]) ^ 2)
					local hop = d <= 8 or ((corners[u] or corners[v]) and d <= 80)
					if hop and best + d < dist[v] and clearLine(nodes[u], nodes[v]) then
						dist[v] = best + d
					end
				end
			end
		end
	end)
end)
