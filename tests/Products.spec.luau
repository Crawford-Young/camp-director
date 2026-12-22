--!strict
local Harness = require("./harness")
local Products = require("../src/shared/Products")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

describe("Products tables", function()
	it("are frozen and name the expected keys", function()
		expect(table.isfrozen(Products.gamePasses)).toBe(true)
		expect(table.isfrozen(Products.developerProducts)).toBe(true)
		expect(type(Products.gamePasses.cash2x)).toBe("number")
		expect(type(Products.gamePasses.headCounselor)).toBe("number")
		expect(type(Products.developerProducts.cashPack)).toBe("number")
	end)
	it("declares the passes the user has still to create, 0 until then", function()
		local passes = Products.gamePasses
		for _, id in { passes.outfitCampChef, passes.outfitHeadGold, passes.trailRunner } do
			expect(id == 0 or Products.isEnabled(id)).toBe(true)
		end
	end)
	it("gives every pass its own attribute", function()
		local seen: { [string]: boolean } = {}
		local attributes = Products.passAttributes :: { [string]: string }
		for key in Products.gamePasses do
			local attribute = attributes[key]
			expect(type(attribute)).toBe("string")
			expect(seen[attribute]).toBe(nil)
			seen[attribute] = true
		end
		expect(table.isfrozen(Products.passAttributes)).toBe(true)
	end)
	it("sells only the Cash Pack as a product: MarketService pays cash for every product listed here", function()
		for key in Products.developerProducts do
			expect(key).toBe("cashPack")
		end
	end)
end)

describe("Products.canOffer", function()
	it("offers a created pass once Roblox has said it is not owned", function()
		expect(Products.canOffer(5, false)).toBe(true)
	end)
	it("offers nothing owned, not answered yet or not created", function()
		expect(Products.canOffer(5, true)).toBe(false)
		expect(Products.canOffer(5, nil)).toBe(false)
		expect(Products.canOffer(0, false)).toBe(false)
	end)
end)

describe("Products.isEnabled", function()
	it("accepts whole numbers above 0", function()
		expect(Products.isEnabled(1)).toBe(true)
		expect(Products.isEnabled(123456789)).toBe(true)
	end)
	it("rejects 0, negatives, fractions and non-finite numbers", function()
		expect(Products.isEnabled(0)).toBe(false)
		expect(Products.isEnabled(-5)).toBe(false)
		expect(Products.isEnabled(1.5)).toBe(false)
		expect(Products.isEnabled(math.huge)).toBe(false)
		expect(Products.isEnabled(0 / 0)).toBe(false)
	end)
	it("rejects non-numbers", function()
		expect(Products.isEnabled("5" :: any)).toBe(false)
		expect(Products.isEnabled(nil :: any)).toBe(false)
		expect(Products.isEnabled({} :: any)).toBe(false)
	end)
end)

describe("Products.keyOf", function()
	it("reverse-looks-up an id in an injected map", function()
		local map = { cash2x = 5, headCounselor = 7 }
		expect(Products.keyOf(map, 7)).toBe("headCounselor")
		expect(Products.keyOf(map, 5)).toBe("cash2x")
	end)
	it("returns nil for an unknown id", function()
		expect(Products.keyOf({ cash2x = 5 }, 99)).toBe(nil)
	end)
	it("returns nil for 0 even when a key is unset to 0", function()
		expect(Products.keyOf({ cash2x = 0 }, 0)).toBe(nil)
	end)
end)

describe("Products.passKey / productKey", function()
	it("return nil for 0 and unknown ids", function()
		expect(Products.passKey(0)).toBe(nil)
		expect(Products.productKey(0)).toBe(nil)
		expect(Products.passKey(987654321)).toBe(nil)
		expect(Products.productKey(987654321)).toBe(nil)
	end)
end)
