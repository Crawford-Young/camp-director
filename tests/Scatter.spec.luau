--!strict
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local SEED = 12345

describe("Scatter.points", function()
	it("returns at most count and at least 80% of 300", function()
		local pts = Scatter.points(SEED, 300)
		expect(#pts <= 300).toBe(true)
		expect(#pts >= 240).toBe(true)
		expect(#Scatter.points(SEED, 50) <= 50).toBe(true)
		expect(#Scatter.points(SEED, 0)).toBe(0)
	end)

	it("is deterministic per seed", function()
		local a = Scatter.points(SEED, 120)
		local b = Scatter.points(SEED, 120)
		expect(#a).toBe(#b)
		for i = 1, #a do
			expect(a[i].x).toBe(b[i].x)
			expect(a[i].z).toBe(b[i].z)
			expect(a[i].kind).toBe(b[i].kind)
			expect(a[i].scale).toBe(b[i].scale)
			expect(a[i].yaw).toBe(b[i].yaw)
		end
	end)

	it("differs between seeds", function()
		local a = Scatter.points(1, 100)
		local b = Scatter.points(2, 100)
		local same = 0
		for i = 1, math.min(#a, #b) do
			if a[i].x == b[i].x and a[i].z == b[i].z then
				same += 1
			end
		end
		expect(same < 10).toBe(true)
	end)

	it("stays inside the map extent", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(math.abs(p.x) <= Heightmap.HALF_EXTENT - 10).toBe(true)
			expect(math.abs(p.z) <= Heightmap.HALF_EXTENT - 10).toBe(true)
		end
	end)

	it("never sits in or at the water", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(Heightmap.height(p.x, p.z, Heightmap.SEED) > Heightmap.WATER_LEVEL + 3).toBe(true)
		end
	end)

	it("keeps clear of the camp bench", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(math.sqrt(p.x * p.x + p.z * p.z) >= Heightmap.BENCH_RADIUS + 5).toBe(true)
		end
	end)

	it("keeps 20 studs clear of every site", function()
		local sites = Sites.all()
		for _, p in Scatter.points(SEED, 300) do
			for _, s in sites do
				if math.sqrt((p.x - s.x) ^ 2 + (p.z - s.z) ^ 2) < 20 then
					error(`point ({p.x}, {p.z}) is within 20 of {s.id}`)
				end
			end
		end
	end)

	it("uses rocks in the rock and snow bands, and trees or rocks elsewhere", function()
		local trees = 0
		for _, p in Scatter.points(SEED, 300) do
			expect(p.kind == "tree" or p.kind == "rock").toBe(true)
			if Heightmap.height(p.x, p.z, Heightmap.SEED) > 85 then
				expect(p.kind).toBe("rock")
			end
			if p.kind == "tree" then
				trees += 1
			end
		end
		expect(trees > 0).toBe(true)
	end)

	it("keeps scale in [0.8, 1.4] and yaw in [0, 2*pi)", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(p.scale >= 0.8 and p.scale <= 1.4).toBe(true)
			expect(p.yaw >= 0 and p.yaw < 2 * math.pi).toBe(true)
		end
	end)
end)
