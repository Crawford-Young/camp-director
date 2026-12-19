--!strict
local Harness = require("./harness")
local Rating = require("../src/shared/Rating")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function inputs(happiness: number, present: number, missing: number, owned: number, total: number)
	return {
		happiness = happiness,
		present = present,
		missing = missing,
		activitiesOwned = owned,
		activitiesTotal = total,
	}
end

describe("Rating constants", function()
	it("exposes the tuned values", function()
		expect(Rating.MAX).toBe(5)
		expect(Rating.ARRIVAL_BASE).toBe(20)
		expect(Rating.ARRIVAL_PER_STAR).toBe(0.6)
		expect(Rating.MISSING_PENALTY).toBe(1)
	end)
end)

describe("Rating.stars", function()
	it("is 5 for happy campers and every activity owned", function()
		-- 1 * 3 + 6/6 * 2 - 0 = 5
		expect(Rating.stars(inputs(1, 5, 0, 6, 6))).toBeCloseTo(5)
	end)
	it("blends happiness and activities", function()
		-- 0.5 * 3 + 3/6 * 2 - 0 = 2.5
		expect(Rating.stars(inputs(0.5, 5, 0, 3, 6))).toBeCloseTo(2.5)
	end)
	it("subtracts a penalty per missing camper", function()
		-- 1 * 3 + 0 - 2 * 1 = 1
		expect(Rating.stars(inputs(1, 5, 2, 0, 6))).toBeCloseTo(1)
	end)
	it("clamps at 0", function()
		-- 0 + 0 - 3 = -3 -> 0
		expect(Rating.stars(inputs(0, 5, 3, 0, 6))).toBeCloseTo(0)
	end)
	it("treats an empty camp as fully happy", function()
		-- present 0 -> h = 1: 3 + 0 - 0 = 3, whatever the happiness input
		expect(Rating.stars(inputs(0, 0, 0, 0, 6))).toBeCloseTo(3)
	end)
	it("gives no activity bonus when the catalog is empty", function()
		-- 1 * 3 + 0 = 3
		expect(Rating.stars(inputs(1, 5, 0, 0, 0))).toBeCloseTo(3)
	end)
	it("subtracts an optional penalty (Fights.penalty) before clamping", function()
		local function penalized(base: Rating.Inputs, penalty: number?): Rating.Inputs
			local out = table.clone(base)
			out.penalty = penalty
			return out
		end
		-- 1 * 3 + 6/6 * 2 - 0 - 0.5 = 4.5
		expect(Rating.stars(penalized(inputs(1, 5, 0, 6, 6), 0.5))).toBeCloseTo(4.5)
		-- 0 + 0 - 0 - 1 = -1 -> 0
		expect(Rating.stars(penalized(inputs(0, 5, 0, 0, 6), 1))).toBeCloseTo(0)
		-- no penalty: unchanged
		expect(Rating.stars(penalized(inputs(1, 5, 0, 6, 6), nil))).toBeCloseTo(5)
	end)
	it("rejects a negative penalty", function()
		local bad = inputs(1, 5, 0, 6, 6) :: Rating.Inputs
		bad.penalty = -0.5
		expect(function()
			Rating.stars(bad)
		end).toThrow("penalty must be >= 0")
	end)
	it("rejects happiness outside 0..1", function()
		expect(function()
			Rating.stars(inputs(1.5, 5, 0, 0, 6))
		end).toThrow("happiness must be between 0 and 1")
		expect(function()
			Rating.stars(inputs(-0.1, 5, 0, 0, 6))
		end).toThrow("happiness must be between 0 and 1")
	end)
end)

describe("Rating.halfStars", function()
	it("rounds to the nearest half star", function()
		-- 2.74 * 2 + 0.5 = 5.98 -> 5 -> 2.5
		expect(Rating.halfStars(2.74)).toBeCloseTo(2.5)
		-- 2.75 * 2 + 0.5 = 6 -> 3
		expect(Rating.halfStars(2.75)).toBeCloseTo(3)
		-- 2.25 * 2 + 0.5 = 5 -> 2.5
		expect(Rating.halfStars(2.25)).toBeCloseTo(2.5)
		-- 2.24 * 2 + 0.5 = 4.98 -> 4 -> 2
		expect(Rating.halfStars(2.24)).toBeCloseTo(2)
	end)
	it("keeps the ends", function()
		expect(Rating.halfStars(0)).toBeCloseTo(0)
		expect(Rating.halfStars(5)).toBeCloseTo(5)
	end)
end)

describe("Rating.arrivalInterval", function()
	it("is 20 seconds at 0 stars and 5 at 5 stars", function()
		expect(Rating.arrivalInterval(0)).toBeCloseTo(20)
		-- 20 / (1 + 0.6 * 5) = 5
		expect(Rating.arrivalInterval(5)).toBeCloseTo(5)
	end)
	it("shrinks with stars", function()
		-- 20 / 1.6 = 12.5
		expect(Rating.arrivalInterval(1)).toBeCloseTo(12.5)
	end)
	it("rejects stars outside 0..5", function()
		expect(function()
			Rating.arrivalInterval(-1)
		end).toThrow("stars")
		expect(function()
			Rating.arrivalInterval(5.5)
		end).toThrow("stars")
	end)
end)
