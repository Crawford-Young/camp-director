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
