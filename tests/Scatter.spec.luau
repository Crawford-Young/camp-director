--!strict
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Props = require("../src/shared/Props")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local SEED = 12345

local function halves(s: any): (number, number)
	local w, d = s.w or 0, s.d or 0
	if math.abs(math.sin(s.yaw or 0)) > 0.7 then
		return d / 2, w / 2
	end
	return w / 2, d / 2
end

describe("Scatter.points", function()
	it("returns at most count and at least 80% of 300", function()
		local pts = Scatter.points(SEED, 300)
		expect(#pts <= 300).toBe(true)
		expect(#pts >= 240).toBe(true)
		expect(#Scatter.points(SEED, 50) <= 50).toBe(true)
		expect(#Scatter.points(SEED, 0)).toBe(0)
	end)

	it("is deterministic per seed and differs between seeds", function()
		local a, b = Scatter.points(SEED, 120), Scatter.points(SEED, 120)
		expect(#a).toBe(#b)
		for i = 1, #a do
			expect(a[i].x).toBe(b[i].x)
			expect(a[i].z).toBe(b[i].z)
			expect(a[i].kind).toBe(b[i].kind)
			expect(a[i].scale).toBe(b[i].scale)
			expect(a[i].yaw).toBe(b[i].yaw)
		end
		local c, d = Scatter.points(1, 100), Scatter.points(2, 100)
		local same = 0
		for i = 1, math.min(#c, #d) do
			if c[i].x == d[i].x and c[i].z == d[i].z then
				same += 1
			end
		end
		expect(same < 10).toBe(true)
	end)

	it("stays inside the dataset's world bounds (x +-260, z +-360) with a 10 stud margin", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(math.abs(p.x) <= 250).toBe(true)
			expect(p.z >= -350 and p.z <= 350).toBe(true)
		end
	end)

	it("never sits in water", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(Heightmap.water(p.x, p.z)).toBe(nil)
		end
	end)

	it("keeps 6 studs clear of every flat rectangle", function()
		local flats = Sites.flats()
		for _, p in Scatter.points(SEED, 300) do
			for _, s in flats do
				local hx, hz = halves(s)
				if math.abs(p.x - s.x) < hx + 6 and math.abs(p.z - s.z) < hz + 6 then
					error(`point ({p.x}, {p.z}) is within 6 of {s.id}`)
				end
			end
		end
	end)

	it("keeps clear of every path segment: centreline distance > width / 2 + 4", function()
		for _, p in Scatter.points(SEED, 300) do
			for i, s in Paths.SEGMENTS do
				local d = Paths.pointToSegment(p.x, p.z, s.a, s.b)
				if not (d > s.width / 2 + 4) then
					error(`point ({p.x}, {p.z}) is {d} from segment {i}, width {s.width}`)
				end
			end
		end
	end)

	it("uses trees and rocks, scale in [0.8, 1.4] and yaw in [0, 2*pi)", function()
		local trees = 0
		for _, p in Scatter.points(SEED, 300) do
			expect(p.kind == "tree" or p.kind == "rock").toBe(true)
			expect(p.scale >= 0.8 and p.scale <= 1.4).toBe(true)
			expect(p.yaw >= 0 and p.yaw < 2 * math.pi).toBe(true)
			if p.kind == "tree" then
				trees += 1
			end
		end
		expect(trees > 0).toBe(true)
	end)
end)

describe("Scatter.points over the built camp", function()
	local Waterfront = require("../src/shared/Waterfront")
	local CLEAR = 4
	-- The scatter Scenery places: the world seed and Scatter.COUNT.
	local points = Scatter.points(Heightmap.SEED, Scatter.COUNT)

	local function near(p: Scatter.Point, x: number, z: number, hx: number, hz: number): boolean
		return math.abs(p.x - x) < hx + CLEAR and math.abs(p.z - z) < hz + CLEAR
	end

	it("scatters Scatter.COUNT = 300 points or close to it", function()
		expect(Scatter.COUNT).toBe(300)
		expect(#points >= 240).toBe(true)
	end)

	it("keeps 4 clear of every site pad, buy pads and the spawn included", function()
		for _, p in points do
			for _, s in Sites.all() do
				local hx, hz = Sites.halves(s)
				if near(p, s.x, s.z, hx, hz) then
					error(`point ({p.x}, {p.z}) is within 4 of the {s.id} pad`)
				end
			end
		end
	end)

	it("keeps 4 clear of every waterfront part, the canoe rack, the slide tower and its chute included", function()
		for _, p in points do
			for _, q in Waterfront.PARTS do
				if near(p, q.cx, q.cz, q.sx / 2, q.sz / 2) then
					error(`point ({p.x}, {p.z}) is within 4 of {q.site} {q.piece} {q.name}`)
				end
			end
		end
	end)

	it("keeps 4 clear of every prop", function()
		for _, p in points do
			for _, q in Props.all() do
				local hx, hz = Props.halves(q)
				if near(p, q.x, q.z, hx, hz) then
					error(`point ({p.x}, {p.z}) is within 4 of the {q.site} {q.name}`)
				end
			end
		end
	end)

	it("keeps 4 clear of every built path and door stub", function()
		for _, p in points do
			for _, list in { Paths.SEGMENTS, Paths.BUILT } do
				for _, s in list do
					if Paths.pointToSegment(p.x, p.z, s.a, s.b) <= s.width / 2 + CLEAR then
						error(`point ({p.x}, {p.z}) is on or within 4 of a {s.kind}`)
					end
				end
			end
		end
	end)
end)

describe("Scatter.riverBoulders", function()
	local boulders = Scatter.riverBoulders()

	local function over(b: Scatter.Boulder, x: number, z: number, hx: number, hz: number): boolean
		return math.abs(b.x - x) < hx + b.radius and math.abs(b.z - z) < hz + b.radius
	end

	-- Points over a boulder's footprint, one stud apart, out to `past` studs round it.
	local function round(b: Scatter.Boulder, past: number): { { number } }
		local out = {}
		local reach = b.radius + past
		for dx = -reach, reach do
			for dz = -reach, reach do
				if dx * dx + dz * dz <= reach * reach then
					table.insert(out, { b.x + dx, b.z + dz })
				end
			end
		end
		return out
	end

	it("lines the river with boulders", function()
		expect(#boulders >= 15).toBe(true)
	end)

	it("stands each on the bank as drawn: all of it out of the water, top showing, foot not floating", function()
		for _, b in boulders do
			local lowest, highest, wettest = math.huge, -math.huge, -math.huge
			for _, p in round(b, 0) do
				if Heightmap.water(p[1], p[2]) then
					error(`the boulder at {b.x}, {b.z} reaches into the water at {p[1]}, {p[2]}`)
				end
				local ground = Heightmap.drawn(p[1], p[2])
				lowest, highest = math.min(lowest, ground), math.max(highest, ground)
			end
			for _, p in round(b, Heightmap.GRID) do
				wettest = math.max(wettest, Heightmap.water(p[1], p[2]) or -math.huge)
			end
			local top = b.y + b.size.y
			if b.y > lowest then
				error(`the boulder at {b.x}, {b.z} floats {b.y - lowest} over the ground`)
			end
			if top < wettest + 1 or top < highest + 0.5 then
				error(`the boulder at {b.x}, {b.z} tops out at {top}, water {wettest}, ground {highest}`)
			end
		end
	end)

	it("keeps each off the paths, pads and props, clear of the waterfalls and of the other boulders", function()
		for i, b in boulders do
			for _, s in Paths.BUILT do
				expect(Paths.pointToSegment(b.x, b.z, s.a, s.b) > s.width / 2 + b.radius).toBe(true)
			end
			for _, s in Sites.all() do
				local hx, hz = Sites.halves(s)
				expect(over(b, s.x, s.z, hx, hz)).toBe(false)
			end
			for _, q in Props.all() do
				local hx, hz = Props.halves(q)
				expect(over(b, q.x, q.z, hx, hz)).toBe(false)
			end
			for _, f in Heightmap.FALLS do
				for n = 0, 8 do
					local x, _, z = Heightmap.fallPoint(f, n / 8)
					expect(math.sqrt((b.x - x) ^ 2 + (b.z - z) ^ 2) > f.width / 2).toBe(true)
				end
			end
			for j = i + 1, #boulders do
				local o = boulders[j]
				expect(math.sqrt((b.x - o.x) ^ 2 + (b.z - o.z) ^ 2) > b.radius + o.radius).toBe(true)
			end
		end
	end)

	it("keeps the scattered trees and rocks off them", function()
		for _, p in Scatter.points(Heightmap.SEED, Scatter.COUNT) do
			for _, b in boulders do
				expect(math.sqrt((p.x - b.x) ^ 2 + (p.z - b.z) ^ 2) > b.radius).toBe(true)
			end
		end
	end)
end)

describe("Scatter.forestRim", function()
	local Boundary = require("../src/shared/Boundary")

	it("places trees strictly outside the fence, dry, and below snow line", function()
		local pts = Scatter.forestRim(Heightmap.SEED + 7, 120)
		expect(#pts >= 60).toBe(true)
		for _, p in pts do
			expect(p.kind).toBe("tree")
			expect(Boundary.inside(p.x, p.z)).toBe(false)
			expect(Heightmap.water(p.x, p.z)).toBe(nil)
			local h = Heightmap.height(p.x, p.z, Heightmap.SEED)
			expect(h > 18 and h < 128).toBe(true)
		end
	end)
end)
