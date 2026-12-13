--!strict
-- The camp's hand-authored path network: one piece from the drop-off, every leg dry, walkable or a flight, clear of
-- every walk-in's walls and every open pad it does not land on, and every site served.
local Boundary = require("../src/shared/Boundary")
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local COUNTY_ROAD = { zMin = 232, zMax = 360, width = 24 }
local PORCH_DEPTH = 5 -- Greybox.exterior's porch deck, at every walk-in's door
local LOOP_OUTER = { cx = 0, cz = 208, rx = 32, rz = 24 }
local JOIN = 0.5 -- legs join where one's end stands within this of the other's centreline
local WALL_CLEAR = 2 -- a strip's edge keeps this far off every walk-in's walls: 1 off its footprint (walls + 1)
local DOOR_LEG = { min = 4, max = 10 }
-- Open sites a trail may cross: the flagpole green is a plaza, a bridge carries its trail over the creek, the road
-- runs through the entrance arch and the parking bay is the spur's end.
local CROSSABLE = { hub = true, bridge = true, landmark = true, road = true }

type Seg = Paths.Segment

local function length(s: Seg): number
	return math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
end

local function name(s: Seg): string
	return `{s.kind} ({s.a.x}, {s.a.z}) to ({s.b.x}, {s.b.z})`
end

-- Whether (x, z) stands on a bridge site's deck.
local function onBridge(x: number, z: number): boolean
	for _, site in Sites.all() do
		if site.kind == "bridge" then
			local hx, hz = Sites.halves(site)
			if math.abs(x - site.x) <= hx and math.abs(z - site.z) <= hz then
				return true
			end
		end
	end
	return false
end

-- Ground grade every 4 studs, skipping a step with an end on a bridge deck (the ground under it is the creek bed).
local function gradePasses(s: Seg): (boolean, number)
	local len = length(s)
	local steps = math.max(1, math.ceil(len / 4))
	local worst = 0
	local prevH, prevT, prevSkip = nil :: number?, 0, true
	for k = 0, steps do
		local t = k / steps
		local x, z = s.a.x + (s.b.x - s.a.x) * t, s.a.z + (s.b.z - s.a.z) * t
		local skip = onBridge(x, z)
		local h = Heightmap.height(x, z)
		if prevH ~= nil and not skip and not prevSkip then
			worst = math.max(worst, math.abs(h - prevH) / ((t - prevT) * len))
		end
		prevH, prevT, prevSkip = h, t, skip
	end
	return worst <= Scale.WALK_GRADE_MAX + 1e-9, worst
end

local function stairsPass(s: Seg): boolean
	local rise = math.abs(Heightmap.height(s.b.x, s.b.z) - Heightmap.height(s.a.x, s.a.z))
	return rise / length(s) <= 0.5 + 1e-9
end

-- Raise one error listing every problem found, so a failing run names them all.
local function report(problems: { string })
	if #problems > 0 then
		error(table.concat(problems, "\n"))
	end
end

