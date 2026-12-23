--!strict
-- The waterfront's layout: the H-dock, swim raft and canoe rack, the high dive, the water blob and the waterslide,
-- every piece sized for a 5.5-stud camper, inside the lake, apart, over deep water where anyone lands, climbed by
-- Scale's stairs and clear of the built paths.
local Boundary = require("../src/shared/Boundary")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local W = Heightmap.LAKE_WATER_Y
local EPS = 1e-6

local function inPoly(poly: { Sites.Point }, x: number, z: number): boolean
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

local function corners(p: Waterfront.Part): { { number } }
	local hx, hz = p.sx / 2, p.sz / 2
	return {
		{ p.cx - hx, p.cz - hz },
		{ p.cx + hx, p.cz - hz },
		{ p.cx - hx, p.cz + hz },
		{ p.cx + hx, p.cz + hz },
	}
end

-- Gap between two parts' plan rectangles; 0 when they overlap.
local function gap(a: Waterfront.Part, b: Waterfront.Part): number
	local dx = math.max(math.abs(a.cx - b.cx) - (a.sx + b.sx) / 2, 0)
	local dz = math.max(math.abs(a.cz - b.cz) - (a.sz + b.sz) / 2, 0)
	return math.sqrt(dx * dx + dz * dz)
end

local function site(id: string): Sites.Site
	for _, s in Sites.all() do
		if s.id == id then
			return s
		end
	end
	error(`no site {id}`)
end

local function top(p: Waterfront.Part): number
	return p.cy + p.sy / 2
end

