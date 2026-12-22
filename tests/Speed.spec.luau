--!strict
local Harness = require("./harness")
local Speed = require("../src/shared/Speed")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = Speed.DEFAULT

-- The default prices and bonuses with some changed.
local function with(changes: { [string]: number }): Speed.Config
	local copy: any = table.clone(config)
	for key, value in changes do
		copy[key] = value
	end
	return copy
end

describe("Speed.walkSpeed", function()
	it("is Roblox's normal speed with neither", function()
		expect(Speed.walkSpeed(config, false, false)).toBe(16)
	end)
	it("is 25% faster with the shoes", function()
		expect(Speed.walkSpeed(config, false, true)).toBeCloseTo(20)
	end)
	it("is 60% faster with the pass", function()
		expect(Speed.walkSpeed(config, true, false)).toBeCloseTo(25.6)
	end)
	it("is no faster with both than with the pass alone", function()
		expect(Speed.walkSpeed(config, true, true)).toBe(Speed.walkSpeed(config, true, false))
	end)
	it("never goes past the pass, even with shoes that promise more", function()
		local odd = with({ shoesBonus = 0.9 })
		expect(Speed.walkSpeed(odd, false, true)).toBe(Speed.walkSpeed(odd, true, false))
		expect(Speed.walkSpeed(odd, true, true)).toBe(Speed.walkSpeed(odd, true, false))
	end)
	it("scales the config's own walking speed", function()
		expect(Speed.walkSpeed(with({ baseWalkSpeed = 10 }), true, false)).toBeCloseTo(16)
	end)
end)

describe("Speed.canBuyShoes", function()
	it("sells them at exactly the price", function()
		local ok, reason = Speed.canBuyShoes(config, config.shoesCost, false, false)
		expect(ok).toBe(true)
		expect(reason).toBe(nil)
	end)
	it("refuses with too little cash", function()
		local ok, reason = Speed.canBuyShoes(config, config.shoesCost - 1, false, false)
		expect(ok).toBe(false)
		expect(reason).toBe("cash")
	end)
	it("refuses a second pair, whatever the cash", function()
		local ok, reason = Speed.canBuyShoes(config, 0, false, true)
		expect(ok).toBe(false)
		expect(reason).toBe("owned")
	end)
	it("refuses a pass owner, whom the shoes would not make faster", function()
		local ok, reason = Speed.canBuyShoes(config, config.shoesCost, true, false)
		expect(ok).toBe(false)
		expect(reason).toBe("pass")
	end)
	it("says owned before pass to a player with both", function()
		local _, reason = Speed.canBuyShoes(config, config.shoesCost, true, true)
		expect(reason).toBe("owned")
	end)
end)
