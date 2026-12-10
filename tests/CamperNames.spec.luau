--!strict
local Harness = require("./harness")
local CamperNames = require("../src/shared/CamperNames")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

describe("CamperNames.pick", function()
	local pool = { "Ava", "Ben", "Cleo" }
	it("picks by roll among free names", function()
		expect(CamperNames.pick(pool, {}, 0)).toBe("Ava")
		expect(CamperNames.pick(pool, {}, 0.99)).toBe("Cleo")
	end)
	it("never picks a name in use", function()
		-- free = { "Ben" } whatever the roll
		local inUse = { Ava = true, Cleo = true }
		expect(CamperNames.pick(pool, inUse, 0)).toBe("Ben")
		expect(CamperNames.pick(pool, inUse, 0.99)).toBe("Ben")
	end)
	it("numbers the rolled name once every name is taken", function()
		local inUse = { Ava = true, Ben = true, Cleo = true }
		-- roll 0.5 -> pool[2] = "Ben"
		expect(CamperNames.pick(pool, inUse, 0.5)).toBe("Ben 2")
		inUse["Ben 2"] = true
		expect(CamperNames.pick(pool, inUse, 0.5)).toBe("Ben 3")
	end)
	it("has a non-empty default pool without duplicates", function()
		local seen = {}
		for _, name in CamperNames.POOL do
			assert(not seen[name], `duplicate {name}`)
			seen[name] = true
		end
		assert(#CamperNames.POOL >= 20, "pool too small")
	end)
	it("rejects an empty pool and a bad roll", function()
		expect(function()
			CamperNames.pick({}, {}, 0)
		end).toThrow("pool must not be empty")
		expect(function()
			CamperNames.pick(pool, {}, 1)
		end).toThrow("roll must be in [0, 1)")
	end)
end)
