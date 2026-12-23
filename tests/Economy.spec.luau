--!strict
local Harness = require("./harness")
local Economy = require("../src/shared/Economy")
local Scale = require("../src/shared/Scale")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

-- `cabins` cabin slots at their first level.
local function levels(cabins: number): { number }
	return table.create(cabins, 1)
end

describe("Economy.DEFAULT", function()
	it("is frozen so callers cannot retune it at runtime", function()
		expect(table.isfrozen(config)).toBe(true)
		expect(table.isfrozen(config.lodgeBeds)).toBe(true)
		expect(table.isfrozen(config.lodgeUpgradeCosts)).toBe(true)
	end)
	it("holds the tuned values", function()
		expect(config.startingCash).toBe(100)
		expect(config.startingCabins).toBe(1)
		expect(config.maxCabins).toBe(12)
		expect(config.cabinBaseCost).toBe(125)
		expect(config.cabinGrowth).toBe(2)
		expect(config.lodgeBeds).toEqual({ 4, 8, 12, 16 })
		expect(config.lodgeUpgradeCosts).toEqual({ 4_000, 9_000, 22_000 })
		expect(config.cabinBeds).toBe(3)
		expect(config.counselorBaseCost).toBe(1_600)
		expect(config.counselorGrowth).toBe(1.02)
		expect(config.counselorSupervises).toBe(3)
		expect(config.baseFee).toBe(5)
		expect(config.feePerStar).toBe(1)
		expect(config.tuitionPerSecond).toBe(0.47)
		expect(config.tuitionPerStar).toBe(0.2)
		expect(config.rebirthBaseCost).toBe(2_800)
		expect(config.rebirthGrowth).toBe(2.65)
		expect(config.rebirthBonus).toBe(0.8)
		expect(config.cashPackMinutes).toBe(10)
		expect(config.cashPackStars).toBe(3)
		expect(config.cashPackMinimum).toBe(250)
	end)
end)

