--!strict
local Harness = require("./harness")
local WorldArt = require("../src/shared/WorldArt")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function expectPositiveIntegers(list: { number })
	for _, id in list do
		expect(id > 0 and id % 1 == 0).toBe(true)
	end
end

describe("WorldArt.STYLE_PROMPT", function()
	it("is a non-empty string describing one style", function()
		expect(type(WorldArt.STYLE_PROMPT)).toBe("string")
		expect(#WorldArt.STYLE_PROMPT > 0).toBe(true)
		expect(string.find(string.lower(WorldArt.STYLE_PROMPT), "low-poly", 1, true) ~= nil).toBe(true)
	end)
end)

describe("WorldArt.prompt", function()
	it("contains the subject and the style prompt", function()
		local p = WorldArt.prompt("mossy boulder")
		expect(string.find(p, "mossy boulder", 1, true) ~= nil).toBe(true)
		expect(string.find(p, WorldArt.STYLE_PROMPT, 1, true) ~= nil).toBe(true)
	end)
end)

describe("WorldArt asset ids", function()
	it("TREES and ROCKS are arrays of positive integers", function()
		expect(type(WorldArt.TREES)).toBe("table")
		expect(type(WorldArt.ROCKS)).toBe("table")
		expectPositiveIntegers(WorldArt.TREES)
		expectPositiveIntegers(WorldArt.ROCKS)
	end)
	it("SUBJECTS names tree and rock subjects to generate", function()
		expect(#WorldArt.SUBJECTS.trees > 0).toBe(true)
		expect(#WorldArt.SUBJECTS.rocks > 0).toBe(true)
		for _, s in WorldArt.SUBJECTS.trees do
			expect(type(s)).toBe("string")
		end
		for _, s in WorldArt.SUBJECTS.rocks do
			expect(type(s)).toBe("string")
		end
	end)
end)

describe("WorldArt furniture meshes", function()
	local Scale = require("../src/shared/Scale")

	it("names a picnic table and a double bunk with their subjects and as-generated sizes", function()
		for _, key in { "picnicTable", "bunk" } do
			local id = WorldArt.FURNITURE[key]
			expect(id > 0 and id % 1 == 0).toBe(true)
			expect(type(WorldArt.SUBJECTS.furniture[key])).toBe("string")
			expect(WorldArt.GENERATED_SIZE[key].y > 0).toBe(true)
		end
		expect(WorldArt.FURNITURE.picnicTable).toBe(101554328321403)
		expect(WorldArt.FURNITURE.bunk).toBe(120296142314589)
	end)

	it("matches the picnic table as generated and the bunk scaled up to Scale.BUNK", function()
		local t, g = Scale.PICNIC_TABLE, WorldArt.GENERATED_SIZE.picnicTable
		expect(g.x).toBe(t.length)
		expect(g.y).toBe(t.height)
		expect(g.z).toBe(t.depth)
		local b = WorldArt.GENERATED_SIZE.bunk
		local k = Scale.BUNK.depth / b.x -- its long side
		expect(math.abs(b.z * k - Scale.BUNK.width) < 0.1).toBe(true)
		expect(math.abs(b.y * k - Scale.BUNK.height) < 0.1).toBe(true)
	end)
end)

describe("WorldArt vehicle and waterfront meshes", function()
	it("defines arrivalCar and waterBlob with positive mesh/texture ids and dimensions", function()
		local car = WorldArt.VEHICLES.arrivalCar
		expect(car.meshId > 0 and car.meshId % 1 == 0).toBe(true)
		expect(car.textureId > 0 and car.textureId % 1 == 0).toBe(true)
		expect(car.size.x > 0 and car.size.y > 0 and car.size.z > 0).toBe(true)
		expect(car.scale > 0).toBe(true)
		expect(type(WorldArt.SUBJECTS.vehicles.arrivalCar)).toBe("string")

		local blob = WorldArt.WATERFRONT.waterBlob
		expect(blob.meshId > 0 and blob.meshId % 1 == 0).toBe(true)
		expect(blob.textureId > 0 and blob.textureId % 1 == 0).toBe(true)
		expect(blob.size.x > 0 and blob.size.y > 0 and blob.size.z > 0).toBe(true)
		expect(blob.scale > 0).toBe(true)
		expect(type(WorldArt.SUBJECTS.waterfront.waterBlob)).toBe("string")
	end)
end)

describe("WorldArt.RIVER_BOULDER", function()
	it("names a mesh, a texture and an as-generated size", function()
		local boulder = WorldArt.RIVER_BOULDER
		expectPositiveIntegers({ boulder.meshId, boulder.textureId })
		expect(boulder.size.x > 0 and boulder.size.y > 0 and boulder.size.z > 0).toBe(true)
	end)
end)

describe("WorldArt.NATURE", function()
	it("names at least two trees and a boulder, each a mesh, a texture, a size and a scale", function()
		expect(#WorldArt.NATURE.trees >= 2).toBe(true)
		expect(#WorldArt.NATURE.rocks >= 1).toBe(true)
		for _, list in { WorldArt.NATURE.trees, WorldArt.NATURE.rocks } do
			for _, art in list do
				expectPositiveIntegers({ art.meshId, art.textureId })
				expect(art.size.x > 0 and art.size.y > 0 and art.size.z > 0 and art.scale > 0).toBe(true)
			end
		end
	end)

	it("gives a tree a trunk well inside its branches", function()
		for _, art in WorldArt.NATURE.trees do
			local radius = WorldArt.TRUNK.radius * math.max(art.size.x, art.size.z) * art.scale
			expect(radius >= 0.75 and radius <= 1.5).toBe(true)
			expect(WorldArt.TRUNK.height > 0 and WorldArt.TRUNK.height < 1).toBe(true)
		end
	end)
end)
