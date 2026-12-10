--!strict
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local SEEDS = { Heightmap.SEED, 1, 2, 3 }

describe("Heightmap constants", function()
	it("exposes the camp constants", function()
		expect(Heightmap.BENCH_HEIGHT).toBe(20)
		expect(Heightmap.BENCH_RADIUS).toBe(70)
		expect(Heightmap.WATER_LEVEL).toBe(14)
		expect(Heightmap.LAKE_BED).toBe(3)
		expect(Heightmap.LAKE_X).toBe(40)
		expect(Heightmap.LAKE_Z).toBe(-175)
		expect(Heightmap.HALF_EXTENT).toBe(300)
		expect(Heightmap.GRID).toBe(4)
		expect(Heightmap.SEED % 1).toBe(0)
	end)
end)

describe("Heightmap.noise", function()
	it("is deterministic", function()
		expect(Heightmap.noise(1.37, -2.91, 5)).toBe(Heightmap.noise(1.37, -2.91, 5))
	end)
	it("stays within [-1, 1] on a sample grid", function()
		for i = -20, 20 do
			for j = -20, 20 do
				local n = Heightmap.noise(i * 0.73 + 0.11, j * 0.61 - 0.29, Heightmap.SEED)
				expect(n >= -1 and n <= 1).toBe(true)
			end
		end
	end)
	it("is continuous", function()
		for i = -15, 15 do
			for j = -15, 15 do
				local x, z = i * 0.83 + 0.2, j * 0.77 - 0.3
				local a = Heightmap.noise(x, z, 7)
				local b = Heightmap.noise(x + 0.01, z, 7)
				local c = Heightmap.noise(x, z + 0.01, 7)
				expect(math.abs(a - b) <= 0.1).toBe(true)
				expect(math.abs(a - c) <= 0.1).toBe(true)
			end
		end
	end)
	it("varies (not constant) across the plane", function()
		local lo, hi = math.huge, -math.huge
		for i = -20, 20 do
			for j = -20, 20 do
				local n = Heightmap.noise(i * 0.73 + 0.11, j * 0.61 - 0.29, 9)
				lo, hi = math.min(lo, n), math.max(hi, n)
			end
		end
		expect(hi - lo > 0.5).toBe(true)
	end)
	it("differs between seeds", function()
		local differs = 0
		for i = 1, 30 do
			local x, z = i * 0.91 + 0.13, i * 0.57 + 0.41
			if Heightmap.noise(x, z, 1) ~= Heightmap.noise(x, z, 2) then
				differs += 1
			end
		end
		expect(differs > 20).toBe(true)
	end)
end)

describe("Heightmap.height", function()
	it("is deterministic", function()
		expect(Heightmap.height(123.4, -56.7)).toBe(Heightmap.height(123.4, -56.7))
		expect(Heightmap.height(123.4, -56.7)).toBe(Heightmap.height(123.4, -56.7, Heightmap.SEED))
	end)

	it("centre bench is flat: exact within 60, within 0.5 to the bench radius", function()
		for deg = 0, 355, 15 do
			local a = math.rad(deg)
			for _, r in { 0, 10, 30, 45, 60 } do
				expect(Heightmap.height(r * math.cos(a), r * math.sin(a))).toBe(Heightmap.BENCH_HEIGHT)
			end
			for _, r in { 62, 66, 70 } do
				local h = Heightmap.height(r * math.cos(a), r * math.sin(a))
				expect(math.abs(h - Heightmap.BENCH_HEIGHT) <= 0.5).toBe(true)
			end
		end
	end)

	it("lake bed is exactly LAKE_BED within 60 of the lake centre", function()
		for deg = 0, 355, 30 do
			local a = math.rad(deg)
			for _, d in { 0, 20, 40, 60 } do
				local h = Heightmap.height(Heightmap.LAKE_X + d * math.cos(a), Heightmap.LAKE_Z + d * math.sin(a))
				expect(h).toBeCloseTo(Heightmap.LAKE_BED, 1e-9)
			end
		end
	end)

	it("lake is below the water level within 55 of the lake centre", function()
		for deg = 0, 355, 15 do
			local a = math.rad(deg)
			for _, d in { 0, 25, 45, 55 } do
				local h = Heightmap.height(Heightmap.LAKE_X + d * math.cos(a), Heightmap.LAKE_Z + d * math.sin(a))
				expect(h < Heightmap.WATER_LEVEL).toBe(true)
			end
		end
	end)

	it("rim is above the bench: ring r = 280 exceeds 60 for every seed", function()
		for _, seed in SEEDS do
			for deg = 0, 355, 5 do
				local a = math.rad(deg)
				expect(Heightmap.height(280 * math.cos(a), 280 * math.sin(a), seed) > 60).toBe(true)
			end
		end
	end)

	it("rises from the bench to the rim", function()
		expect(Heightmap.height(0, 280) > Heightmap.height(0, 150)).toBe(true)
	end)

	it("is seed-sensitive off the bench", function()
		local differs = 0
		for i = 1, 20 do
			local x, z = 150.3 + i * 7.13, 120.7 - i * 3.91
			if Heightmap.height(x, z, 1) ~= Heightmap.height(x, z, 2) then
				differs += 1
			end
		end
		expect(differs > 10).toBe(true)
	end)

	it("is continuous along sample lines", function()
		for z = -300, 300, 25 do
			for x = -300, 299, 7 do
				local a = Heightmap.height(x, z)
				local b = Heightmap.height(x + 1, z)
				expect(math.abs(a - b) <= 5).toBe(true)
			end
		end
		for x = -300, 300, 25 do
			for z = -300, 299, 7 do
				expect(math.abs(Heightmap.height(x, z) - Heightmap.height(x, z + 1)) <= 5).toBe(true)
			end
		end
	end)
end)

describe("Heightmap.material", function()
	it("snow above 135", function()
		expect(Heightmap.material(136)).toBe("Snow")
	end)
	it("rock above 85 up to 135", function()
		expect(Heightmap.material(135)).toBe("Rock")
		expect(Heightmap.material(86)).toBe("Rock")
	end)
	it("leafy grass above 45 up to 85", function()
		expect(Heightmap.material(85)).toBe("LeafyGrass")
		expect(Heightmap.material(46)).toBe("LeafyGrass")
	end)
	it("grass from 17 up to 45", function()
		expect(Heightmap.material(45)).toBe("Grass")
		expect(Heightmap.material(20)).toBe("Grass")
		expect(Heightmap.material(17)).toBe("Grass")
	end)
	it("sand below 17", function()
		expect(Heightmap.material(16.9)).toBe("Sand")
		expect(Heightmap.material(3)).toBe("Sand")
	end)
end)