describe("Paths: the road and the drop-off loop", function()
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

	it("builds exactly the authored network: BUILT is SEGMENTS", function()
		expect(Paths.BUILT).toBe(Paths.SEGMENTS)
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

-- Distance from (x, z) to a box (0 inside it).
local function toBox(x: number, z: number, b: Box2): number
	local dx = math.max(b.xMin - x, x - b.xMax, 0)
	local dz = math.max(b.zMin - z, z - b.zMax, 0)
	return math.sqrt(dx * dx + dz * dz)
end

-- Points along a leg's centreline, `step` apart or closer, both ends included.
local function samples(s: Seg, step: number): { { number } }
	local out = {}
	local n = math.max(1, math.ceil(length(s) / step))
	for k = 0, n do
		table.insert(out, { s.a.x + (s.b.x - s.a.x) * k / n, s.a.z + (s.b.z - s.a.z) * k / n })
	end
	return out
end

-- Every open site's pad: a dataset site with a footprint that is not a walk-in shell.
local function openSites(): { Sites.Site }
	local out = {}
	for _, site in Sites.all() do
		if site.w > 0 and WALK_INS[site.id] == nil then
			table.insert(out, site)
		end
	end
	return out
end

local function onPad(site: Sites.Site, x: number, z: number, inset: number): boolean
	local hx, hz = Sites.halves(site)
	return math.abs(x - site.x) <= hx - inset and math.abs(z - site.z) <= hz - inset
end

-- Each door's legs, and every leg that is some door's.
local doorOf: { [Seg]: string } = {}
for _, door in Paths.DOORS do
	for _, l in door.segments do
		doorOf[l] = door.id
	end
end

describe("Paths: the network", function()
	it("is one piece: every leg reached from the drop-off over shared ends and T-joins within 0.5", function()
		local legs = Paths.BUILT
		local function joined(s: Seg, o: Seg): boolean
			for _, p in { s.a, s.b } do
				if Paths.pointToSegment(p.x, p.z, o.a, o.b) <= JOIN then
					return true
				end
			end
			for _, p in { o.a, o.b } do
				if Paths.pointToSegment(p.x, p.z, s.a, s.b) <= JOIN then
					return true
				end
			end
			return false
		end
		local seen: { [number]: boolean } = {}
		local queue = {}
		for i, s in legs do
			if Paths.pointToSegment(Paths.DROP_OFF.x, Paths.DROP_OFF.z, s.a, s.b) <= JOIN then
				seen[i] = true
				table.insert(queue, i)
			end
		end
		while #queue > 0 do
			local i = table.remove(queue) :: number
			for j, s in legs do
				if not seen[j] and joined(legs[i], s) then
					seen[j] = true
					table.insert(queue, j)
				end
			end
		end
		local problems = {}
		for i, s in legs do
			if not seen[i] then
				table.insert(problems, `leg {i} ({name(s)}) is not reached from the drop-off`)
			end
		end
		report(problems)
		-- the reachable() the server uses agrees: every leg touches the spawn's piece
		local reach = Paths.reachable()
		for i in legs do
			expect(reach[i]).toBe(true)
		end
	end)

	it("has no leg under 2 studs", function()
		local problems = {}
		for i, s in Paths.BUILT do
			if length(s) < 2 - 1e-9 then
				table.insert(problems, `leg {i} ({name(s)}) is {length(s)} long`)
			end
		end
		report(problems)
	end)

	-- Where exactly two trail legs meet end to end (door legs aside), the walk turns by at most 60 degrees.
	it("chamfers every bend: no turn sharper than 60 degrees between two legs meeting end to end", function()
		local problems = {}
		local trails = {}
		for _, s in Paths.BUILT do
			if doorOf[s] == nil then
				table.insert(trails, s)
			end
		end
		for _, s in trails do
			for _, p in { s.a, s.b } do
				local meeting, through = {}, false
				for _, o in trails do
					if samePoint(o.a, p) or samePoint(o.b, p) then
						table.insert(meeting, o)
					elseif Paths.pointToSegment(p.x, p.z, o.a, o.b) <= JOIN then
						through = true
					end
				end
				if #meeting == 2 and not through then
					-- each leg's direction pointing away from p; a straight walk puts them 180 degrees apart
					local dirs = {}
					for _, o in meeting do
						local q = if samePoint(o.a, p) then o.b else o.a
						table.insert(dirs, { (q.x - p.x) / length(o), (q.z - p.z) / length(o) })
					end
					local cos = dirs[1][1] * dirs[2][1] + dirs[1][2] * dirs[2][2]
					local turn = 180 - math.deg(math.acos(math.clamp(cos, -1, 1)))
					if turn > 60 + 1e-6 then
						table.insert(problems, `the walk turns {turn} degrees at ({p.x}, {p.z})`)
					end
				end
			end
		end
		report(problems)
	end)

	it("keeps every strip 1 stud off every walk-in's walls, a door leg's own porch aside", function()
		local problems = {}
		for i, s in Paths.BUILT do
			for _, wall in WALLS do
				if doorOf[s] ~= wall.id then
					for _, p in samples(s, 0.5) do
						local d = toBox(p[1], p[2], wall) - s.width / 2
						if d < WALL_CLEAR - 1e-6 then
							table.insert(problems, `leg {i} ({name(s)}) comes {d} off {wall.id}'s walls`)
							break
						end
					end
				end
			end
		end
		report(problems)
	end)

	-- A leg landing on a pad (a stair landing, a court's edge) ends on it; only a landing stands inside, so a leg
	-- whose ends are both on the edge never enters it.
	it("crosses no open pad it does not land in", function()
		-- The athletics trail runs edge to edge across the open basketball pavilion: the creek, the snack shack and the
		-- pavilion leave no dry line round it to the soccer pitch.
		local CROSSES = { basketball_pavilion = { a = { x = -55, z = 111 }, b = { x = -109, z = 111 } } }
		local problems = {}
		for i, s in Paths.BUILT do
			for _, site in openSites() do
				local allowed = CROSSES[site.id]
				local landing = onPad(site, s.a.x, s.a.z, 1e-6) or onPad(site, s.b.x, s.b.z, 1e-6)
				local named = allowed ~= nil and samePoint(s.a, allowed.a) and samePoint(s.b, allowed.b)
				if not CROSSABLE[site.kind] and not landing and not named then
					for _, p in samples(s, 0.5) do
						if onPad(site, p[1], p[2], 1e-6) then
							table.insert(problems, `leg {i} ({name(s)}) crosses {site.id} at ({p[1]}, {p[2]})`)
							break
						end
					end
				end
			end
		end
		report(problems)
	end)

	it("keeps every leg dry, sampled every 2 studs, except over a bridge's deck", function()
		local problems = {}
		for i, s in Paths.BUILT do
			for _, p in samples(s, 2) do
				if Heightmap.water(p[1], p[2]) ~= nil and not onBridge(p[1], p[2]) then
					table.insert(problems, `leg {i} ({name(s)}) is wet at ({p[1]}, {p[2]})`)
					break
				end
			end
		end
		report(problems)
	end)

	it("keeps every non-stairs leg within WALK_GRADE_MAX, sampled every 4 studs", function()
		-- The drop-off loop's south-west leg (the dataset's loop, unchanged) skirts the creek's bank.
		local function bank(s: Seg): boolean
			return s.kind == "drive" and math.max(s.a.x, s.b.x) < -11 and math.max(s.a.z, s.b.z) < 200
		end
		local problems = {}
		for i, s in Paths.BUILT do
			if s.kind ~= "stairs" and not bank(s) then
				local ok, worst = gradePasses(s)
				if not ok then
					table.insert(problems, `leg {i} ({name(s)}) climbs {worst} per stud`)
				end
			end
		end
		report(problems)
	end)

	it("keeps every stairs flight within the 1:2 step slope", function()
		local flights = 0
		for i, s in Paths.BUILT do
			if s.kind == "stairs" then
				flights += 1
				if not stairsPass(s) then
					error(`flight {i} ({name(s)}) rises more than 0.5 per stud of run`)
				end
			end
		end
		expect(flights >= 6).toBe(true)
	end)

	-- CampBuilder builds every stairs leg as a flight (Greybox.stairs needs a rise) and the terrain paints no flight.
	it("climbs at least half a step on every stairs flight", function()
		for i, s in Paths.BUILT do
			if s.kind == "stairs" then
				local rise = math.abs(Heightmap.height(s.b.x, s.b.z) - Heightmap.height(s.a.x, s.a.z))
				if rise < Scale.STEP_RISE / 2 then
					error(`flight {i} ({name(s)}) climbs only {rise}`)
				end
			end
		end
	end)

	-- A flight's built run passes the high end when the steps need more run than the segment has.
	it("keeps every stair step out of the walk-in shells and its centreline out of their footprints", function()
		for i, s in Paths.BUILT do
			if s.kind == "stairs" then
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
	end)

	-- The water blob and the high dive stand out in the lake, reached by swimming to their swim-up decks
	-- (Waterfront); the waterslide's chute spreads over the lake, its tower within 40 of the lake shore trail's end.
	it("serves every site: a leg lands on each open site's pad, a door leg at each walk-in", function()
		local SWIM = { water_blob = true, high_dive = true }
		local problems = {}
		for _, site in openSites() do
			if site.id == "waterslide" then
				local best = math.huge
				for _, s in Paths.BUILT do
					for u = -0.5, 0.5, 0.125 do
						for v = -0.5, 0.5, 0.125 do
							local x, z = site.x + u * site.w, site.z + v * site.d
							best = math.min(best, Paths.pointToSegment(x, z, s.a, s.b))
						end
					end
				end
				if best > 40 then
					table.insert(problems, `the waterslide is {best} from the nearest leg`)
				end
			elseif not SWIM[site.id] then
				local served = false
				for _, s in Paths.BUILT do
					served = served or onPad(site, s.a.x, s.a.z, 0) or onPad(site, s.b.x, s.b.z, 0)
					if CROSSABLE[site.kind] and not served then
						for _, p in samples(s, 1) do
							served = served or onPad(site, p[1], p[2], 0)
						end
					end
				end
				if not served then
					table.insert(problems, `no leg lands on {site.id}'s pad`)
				end
			end
		end
		report(problems)
	end)

	-- Terrace 2A is narrow: cabin 1's and cabin 2's porches face each other 4 apart across the one trail between them,
	-- and cabin 3's porch stands 2.5 off the trail along its front.
	it("gives every walk-in one door leg from its porch's outer edge out 4 to 10 to the trail at its front", function()
		local SHORT = { cabin_1 = true, cabin_2 = true, cabin_3 = true }
		local count: { [string]: number } = {}
		for _, door in Paths.DOORS do
			count[door.id] = (count[door.id] or 0) + 1
		end
		local expected = 0
		local problems = {}
		for id, kind in WALK_INS do
			expected += 1
			expect(count[id]).toBe(1)
			local s, spec = siteById(id), Scale.BUILDINGS[kind]
			local yaw = s.yaw or 0
			local fx, fz = -math.sin(yaw), -math.cos(yaw)
			local reach = spec.depth / 2 + Scale.WALL + PORCH_DEPTH
			for _, door in Paths.DOORS do
				if door.id == id then
					local first = door.segments[1]
					if not samePoint(first.a, { x = s.x + fx * reach, z = s.z + fz * reach }) then
						table.insert(problems, `{id}'s leg starts at ({first.a.x}, {first.a.z}), off its porch's edge`)
					end
					expect(samePoint(door.start, first.a)).toBe(true)
					expect(samePoint(door.approach, first.b)).toBe(true)
					local len = length(first)
					if not SHORT[id] and (len < DOOR_LEG.min or len > DOOR_LEG.max) then
						table.insert(problems, `{id}'s door leg is {len} long`)
					end
					for _, leg in door.segments do
						expect(leg.width).toBe(Scale.FOOTPATH_WIDTH)
						expect(table.find(Paths.BUILT, leg) ~= nil).toBe(true)
					end
					local joined = false
					for _, other in Paths.BUILT do
						if
							doorOf[other] == nil
							and Paths.pointToSegment(door.approach.x, door.approach.z, other.a, other.b) < 1e-6
						then
							joined = true
						end
					end
					if not joined then
						table.insert(
							problems,
							`{id}'s leg ends at ({door.approach.x}, {door.approach.z}), off every trail`
						)
					end
				end
			end
		end
		report(problems)
		expect(#Paths.DOORS).toBe(expected)
	end)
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

	it(
		"names a terrain material for every kind raster() marks: trails ground, streets cobbles, drives and road asphalt",
		function()
			expect(Paths.MATERIAL.path).toBe("Ground")
			expect(Paths.MATERIAL.street).toBe("Cobblestone")
			expect(Paths.MATERIAL.drive).toBe("Asphalt")
			expect(Paths.MATERIAL.road).toBe("Asphalt")
			-- a flight is a built part: no column paints as stairs
			expect(Paths.MATERIAL.stairs).toBe(nil)
			for key, kind in raster() do
				if Paths.MATERIAL[kind] == nil then
					error(`column {key} rasters {kind}, which names no material`)
				end
			end
		end
	)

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
