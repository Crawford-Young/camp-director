--!strict
local CamperNames = require("../src/shared/CamperNames")
local Harness = require("./harness")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local NAMES = { "Ava", "Ben", "Cleo" }

describe("CamperNames.pick", function()
	it("picks from the unused names by roll", function()
		local used = { Ava = true }
		expect(CamperNames.pick(NAMES, used, 0)).toBe("Ben")
		expect(CamperNames.pick(NAMES, used, 0.99)).toBe("Cleo")
	end)
	it("never returns a used name while one is free", function()
		local used = { Ava = true, Cleo = true }
		for _, roll in { 0, 0.3, 0.5, 0.999 } do
			expect(CamperNames.pick(NAMES, used, roll)).toBe("Ben")
		end
	end)
	it("covers the whole list at the roll bounds when nothing is used", function()
		expect(CamperNames.pick(NAMES, {}, 0)).toBe("Ava")
		expect(CamperNames.pick(NAMES, {}, 0.999999)).toBe("Cleo")
	end)
	it("falls back to a numbered name when every name is taken", function()
		local used = { Ava = true, Ben = true, Cleo = true }
		expect(CamperNames.pick(NAMES, used, 0.5)).toBe("Ben 2")
	end)
	it("takes the next free number when numbered names are also used", function()
		local used = { Ava = true, Ben = true, Cleo = true, ["Ben 2"] = true, ["Ben 3"] = true }
		expect(CamperNames.pick(NAMES, used, 0.5)).toBe("Ben 4")
	end)
	it("rejects an empty name list and an out-of-range roll", function()
		expect(function()
			CamperNames.pick({}, {}, 0)
		end).toThrow("names must not be empty")
		expect(function()
			CamperNames.pick(NAMES, {}, 1)
		end).toThrow("roll must be in [0, 1)")
		expect(function()
			CamperNames.pick(NAMES, {}, -0.1)
		end).toThrow("roll must be in [0, 1)")
	end)
end)
