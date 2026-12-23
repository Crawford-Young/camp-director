--!strict
-- The pacing model (camp-director#17): a steady player who always buys the cheapest open thing it can afford, run
-- against the real Economy rules. The targets are the issue's Done-when: season 1 takes 30-45 min, each later season
-- is longer, all six seasons with every site bought take 10-20 h, no purchase waits more than 15 min, and rebuilding
-- the earlier tiers after a reset takes under 20% of the season.
local Harness = require("./harness")
local Cars = require("../src/shared/Cars")
local Economy = require("../src/shared/Economy")
local Pacing = require("../src/shared/Pacing")
local Routes = require("../src/shared/Routes")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")
local Spots = require("../src/shared/Spots")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local base = Pacing.simulate(config)
local longRun = Pacing.simulate(config, { lastSeason = 10 })

-- `label value: ok` so a failure prints the number that missed.
local function within(label: string, value: number, low: number, high: number)
	local shown = string.format("%.1f", value)
	expect(`{label} {shown}: {value >= low and value <= high}`).toBe(`{label} {shown}: true`)
end

describe("Pacing.DEFAULTS", function()
	it("holds a bed from when its camper heads home until the next one gets out of its car", function()
		-- CampService walks a camper home at WALK_SPEED = 8 from its spot, by Spots.wayOut and Routes, to the kerb.
		local function length(route: { Sites.Point }): number
			local total = 0
			for i = 2, #route do
				total += math.sqrt((route[i].x - route[i - 1].x) ^ 2 + (route[i].z - route[i - 1].z) ^ 2)
			end
			return total
		end
		local all = {}
		for _, activity in Economy.ACTIVITIES do
			all[activity.id] = true
		end
		local kerb = Cars.KERB[1]
		local sum, sites = 0, 0
		for id in all do
			local site = assert(Sites.activitySite(id))
			local spots = Spots.forSite(site)
			local seconds = 0
			for _, spot in spots do
				local back: { Sites.Point } = { { x = spot.x, z = spot.z } }
				for _, p in Spots.wayOut(site, spot.x, spot.z, spot) do
					table.insert(back, p)
				end
				local from = back[#back]
				seconds += (length(back) + length(Routes.path(from.x, from.z, kerb.x, kerb.z))) / 8
			end
			sum += seconds / #spots
			sites += 1
		end
		-- Then its ride comes, it gets in, and the front waiting car drives to the stop.
		local traffic = Cars.new()
		local function untilStop(riders: number): number
			local seconds = 0
			while #Cars.step(traffic, 0.05, riders) == 0 do
				seconds += 0.05
			end
			return seconds
		end
		local ride = untilStop(1)
		local getIn = (math.sqrt((kerb.x - Cars.GET_OUT.x) ^ 2 + (kerb.z - Cars.GET_OUT.z) ^ 2)) / 8
		traffic = Cars.new()
		Cars.follow(traffic, { waiting = 1, sinceArrival = 0, sinceEntry = 0 }, false)
		for _ = 1, 400 do
			Cars.step(traffic, 0.05, 0)
		end
		Cars.follow(traffic, { waiting = 0, sinceArrival = 0, sinceEntry = 0 }, true)
		local held = sum / sites + ride + getIn + untilStop(0)
		within("the model's hold less the measured one, seconds", Pacing.DEFAULTS.bedHeldSeconds - held, -2, 2)
	end)

	it("restates the server's camp constants and the model's stated assumptions", function()
		-- CampService: TICK = 0.5, STAY_SECONDS = { 540, 900 } (the model stays the mean); happiness is assumed.
		expect(Pacing.DEFAULTS.tick).toBe(0.5)
		expect(Pacing.DEFAULTS.staySeconds).toBe(720)
		expect(Pacing.DEFAULTS.happiness).toBe(0.75)
		expect(Pacing.DEFAULTS.lastSeason).toBe(Seasons.LAST)
		expect(Pacing.DEFAULTS.cash2x).toBe(false)
		expect(table.isfrozen(Pacing.DEFAULTS)).toBe(true)
	end)
end)

describe("Pacing.bedHeld", function()
	it("matches the measured camp day and the rides' longer way back: 58 s at 24 beds, 59 at 48, 69 at 88", function()
		expect(Pacing.bedHeld(24)).toBeCloseTo(58)
		expect(Pacing.bedHeld(48)).toBeCloseTo(59)
		expect(Pacing.bedHeld(88)).toBeCloseTo(69)
	end)

	it("starts from the uncrowded hold and grows with every bed", function()
		expect(Pacing.bedHeld(0)).toBe(Pacing.DEFAULTS.bedHeldSeconds)
		for beds = 1, 88 do
			expect(Pacing.bedHeld(beds) > Pacing.bedHeld(beds - 1)).toBe(true)
		end
	end)

	it("covers the biggest camp, and nothing past it", function()
		local most = Economy.capacity(config, Economy.fullLevels(config))
		expect(Pacing.bedHeld(most) > 0).toBe(true)
		expect(function()
			Pacing.bedHeld(most + 1)
		end).toThrow()
	end)
end)

describe("Pacing.simulate", function()
	it("plays the six seasons in order and totals their minutes", function()
		expect(#base.seasons).toBe(Seasons.LAST)
		local minutes = 0
		for i, row in base.seasons do
			expect(row.season).toBe(i)
			expect(row.purchases > 0).toBe(true)
			minutes += row.minutes
		end
		expect(base.totalHours).toBeCloseTo(minutes / 60, 1e-9)
	end)

	it("is deterministic", function()
		local again = Pacing.simulate(config)
		expect(again.totalHours).toBe(base.totalHours)
		expect(#again.seasons).toBe(#base.seasons)
		for i, row in again.seasons do
			expect(row).toEqual(base.seasons[i])
		end
	end)

	it("counts every site of a season's tier and the season price among its purchases", function()
		-- Season 1: the three activities (lodge 1 is owned from the start) and the season price, at least.
		expect(base.seasons[1].purchases >= 4).toBe(true)
		-- Season 6 rebuys the fourteen earlier activities and cabins 2-10, then buys its own three sites.
		expect(base.seasons[6].purchases >= 14 + 9 + 3).toBe(true)
	end)

	it("rates the camp on the activities its season has opened, as the server does", function()
		-- Season 1 owns all three it can within minutes: 0.75 * 3 + 2 = 4.25 stars. Rated on the whole catalog (0.75 * 3
		-- + 3/15 * 2 = 2.65 stars) the same purchases take 42 minutes.
		within("season 1 minutes", base.seasons[1].minutes, 33, 36)
	end)

	it("hires only the counselors the season's beds need", function()
		-- Season 1: three activities, two counselors for four beds, the season price.
		expect(base.seasons[1].purchases).toBe(3 + 2 + 1)
		-- Season 6: fifteen activities, eleven cabins, three levels for each of four lodges, thirty counselors for
		-- eighty-eight beds.
		expect(base.seasons[6].purchases).toBe(15 + 11 + 12 + 30)
	end)

	it("holds a leaving camper's bed until the next one can have it", function()
		local instant = Pacing.simulate(config, { bedHeldSeconds = 0 })
		expect(instant.seasons[1].minutes < base.seasons[1].minutes).toBe(true)
	end)

	it("holds a bed longer the bigger the camp", function()
		local flat = Pacing.simulate(config, { bedHeldSeconds = Pacing.DEFAULTS.bedHeldSeconds })
		expect(flat.totalHours < base.totalHours).toBe(true)
	end)

	it("plays on past the last tier when asked", function()
		expect(#longRun.seasons).toBe(10)
		expect(longRun.seasons[10].season).toBe(10)
		-- The seasons that open a tier play the same; season 6 runs on until its season price is paid.
		for i = 1, Seasons.LAST - 1 do
			expect(longRun.seasons[i]).toEqual(base.seasons[i])
		end
	end)
end)

describe("Economy.DEFAULT paced by Pacing.simulate", function()
	it("sells a lodge level for less than the price of the season after the one it opens in", function()
		-- Dearer, and the cheapest-first player would start the next season without it.
		for level, cost in config.lodgeUpgradeCosts do
			expect(cost < Economy.rebirthCost(config, level)).toBe(true)
		end
	end)

	it("lets the starting cash buy the first thing at once", function()
		local cheapest = math.huge
		for _, activity in Economy.ACTIVITIES do
			if Seasons.open(Sites.activitySite(activity.id) :: string, 0) then
				cheapest = math.min(cheapest, activity.cost)
			end
		end
		expect(cheapest <= config.startingCash).toBe(true)
	end)

	it("takes 30-45 min for season 1", function()
		within("season 1 minutes", base.seasons[1].minutes, 30, 45)
	end)

	it("makes each later season longer than the one before", function()
		for i = 2, #base.seasons do
			local longer = base.seasons[i].minutes > base.seasons[i - 1].minutes
			expect(`season {i} longer than season {i - 1}: {longer}`).toBe(
				`season {i} longer than season {i - 1}: true`
			)
		end
	end)

	it("earns about as much from a bed at 3 stars with day-long stays as with the 195 s stays before them", function()
		-- Before: a 20 fee and 195 s at 0.5 * 1.6 a second, the bed held 45 s more: 176 / 240.
		local stay, held = Pacing.DEFAULTS.staySeconds, Pacing.DEFAULTS.bedHeldSeconds
		local earned = Economy.fee(config, 3, 1) + Economy.tuitionPerSecond(config, 1, 3, 1) * stay
		within("share of the old rate", earned / (stay + held) / (176 / 240), 0.95, 1.05)
	end)

	it("reaches season 6 with every site bought in 10-20 h", function()
		within("total hours", base.totalHours, 10, 20)
	end)

	it("never waits more than 15 min for a purchase, the season price included", function()
		for _, row in base.seasons do
			within(`season {row.season} longest wait`, row.longestWaitMinutes, 0, 15)
		end
	end)

	it("keeps every wait within 15 min for a camp a little sadder or happier than assumed", function()
		for _, happiness in { 0.6, 0.9 } do
			for _, row in Pacing.simulate(config, { happiness = happiness }).seasons do
				within(`happiness {happiness} season {row.season} longest wait`, row.longestWaitMinutes, 0, 15)
			end
		end
	end)

	it("keeps every wait within 15 min in the seasons after the last tier", function()
		for i = Seasons.LAST + 1, #longRun.seasons do
			within(`season {i} longest wait`, longRun.seasons[i].longestWaitMinutes, 0, 15)
		end
	end)

	it("rebuilds the earlier tiers in under 20% of each season", function()
		expect(base.seasons[1].rebuildMinutes).toBe(0)
		for i = 2, #base.seasons do
			local row = base.seasons[i]
			within(`season {i} rebuild %`, row.rebuildMinutes / row.minutes * 100, 0, 19.999)
		end
	end)

	it("lets a 2x Cash player finish faster but in no less than 45% of the base time", function()
		local doubled = Pacing.simulate(config, { cash2x = true })
		within("2x share of base time", doubled.totalHours / base.totalHours, 0.45, 0.999)
	end)
end)