describe("Economy.ACTIVITIES", function()
	it("is a frozen array of frozen entries", function()
		expect(table.isfrozen(Economy.ACTIVITIES)).toBe(true)
		for _, entry in Economy.ACTIVITIES do
			expect(table.isfrozen(entry)).toBe(true)
		end
	end)
	it("lists the six first activities in order", function()
		local expected = {
			{ "messHall", "Mess Hall", "food", 25 },
			{ "hammocks", "Hammock Grove", "rest", 300 },
			{ "campfire", "Campfire Ring", "fun", 900 },
			{ "craftHut", "Arts & Crafts", "fun", 1_400 },
			{ "snackShack", "Snack Shack", "food", 1_000 },
			{ "stargazing", "Stargazing Deck", "rest", 175_000 },
		}
		expect(#Economy.ACTIVITIES).toBe(15)
		for i, row in expected do
			local entry = Economy.ACTIVITIES[i]
			expect(entry.id).toBe(row[1])
			expect(entry.name).toBe(row[2])
			expect(entry.need).toBe(row[3])
			expect(entry.cost).toBe(row[4])
		end
	end)
	it("sells the fields, courts and waterfront too, named as their signs and priced by the pacing model", function()
		local expected = {
			{ "soccer", "Soccer Pitch", "fun", 4_000 },
			{ "basketball", "Basketball Pavilion", "fun", 4_800 },
			{ "tennis", "Tennis Court", "fun", 8_000 },
			{ "archery", "Archery Range", "fun", 26_000 },
			{ "guitar", "Guitar Clearing", "rest", 40_000 },
			{ "swimDock", "Swim Dock", "fun", 8_000 },
			{ "waterBlob", "Water Blob", "fun", 30_000 },
			{ "highDive", "High Dive", "fun", 34_000 },
			{ "waterslide", "Waterslide", "fun", 74_000 },
		}
		for _, row in expected do
			local entry = Economy.activity(row[1])
			assert(entry, `{row[1]} missing`)
			expect(`{entry.id} {entry.name} {entry.need} {entry.cost}`).toBe(`{row[1]} {row[2]} {row[3]} {row[4]}`)
		end
	end)
	it("prices a later season's activities above an earlier one's", function()
		-- Every activity of a tier costs more than the dearest of the tiers before it.
		local dearest = 0
		for _, t in Seasons.TIERS do
			local cheapest, top = math.huge, 0
			for _, entry in Economy.ACTIVITIES do
				if
					Sites.activitySite(entry.id)
					and Seasons.tierOf(Sites.activitySite(entry.id) :: string) == t.season
				then
					cheapest = math.min(cheapest, entry.cost)
					top = math.max(top, entry.cost)
				end
			end
			expect(`season {t.season}: {cheapest > dearest}`).toBe(`season {t.season}: true`)
			dearest = top
		end
	end)
	it("names every activity as its site's sign reads", function()
		for _, entry in Economy.ACTIVITIES do
			local siteId = Sites.activitySite(entry.id)
			assert(siteId, `{entry.id} has no site`)
			local name: string? = nil
			for _, s in Sites.all() do
				if s.id == siteId then
					name = s.name
				end
			end
			expect(`{entry.id}: {entry.name}`).toBe(`{entry.id}: {name}`)
		end
	end)
end)

describe("Economy.activity", function()
	it("finds an activity by id", function()
		local found = Economy.activity("craftHut")
		assert(found ~= nil, "craftHut missing")
		expect(found.name).toBe("Arts & Crafts")
		expect(found.cost).toBe(1_400)
	end)
	it("returns nil for an unknown id", function()
		expect(Economy.activity("waterPark")).toBe(nil)
	end)
end)

describe("Economy.cabinCost", function()
	it("costs the base price for the 2nd cabin", function()
		expect(Economy.cabinCost(config, 1)).toBe(125)
	end)
	it("grows by cabinGrowth per cabin owned, rounded down", function()
		-- 125 * 2^1 = 250
		expect(Economy.cabinCost(config, 2)).toBe(250)
		-- 125 * 2^2 = 500
		expect(Economy.cabinCost(config, 3)).toBe(500)
		-- the 12th cabin: 125 * 2^10 = 128000
		expect(Economy.cabinCost(config, 11)).toBe(128_000)
	end)
	it("rejects fewer than startingCabins and fractional cabins", function()
		expect(function()
			Economy.cabinCost(config, 0)
		end).toThrow("cabins must be a whole number")
		expect(function()
			Economy.cabinCost(config, 1.5)
		end).toThrow("cabins must be a whole number")
	end)
end)

describe("Economy.counselorCost", function()
	it("costs the base price for the first hire", function()
		expect(Economy.counselorCost(config, 0, 0)).toBe(1_600)
	end)
	it("grows by counselorGrowth per hire, rounded down", function()
		-- 1600 * 1.02 = 1632
		expect(Economy.counselorCost(config, 1, 0)).toBe(1_632)
		-- 1600 * 1.02^2 = 1664.64
		expect(Economy.counselorCost(config, 2, 0)).toBe(1_664)
	end)
	it("pays staff, rehired every season, in step with the camp: its open cabins and season bonus", function()
		local cfg = table.clone(config) :: any
		cfg.counselorBaseCost = 100
		cfg.counselorGrowth = 1.5
		cfg.rebirthBonus = 0.5
		-- Season 1: 100 * 1.5^2 = 225 (one open cabin slot, no bonus).
		expect(Economy.counselorCost(cfg, 2, 0)).toBe(225)
		-- Season 2: 225 * 2 open cabin slots * (1 + 0.5) = 675.
		expect(Economy.counselorCost(cfg, 2, 1)).toBe(675)
		-- Season 4: 225 * 7 open cabin slots * (1 + 1.5) = 3937.5.
		expect(Economy.counselorCost(cfg, 2, 3)).toBe(3_937)
		-- After the last season the slots stop at 12 and the bonus goes on.
		-- Season 8: 225 * 12 * (1 + 3.5) = 12150.
		expect(Economy.counselorCost(cfg, 2, 7)).toBe(12_150)
		expect(function()
			Economy.counselorCost(cfg, 0, 0.5)
		end).toThrow("rebirths must be a whole number")
	end)
	it("rejects negative and fractional hires", function()
		expect(function()
			Economy.counselorCost(config, -1, 0)
		end).toThrow("hired must be a whole number")
		expect(function()
			Economy.counselorCost(config, 0.5, 0)
		end).toThrow("hired must be a whole number")
	end)
end)

describe("Economy.canAddCabin / maxCounselors / canHire", function()
	it("never allows a cabin past maxCabins, even with slots open", function()
		local cfg = table.clone(config) :: any
		cfg.maxCabins = 11
		expect(Economy.canAddCabin(cfg, 10, 5)).toBe(true)
		expect(Economy.canAddCabin(cfg, 11, 5)).toBe(false)
	end)
	it("allows the next cabin only when its slot's site is open this season", function()
		-- Season 1 opens lodge 1 only; season 3 lodges 1-4; season 6 every slot.
		expect(Economy.canAddCabin(config, 1, 0)).toBe(false)
		expect(Economy.canAddCabin(config, 1, 1)).toBe(true)
		expect(Economy.canAddCabin(config, 3, 2)).toBe(true)
		expect(Economy.canAddCabin(config, 4, 2)).toBe(false)
		expect(Economy.canAddCabin(config, 11, 5)).toBe(true)
		expect(Economy.canAddCabin(config, 12, 9)).toBe(false)
		-- An old save owning cabins above its tier keeps them but adds no more until their season.
		expect(Economy.canAddCabin(config, 6, 0)).toBe(false)
	end)
	it("needs as many counselors as watch every bed, and no more", function()
		-- A counselor watches 3 beds: 4 beds need 2, 88 need 30.
		for beds, most in { [4] = 2, [8] = 3, [16] = 6, [48] = 16, [88] = 30 } do
			expect(Economy.maxCounselors(config, beds)).toBe(most)
			expect(Economy.canHire(config, most - 1, beds, false)).toBe(true)
			expect(Economy.canHire(config, most, beds, false)).toBe(false)
		end
		-- The Head Counselor pass's counselor watches beds too, so a holder needs one fewer.
		expect(Economy.canHire(config, 0, 4, true)).toBe(true)
		expect(Economy.canHire(config, 1, 4, true)).toBe(false)
		-- An old save with more keeps them and hires no more.
		expect(Economy.canHire(config, 10, 4, false)).toBe(false)
	end)
end)

describe("Economy.capacity", function()
	it("adds up every owned slot's beds at its level", function()
		expect(Economy.capacity(config, { 1 })).toBe(4)
		-- 8 + 16 + 4 + 4 + 3
		expect(Economy.capacity(config, { 2, 4, 1, 1, 1 })).toBe(35)
	end)
end)

describe("Economy lodge levels", function()
	it("sleeps 4, 8, 12 and 16 in a lodge by its level, and 3 in a small cabin", function()
		for level, beds in { 4, 8, 12, 16 } do
			expect(Economy.beds(config, 1, level)).toBe(beds)
			expect(Economy.beds(config, 4, level)).toBe(beds)
		end
		expect(Economy.beds(config, 5, 1)).toBe(3)
		expect(Economy.beds(config, 12, 1)).toBe(3)
	end)
	it("lists every owned slot's beds in slot order", function()
		expect(Economy.slotBeds(config, { 2, 4, 1, 1, 1 })).toEqual({ 8, 16, 4, 4, 3 })
	end)
	it("tops out at level 4 for a lodge and 1 for a cabin: the full camp's 88 beds", function()
		expect(Economy.fullLevels(config)).toEqual({ 4, 4, 4, 4, 1, 1, 1, 1, 1, 1, 1, 1 })
		expect(Economy.capacity(config, Economy.fullLevels(config))).toBe(Scale.FULL_CAMP.campers)
	end)
	it("furnishes the beds it sells", function()
		expect(config.lodgeBeds[#config.lodgeBeds]).toBe(Scale.CAPACITY.lodge)
		expect(config.cabinBeds).toBe(Scale.CAPACITY.cabin)
	end)
	it("prices each level above the one before", function()
		for level, cost in config.lodgeUpgradeCosts do
			expect(Economy.upgradeCost(config, level)).toBe(cost)
			expect(cost > (config.lodgeUpgradeCosts[level - 1] or 0)).toBe(true)
		end
		expect(#config.lodgeUpgradeCosts).toBe(#config.lodgeBeds - 1)
	end)
	it("opens one level a season, for an owned lodge below the top", function()
		-- Season 1 opens no level; season 2 level 2, for each owned lodge.
		expect(Economy.canUpgrade(config, { 1 }, 1, 0)).toBe(false)
		expect(Economy.canUpgrade(config, { 1, 1 }, 1, 1)).toBe(true)
		expect(Economy.canUpgrade(config, { 1, 1 }, 2, 1)).toBe(true)
		expect(Economy.canUpgrade(config, { 2, 1 }, 1, 1)).toBe(false)
		expect(Economy.canUpgrade(config, { 2, 1 }, 1, 2)).toBe(true)
		expect(Economy.canUpgrade(config, { 3, 1 }, 1, 2)).toBe(false)
		expect(Economy.canUpgrade(config, { 3, 1 }, 1, 3)).toBe(true)
		expect(Economy.canUpgrade(config, { 4, 1 }, 1, 9)).toBe(false)
		-- An old save's level above its season stays, and waits for its season to go on.
		expect(Economy.canUpgrade(config, { 3 }, 1, 0)).toBe(false)
	end)
	it("never upgrades a lodge not owned, a small cabin or a slot there is none of", function()
		expect(Economy.canUpgrade(config, { 1 }, 2, 5)).toBe(false)
		expect(Economy.canUpgrade(config, { 1, 1, 1, 1, 1 }, 5, 5)).toBe(false)
		for _, slot in { 0, 13, 1.5 } do
			expect(Economy.canUpgrade(config, Economy.fullLevels(config), slot, 5)).toBe(false)
		end
	end)
end)

describe("Economy.incomeMultiplier", function()
	it("is 1 for a fresh player", function()
		expect(Economy.incomeMultiplier(config, 0, false)).toBeCloseTo(1)
	end)
	it("adds rebirthBonus per rebirth", function()
		-- 1 + 2 * 0.8 = 2.6
		expect(Economy.incomeMultiplier(config, 2, false)).toBeCloseTo(2.6)
	end)
	it("doubles with the 2x Cash pass", function()
		expect(Economy.incomeMultiplier(config, 0, true)).toBeCloseTo(2)
		-- (1 + 2 * 0.8) * 2 = 5.2
		expect(Economy.incomeMultiplier(config, 2, true)).toBeCloseTo(5.2)
	end)
	it("rejects negative and fractional rebirths", function()
		expect(function()
			Economy.incomeMultiplier(config, -1, false)
		end).toThrow("rebirths must be a whole number")
		expect(function()
			Economy.incomeMultiplier(config, 0.5, false)
		end).toThrow("rebirths must be a whole number")
	end)
end)

describe("Economy.fee", function()
	it("is baseFee at 0 stars", function()
		expect(Economy.fee(config, 0, 1)).toBeCloseTo(5)
	end)
	it("grows with stars", function()
		-- 5 * (1 + 5) = 30
		expect(Economy.fee(config, 5, 1)).toBeCloseTo(30)
		-- 5 * (1 + 2.5) = 17.5
		expect(Economy.fee(config, 2.5, 1)).toBeCloseTo(17.5)
	end)
	it("scales with the multiplier", function()
		-- 5 * (1 + 2) * 2 = 30
		expect(Economy.fee(config, 2, 2)).toBeCloseTo(30)
	end)
	it("rejects stars outside 0..5", function()
		expect(function()
			Economy.fee(config, -1, 1)
		end).toThrow("stars must be between 0 and 5")
		expect(function()
			Economy.fee(config, 5.5, 1)
		end).toThrow("stars must be between 0 and 5")
	end)
	it("rejects a zero, negative or infinite multiplier", function()
		expect(function()
			Economy.fee(config, 0, 0)
		end).toThrow("multiplier must be > 0")
		expect(function()
			Economy.fee(config, 0, -1)
		end).toThrow("multiplier must be > 0")
		expect(function()
			Economy.fee(config, 0, math.huge)
		end).toThrow("multiplier must be > 0")
	end)
end)

describe("Economy.tuitionPerSecond", function()
	it("pays tuitionPerSecond per present camper at 0 stars", function()
		-- 0.47 * 4 = 1.88
		expect(Economy.tuitionPerSecond(config, 4, 0, 1)).toBeCloseTo(1.88)
	end)
	it("is zero with nobody present", function()
		expect(Economy.tuitionPerSecond(config, 0, 3, 1)).toBeCloseTo(0)
	end)
	it("scales with stars", function()
		-- 0.47 * 10 * (1 + 0.2 * 2) = 6.58
		expect(Economy.tuitionPerSecond(config, 10, 2, 1)).toBeCloseTo(6.58)
	end)
	it("scales with the multiplier", function()
		-- 0.47 * 4 * (1 + 0.2 * 5) * 2 = 7.52
		expect(Economy.tuitionPerSecond(config, 4, 5, 2)).toBeCloseTo(7.52)
	end)
	it("rejects bad present, stars and multiplier", function()
		expect(function()
			Economy.tuitionPerSecond(config, -1, 0, 1)
		end).toThrow("present must be a whole number")
		expect(function()
			Economy.tuitionPerSecond(config, 1.5, 0, 1)
		end).toThrow("present must be a whole number")
		expect(function()
			Economy.tuitionPerSecond(config, 1, 6, 1)
		end).toThrow("stars must be between 0 and 5")
		expect(function()
			Economy.tuitionPerSecond(config, 1, 0, 0)
		end).toThrow("multiplier must be > 0")
	end)
end)

describe("Economy.incomePerMinute", function()
	it("is tuitionPerSecond times 60", function()
		-- 6.58 * 60 = 394.8
		expect(Economy.incomePerMinute(config, 10, 2, 1)).toBeCloseTo(394.8)
	end)
	it("rejects bad arguments like tuitionPerSecond", function()
		expect(function()
			Economy.incomePerMinute(config, -1, 0, 1)
		end).toThrow("present must be a whole number")
	end)
end)

describe("Economy.cashPackAmount", function()
	it("pays cashPackMinutes of a full camp's income at cashPackStars, rounded down", function()
		local lodges = { 3, 2, 1 }
		local perMinute = Economy.incomePerMinute(config, Economy.capacity(config, lodges), 3, 1.8)
		expect(Economy.cashPackAmount(config, lodges, 1.8)).toBe(math.floor(perMinute * 10))
		assert(perMinute * 10 > 250, "the case must be over the minimum")
	end)
	it("never pays less than cashPackMinimum", function()
		expect(Economy.cashPackAmount(config, {}, 1)).toBe(250)
	end)
	it("never pays less after another lodge level or a higher multiplier", function()
		local last = 0
		for _, case in { { { 1 }, 1 }, { { 2 }, 1 }, { { 2, 1 }, 1 }, { { 2, 1 }, 1.8 }, { { 2, 1 }, 3.6 } } do
			local amount = Economy.cashPackAmount(config, case[1] :: { number }, case[2] :: number)
			assert(amount >= last, `{amount} after {last}`)
			last = amount
		end
	end)
	it("rejects a bad multiplier", function()
		expect(function()
			Economy.cashPackAmount(config, { 1 }, 0 / 0)
		end).toThrow("multiplier")
	end)
end)

describe("Economy.rebirthCost", function()
	it("grows by rebirthGrowth with each rebirth, rounded down", function()
		expect(Economy.rebirthCost(config, 0)).toBe(2_800)
		expect(Economy.rebirthCost(config, 1)).toBe(7_420)
		expect(Economy.rebirthCost(config, 2)).toBe(19_663)
		-- the season 6 price: 2800 * 2.65^4 = 138083.42
		expect(Economy.rebirthCost(config, 4)).toBe(138_083)
	end)
	it("rises only with the season bonus once every tier is open", function()
		-- 2800 * 2.65^4 = 138083.42, at bonus 1 + 4 * 0.8 = 4.2; season 7's at 1 + 5 * 0.8 = 5: 164385.02.
		expect(Economy.rebirthCost(config, 5)).toBe(164_385)
		-- After ten seasons, 1 + 10 * 0.8 = 9: 295893.04.
		expect(Economy.rebirthCost(config, 10)).toBe(295_893)
	end)
	it("rejects negative and fractional rebirths", function()
		expect(function()
			Economy.rebirthCost(config, -1)
		end).toThrow("rebirths must be a whole number")
		expect(function()
			Economy.rebirthCost(config, 0.5)
		end).toThrow("rebirths must be a whole number")
	end)
end)

-- A profile as the season rules read it.
local function profile(cash: number, rebirths: number, cabins: number, activities: { string })
	return { cash = cash, rebirths = rebirths, cabinLevels = levels(cabins), activities = activities }
end

describe("Economy.canBuyActivity", function()
	it("sells an open, unowned activity the profile can afford", function()
		expect(Economy.canBuyActivity(profile(1_000, 0, 1, {}), "hammocks")).toBe(true)
	end)
	it("refuses an unknown or owned activity, one short of cash, and one whose site's season has not come", function()
		local _, unknown = Economy.canBuyActivity(profile(1e9, 0, 1, {}), "waterPark")
		local _, owned = Economy.canBuyActivity(profile(1e9, 0, 1, { "hammocks" }), "hammocks")
		local _, poor = Economy.canBuyActivity(profile(299, 0, 1, {}), "hammocks")
		local _, locked = Economy.canBuyActivity(profile(1e9, 0, 1, {}), "soccer")
		expect(`{unknown} {owned} {poor} {locked}`).toBe("unknown owned cash locked")
		expect((Economy.canBuyActivity(profile(1e9, 1, 1, {}), "soccer"))).toBe(true)
		expect((Economy.canBuyActivity(profile(1e9, 4, 1, {}), "stargazing"))).toBe(false)
		expect((Economy.canBuyActivity(profile(1e9, 5, 1, {}), "stargazing"))).toBe(true)
	end)
end)

describe("Economy.canStartSeason", function()
	local tier1 = { "messHall", "campfire", "hammocks" }
	it("needs the season's cash and every site of the current tier", function()
		local cost = Economy.rebirthCost(config, 0)
		expect(Economy.canStartSeason(config, profile(cost, 0, 1, tier1))).toBe(true)
		expect(Economy.canStartSeason(config, profile(cost - 1, 0, 1, tier1))).toBe(false)
		-- Lodge 1 is the first cabin slot, owned from the start; the mess hall is missing.
		expect(Economy.canStartSeason(config, profile(1e12, 0, 1, { "campfire", "hammocks" }))).toBe(false)
	end)
	it("counts what an old save owns above its tier", function()
		local everything: { string } = {}
		for _, a in Economy.ACTIVITIES do
			table.insert(everything, a.id)
		end
		expect(Economy.canStartSeason(config, profile(1e12, 1, 12, everything))).toBe(true)
		expect(Economy.canStartSeason(config, profile(1e12, 1, 1, everything))).toBe(false)
	end)
	it("is cash only after the last season, for the bonus alone", function()
		local cost = Economy.rebirthCost(config, 6)
		expect(Economy.canStartSeason(config, profile(cost, 6, 1, {}))).toBe(true)
		expect(Economy.canStartSeason(config, profile(cost - 1, 6, 1, {}))).toBe(false)
	end)
end)
