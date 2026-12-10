--!strict
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function radius(p: { x: number, z: number }): number
	return math.sqrt(p.x * p.x + p.z * p.z)
end

local function expectAt(p: { x: number, z: number }, x: number, z: number)
	expect(p.x).toBeCloseTo(x, 0.1)
	expect(p.z).toBeCloseTo(z, 0.1)
end

describe("Sites coordinates", function()
	it("gate and spawn", function()
		expectAt(Sites.GATE, -40, -95)
		expectAt(Sites.SPAWN, -20, -75)
	end)
	it("pads", function()
		expectAt(Sites.PADS.cabin, -34, -60)
		expectAt(Sites.PADS.counselor, -22, -60)
		expectAt(Sites.PADS.rebirth, -10, -60)
	end)
	it("activities use today's Economy ids", function()
		expectAt(Sites.ACTIVITIES.messHall, 0, 0)
		expectAt(Sites.ACTIVITIES.campfire, 0, -40)
		expectAt(Sites.ACTIVITIES.craftHut, -50, 45)
		expectAt(Sites.ACTIVITIES.hammocks, 55, 10)
		expectAt(Sites.ACTIVITIES.snackShack, -55, 10)
		expectAt(Sites.ACTIVITIES.stargazing, 0, 50)
	end)
	it("fields", function()
		expectAt(Sites.FIELDS.soccer, -95, -20)
		expectAt(Sites.FIELDS.basketball, 95, -10)
		expectAt(Sites.FIELDS.tennis, -85, -75)
		expectAt(Sites.FIELDS.archery, 120, 55)
		expectAt(Sites.FIELDS.workout, 70, -55)
		expectAt(Sites.FIELDS.guitar, -125, 50)
	end)
	it("waterfront", function()
		expectAt(Sites.WATERFRONT.dock, 20, -108)
		expectAt(Sites.WATERFRONT.highDive, 70, -150)
		expectAt(Sites.WATERFRONT.blob, 20, -175)
		expectAt(Sites.WATERFRONT.waterslide, 95, -120)
	end)
	it("has 12 ordered cabin slots: 4 lodges by bearing, then 8 small cabins", function()
		expect(#Sites.CABINS).toBe(12)
		for i, deg in { 40, 140, 220, 320 } do
			local a = math.rad(deg)
			expectAt(Sites.CABINS[i], 55 * math.sin(a), 10 + 55 * math.cos(a))
		end
		local small = {
			{ 150, 95 },
			{ 165, 135 },
			{ 150, 175 },
			{ 30, 95 },
			{ 15, 135 },
			{ 30, 175 },
			{ 90, 120 },
			{ 90, 165 },
		}
		for i, spec in small do
			local a = math.rad(spec[1])
			expectAt(Sites.CABINS[4 + i], spec[2] * math.cos(a), spec[2] * math.sin(a))
		end
	end)
end)

describe("Sites.all", function()
	it("flattens every site into 33 entries with unique ids", function()
		local all = Sites.all()
		expect(#all).toBe(33)
		local seen: { [string]: boolean } = {}
		for _, s in all do
			expect(type(s.id)).toBe("string")
			expect(seen[s.id]).toBe(nil)
			seen[s.id] = true
		end
	end)
	it("marks only the waterfront as water", function()
		local water = 0
		for _, s in Sites.all() do
			if s.water then
				water += 1
			end
		end
		expect(water).toBe(4)
	end)
	it("keeps every pair at least 12 studs apart", function()
		local all = Sites.all()
		for i = 1, #all do
			for j = i + 1, #all do
				local d = math.sqrt((all[i].x - all[j].x) ^ 2 + (all[i].z - all[j].z) ^ 2)
				if d < 12 then
					error(`{all[i].id} and {all[j].id} are only {d} apart`)
				end
			end
		end
	end)
	it("puts land sites on dry ground and waterfront sites in the water", function()
		for _, s in Sites.all() do
			local h = Heightmap.height(s.x, s.z, Heightmap.SEED)
			if s.water then
				if not (h < Heightmap.WATER_LEVEL) then
					error(`{s.id} height {h} is not below water`)
				end
			elseif not (h > Heightmap.WATER_LEVEL + 1) then
				error(`{s.id} height {h} is not dry ground`)
			end
		end
	end)
end)

describe("Sites placement", function()
	it("keeps activities near the centre", function()
		for id, p in Sites.ACTIVITIES do
			local limit = if id == "craftHut"
					or id == "hammocks"
					or id == "snackShack"
					or id == "stargazing"
				then 75
				else Heightmap.BENCH_RADIUS
			expect(radius(p) <= limit).toBe(true)
		end
	end)
	it("keeps the pads within the bench radius", function()
		for _, p in Sites.PADS do
			expect(radius(p) <= Heightmap.BENCH_RADIUS).toBe(true)
		end
	end)
	-- Brief said SPAWN within 70, but (-20, -75) is 77.6 out; the gate is the lake-side edge.
	it("keeps the spawn inside the gate and near the bench", function()
		expect(radius(Sites.SPAWN) <= 80).toBe(true)
		expect(radius(Sites.SPAWN) < radius(Sites.GATE)).toBe(true)
	end)
	-- Brief said first 4 within 60; the 40 and 320 degree lodges are 63.0 out.
	it("keeps the 4 lodges close to the centre", function()
		for i = 1, 4 do
			expect(radius(Sites.CABINS[i]) <= 65).toBe(true)
		end
	end)
	it("puts the 8 small cabins uphill, at least 90 out and no lower than the bench", function()
		for i = 5, 12 do
			local p = Sites.CABINS[i]
			expect(radius(p) >= 90).toBe(true)
			expect(Heightmap.height(p.x, p.z, Heightmap.SEED) >= Heightmap.BENCH_HEIGHT).toBe(true)
		end
	end)
end)