local function piece(name: string): { Waterfront.Part }
	local out = {}
	for _, p in Waterfront.PARTS do
		if p.piece == name then
			table.insert(out, p)
		end
	end
	expect(#out > 0).toBe(true)
	return out
end

local function named(name: string): { Waterfront.Part }
	local out = {}
	for _, p in Waterfront.PARTS do
		if p.name == name then
			table.insert(out, p)
		end
	end
	return out
end

describe("Waterfront places each piece", function()
	it("stands the dock, raft, high dive and blob inside the water polygon", function()
		for _, name in { "dock", "raft", "high_dive", "water_blob" } do
			for _, p in piece(name) do
				for _, c in corners(p) do
					if not inPoly(Heightmap.LAKE_WATER_POLY, c[1], c[2]) then
						error(`{name} {p.name} corner ({c[1]}, {c[2]}) is out of the water`)
					end
				end
			end
		end
	end)

	it(
		"stands the gangway and canoe rack on the beach, the slide tower in the camp, the chute over beach or lake",
		function()
			for _, name in { "gangway", "canoe_rack", "slide_tower", "slide_chute" } do
				for _, p in piece(name) do
					for _, c in corners(p) do
						expect(inPoly(Heightmap.LAKE_BEACH_POLY, c[1], c[2]) or name == "slide_tower").toBe(true)
						expect(Boundary.inside(c[1], c[2])).toBe(true)
						if name == "canoe_rack" then
							expect(Heightmap.water(c[1], c[2])).toBe(nil)
						end
					end
				end
			end
		end
	)

	it("keeps pieces of different sites at least GAP apart", function()
		expect(Waterfront.GAP >= 12).toBe(true)
		for i, a in Waterfront.PARTS do
			for j = i + 1, #Waterfront.PARTS do
				local b = Waterfront.PARTS[j]
				if a.site ~= b.site and gap(a, b) < Waterfront.GAP - EPS then
					error(`{a.piece} {a.name} is {gap(a, b)} from {b.piece} {b.name}`)
				end
			end
		end
	end)

	it("keeps every part off the built paths except the gangway that meets its trail", function()
		for _, p in Waterfront.PARTS do
			for _, s in Paths.BUILT do
				for u = -1, 1, 0.25 do
					for v = -1, 1, 0.25 do
						local d = Paths.pointToSegment(p.cx + u * p.sx / 2, p.cz + v * p.sz / 2, s.a, s.b)
						if d < s.width / 2 and p.piece ~= "gangway" then
							error(`{p.piece} {p.name} lies on a path`)
						end
					end
				end
			end
		end
		local trailEnd = false
		for _, s in Paths.BUILT do
			for _, p in piece("gangway") do
				for _, e in { s.a, s.b } do
					if math.abs(e.x - p.cx) <= p.sx / 2 + EPS and math.abs(e.z - p.cz) <= p.sz / 2 + EPS then
						trailEnd = true
					end
				end
			end
		end
		expect(trailEnd).toBe(true)
	end)

	it("matches each waterfront site's footprint to its pieces but rails, ladders, raft and canoe rack", function()
		for _, id in { "waterfront_dock", "high_dive", "water_blob", "waterslide" } do
			local s = site(id)
			local x, z, w, d = Waterfront.footprint(id)
			if
				math.abs(s.x - x) > EPS
				or math.abs(s.z - z) > EPS
				or math.abs(s.w - w) > EPS
				or math.abs(s.d - d) > EPS
			then
				error(`{id} row {s.x}, {s.z}, {s.w} x {s.d}; footprint {x}, {z}, {w} x {d}`)
			end
		end
	end)
end)

describe("Waterfront entries", function()
	it("lands every jump, drop and slide exit on a 12 x 12 patch of open deep water", function()
		expect(#Waterfront.ENTRIES >= 6).toBe(true)
		local half = Waterfront.PATCH / 2
		expect(Waterfront.PATCH >= 12).toBe(true)
		for _, e in Waterfront.ENTRIES do
			for u = -half, half, 1 do
				for v = -half, half, 1 do
					local x, z = e.x + u, e.z + v
					if Heightmap.water(x, z) ~= W or Heightmap.height(x, z) > W - 8 then
						error(`{e.name} lands on shallow water at ({x}, {z})`)
					end
					for _, p in Waterfront.PARTS do
						if p.base and math.abs(x - p.cx) < p.sx / 2 and math.abs(z - p.cz) < p.sz / 2 then
							error(`{e.name} lands on {p.piece} {p.name}`)
						end
					end
				end
			end
		end
	end)
end)

describe("Waterfront stairs", function()
	it("climbs every flight at Scale's rise and tread, from a deck to a deck", function()
		expect(#Waterfront.FLIGHTS >= 10).toBe(true)
		for _, f in Waterfront.FLIGHTS do
			expect(f.rise <= Scale.STEP_RISE + EPS).toBe(true)
			expect(f.steps <= Scale.STEPS_PER_FLIGHT_MAX).toBe(true)
			local run = f.steps * Scale.STEP_TREAD
			local ends = {
				{ x = f.x, z = f.z, y = f.y0 },
				{ x = f.x + f.dx * run, z = f.z + f.dz * run, y = f.y0 + f.steps * f.rise },
			}
			for _, e in ends do
				local met = false
				for _, p in Waterfront.PARTS do
					if
						p.deck
						and math.abs(top(p) - e.y) < 0.01
						and math.abs(e.x - p.cx) <= p.sx / 2 + EPS
						and math.abs(e.z - p.cz) <= p.sz / 2 + EPS
					then
						met = true
					end
				end
				if not met then
					error(`a {f.site} flight ends at ({e.x}, {e.y}, {e.z}) on no deck`)
				end
			end
		end
	end)

	it("lays each step as a STEP_TREAD box", function()
		for _, p in named("Step") do
			expect(math.abs(math.min(p.sx, p.sz) - Scale.STEP_TREAD) < EPS).toBe(true)
		end
	end)
end)

describe("Waterfront sizes", function()
	it("builds the H-dock about 60 x 66 with its deck 10 wide and 2 over the water", function()
		local dock = site("waterfront_dock")
		expect(dock.w >= 58 and dock.w <= 70).toBe(true)
		expect(dock.d >= 60 and dock.d <= 72).toBe(true)
		for _, p in piece("dock") do
			if p.deck then
				expect(math.abs(top(p) - (W + 2)) < EPS).toBe(true)
			end
		end
		for _, p in piece("gangway") do
			expect(math.min(p.sx, p.sz)).toBe(10)
		end
		expect(#named("LowDive")).toBe(1)
		expect(math.abs(top(named("LowDive")[1]) - (W + 3)) < EPS).toBe(true)
		expect(#named("FloatLine") >= 1 and not named("FloatLine")[1].solid).toBe(true)
		local ladders = 0
		for _, p in piece("dock") do
			if p.climb then
				ladders += 1
			end
		end
		expect(ladders >= 3).toBe(true) -- two out of the crib and the lifeguard chair's
		local seat = named("ChairSeat")[1]
		expect(math.abs(top(seat) - (W + 2 + 8)) < EPS).toBe(true)
		local raft = named("Raft")[1]
		expect(raft.sx == 16 and raft.sz == 16).toBe(true)
		expect(#named("Canoe")).toBe(3)
	end)

	it("raises three high dive platforms 10, 20 and 30 over the water, each with a 6-wide board", function()
		local boards = named("Board")
		expect(#boards).toBe(3)
		local heights = {}
		for _, b in boards do
			expect(math.min(b.sx, b.sz)).toBe(6)
			table.insert(heights, math.floor(top(b) - W + 0.5))
		end
		table.sort(heights)
		expect(heights[1] == 10 and heights[2] == 20 and heights[3] == 30).toBe(true)
		local hd = site("high_dive")
		expect(math.min(hd.w, hd.d) >= 20).toBe(true)
	end)

	it("floats a 44 x 16 blob below a launch platform 14 over the water", function()
		local blob = named("Blob")[1]
		expect(math.max(blob.sx, blob.sz) == 44 and math.min(blob.sx, blob.sz) == 16).toBe(true)
		expect(math.abs(top(named("LaunchPlatform")[1]) - (W + 14)) < EPS).toBe(true)
	end)

	it(
		"runs the slide 8 wide from 36 over the water, two turns and at least 100 of run, to 2 over the water",
		function()
			local pts = Waterfront.CHUTE.points
			expect(Waterfront.CHUTE.width).toBe(8)
			expect(#pts >= 4).toBe(true) -- three legs, two turns
			expect(math.abs(pts[1].y - (W + 36)) < EPS).toBe(true)
			expect(math.abs(pts[#pts].y - (W + 2)) < EPS).toBe(true)
			local run, legs = 0, 0
			for i = 2, #pts do
				local len = math.sqrt((pts[i].x - pts[i - 1].x) ^ 2 + (pts[i].z - pts[i - 1].z) ^ 2)
				run += len
				local fall = pts[i - 1].y - pts[i].y
				if len > 4 + EPS then
					legs += 1
					expect(fall / len > 0.2).toBe(true) -- every leg falls
				else
					expect(math.abs(fall) < EPS).toBe(true) -- a half of a turn's square is level
				end
				expect(pts[i].x == pts[i - 1].x or pts[i].z == pts[i - 1].z).toBe(true) -- no corner cut
			end
			expect(run >= 100).toBe(true)
			expect(legs).toBe(3)
		end
	)
end)

describe("Waterfront.CHUTE", function()
	local pts, bars = Waterfront.CHUTE.points, Waterfront.CHUTE.bars

	-- True when (x, z) is over the bar's plan, grown by `by` (every bar runs along x or z).
	local function over(q: Waterfront.Bar, x: number, z: number, by: number): boolean
		local alongX = math.abs(q.b.x - q.a.x) > math.abs(q.b.z - q.a.z)
		local gx = by + (if alongX then 0 else q.width / 2)
		local gz = by + (if alongX then q.width / 2 else 0)
		return x > math.min(q.a.x, q.b.x) - gx
			and x < math.max(q.a.x, q.b.x) + gx
			and z > math.min(q.a.z, q.b.z) - gz
			and z < math.max(q.a.z, q.b.z) + gz
	end
	local function under(name: string, x: number, z: number, by: number): Waterfront.Bar?
		for _, q in bars do
			if q.name == name and over(q, x, z, by) then
				return q
			end
		end
		return nil
	end
	-- The height of a bar's middle line beside (x, z).
	local function line(q: Waterfront.Bar, x: number, z: number): number
		local dx, dz = q.b.x - q.a.x, q.b.z - q.a.z
		local u = ((x - q.a.x) * dx + (z - q.a.z) * dz) / (dx * dx + dz * dz)
		return q.a.y + (q.b.y - q.a.y) * u
	end
	-- Calls `visit` every tenth of a stud of the ride (a wall is 0.4 thick), with the way it heads there.
	local function ride(visit: (x: number, y: number, z: number, dx: number, dz: number) -> ())
		for i = 2, #pts do
			local a, b = pts[i - 1], pts[i]
			local len = math.abs(b.x - a.x) + math.abs(b.z - a.z)
			for d = 0.05, len - 0.05, 0.1 do
				local u = d / len
				visit(
					a.x + (b.x - a.x) * u,
					a.y + (b.y - a.y) * u,
					a.z + (b.z - a.z) * u,
					(b.x - a.x) / len,
					(b.z - a.z) / len
				)
			end
		end
	end

	it("puts no wall in the way of the ride", function()
		ride(function(x, _, z, dx, dz)
			for across = -3.5, 3.5, 0.5 do
				local wall = under("ChuteWall", x - dz * across, z + dx * across, 0)
				if wall then
					error(`a wall crosses the ride at ({x}, {z})`)
				end
			end
		end)
	end)

	it("keeps the floor on the ride's line all the way, turns included", function()
		ride(function(x, y, z)
			local found = 0
			for _, q in bars do
				if q.name == "Chute" and over(q, x, z, 0) then
					found += 1
					expect(line(q, x, z)).toBeCloseTo(y, 1e-6)
				end
			end
			expect(found).toBe(1)
		end)
	end)

	it("walls every edge of the floor but the way in and the way out", function()
		local first, last = pts[1], pts[#pts]
		local wayIn, wayOut = 0, 0
		for x = -164.1, -80, 0.2 do
			for z = -145.1, -95, 0.2 do
				-- just off the floor's edge
				if under("Chute", x, z, 0.15) and not under("Chute", x, z, 0.01) then
					local wall = under("ChuteWall", x, z, 0.01)
					if wall then
						-- it stands on the floor beside it and rises 2 over it
						local floor = under("Chute", x, z, 0.15) :: Waterfront.Bar
						local up = line(wall, x, z) - line(floor, x, z)
						expect(up).toBeCloseTo(wall.height / 2, 0.1)
						expect(wall.height).toBe(2)
					else
						if math.abs(x - first.x) < 0.2 and math.abs(z - first.z) < 4.2 then
							wayIn += 1
						elseif math.abs(x - last.x) < 0.2 and math.abs(z - last.z) < 4.2 then
							wayOut += 1
						else
							error(`the chute's edge is open at ({x}, {z})`)
						end
					end
				end
			end
		end
		-- both ends are open across the 7.6 between the walls (whose own ends count too)
		expect(wayIn * 0.2 > 7).toBe(true)
		expect(wayOut * 0.2 > 7).toBe(true)
	end)
end)

describe("Waterfront headroom", function()
	local HEADROOM = 7
	local SLACK = 0.1 -- a box overlapping a walked box's edge by less than this stands beside it, not over it

	local function walked(q: Waterfront.Part): boolean
		return q.name == "Step" or q.name == "Landing" or q.name == "TopPlatform"
	end

	local function over(a: Waterfront.Part, b: Waterfront.Part): boolean
		return math.abs(a.cx - b.cx) < (a.sx + b.sx) / 2 - SLACK and math.abs(a.cz - b.cz) < (a.sz + b.sz) / 2 - SLACK
	end

	it("leaves 7 clear over every step and landing: no box of the same piece starts less than 7 above it", function()
		for _, a in Waterfront.PARTS do
			if walked(a) then
				local surface = a.cy + a.sy / 2
				for _, b in Waterfront.PARTS do
					local bottom = b.cy - b.sy / 2
					if b ~= a and b.piece == a.piece and b.solid and over(a, b) then
						if bottom > surface + EPS and bottom < surface + HEADROOM - EPS then
							error(
								`{a.piece} {a.name} at ({a.cx}, {surface}, {a.cz}) has {b.name} {bottom - surface} over it`
							)
						end
					end
				end
			end
		end
	end)

	it("runs no post up through a step", function()
		for _, a in Waterfront.PARTS do
			if a.name == "Step" then
				local surface = a.cy + a.sy / 2
				for _, b in Waterfront.PARTS do
					local bottom, roof = b.cy - b.sy / 2, b.cy + b.sy / 2
					if b ~= a and b.piece == a.piece and b.solid and over(a, b) then
						if bottom < surface - EPS and roof > surface + EPS then
							error(`{b.name} at ({b.cx}, {b.cz}) stands in the {a.piece} step at ({a.cx}, {a.cz})`)
						end
					end
				end
			end
		end
	end)
end)

describe("Waterfront by site", function()
	-- Each water site is a lot: the server builds a site's pieces only once it is bought.
	local WATER = { "waterfront_dock", "high_dive", "water_blob", "waterslide" }

	it("keys every piece by one of the four water sites, and each has pieces", function()
		local known: { [string]: boolean } = {}
		for _, id in WATER do
			known[id] = true
		end
		for _, s in Sites.all() do
			if s.water then
				expect(`{s.id} {known[s.id] == true}`).toBe(`{s.id} true`)
			end
		end
		local total = 0
		for _, id in WATER do
			local own = Waterfront.partsOf(id)
			expect(#own > 0).toBe(true)
			for _, q in own do
				expect(q.site).toBe(id)
			end
			total += #own
		end
		expect(total).toBe(#Waterfront.PARTS)
		for _, q in Waterfront.PARTS do
			expect(known[q.site] == true).toBe(true)
		end
		for _, f in Waterfront.FLIGHTS do
			expect(known[f.site] == true).toBe(true)
		end
		expect(#Waterfront.partsOf("camp_office")).toBe(0)
	end)

	it("lands the dock's gangway and the waterslide's foot on dry shore, and the swim-up sites nowhere", function()
		local dock = Waterfront.landing("waterfront_dock")
		assert(dock, "the dock has no landing")
		-- The gangway runs out from the dock trail's end at (-44, -55).
		expect(`{dock.x},{dock.z}`).toBe("-44,-55")
		local slide = Waterfront.landing("waterslide")
		assert(slide, "the waterslide has no landing")
		expect(Heightmap.water(slide.x, slide.z)).toBe(nil)
		local onFoot = false
		for _, q in Waterfront.partsOf("waterslide") do
			local top = q.cy + q.sy / 2
			local onIt = math.abs(slide.x - q.cx) <= q.sx / 2 + EPS and math.abs(slide.z - q.cz) <= q.sz / 2 + EPS
			if q.deck and onIt and math.abs(top - Heightmap.height(slide.x, slide.z)) < 2 then
				onFoot = true
			end
		end
		expect(onFoot).toBe(true)
		expect(Waterfront.landing("high_dive")).toBe(nil)
		expect(Waterfront.landing("water_blob")).toBe(nil)
	end)
end)
