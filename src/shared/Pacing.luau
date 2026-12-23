--!strict
-- The pacing model (camp-director#17): a steady player run through the six seasons against the real Economy, Rating,
-- Seasons and SaveData rules, to price the camp. The player always buys the cheapest open thing it can afford (an
-- activity, the next cabin, a lodge's next level, a counselor), starts the next season the moment it may, and in the
-- last season stops once every site is owned. Campers arrive through ArrivalQueue on the server's tick, pay as their car drives in
-- (CampService: as it stops), stay the mean of CampService's stay range, then head home, paying nothing but holding
-- their bed until the next camper has it; happiness is a stated constant and no camper goes missing (the counselors
-- the player buys are what keeps that true in play). Pure and deterministic.

local ArrivalQueue = require("./ArrivalQueue")
local Economy = require("./Economy")
local Rating = require("./Rating")
local SaveData = require("./SaveData")
local Seasons = require("./Seasons")

export type Options = {
	tick: number?, -- seconds per step: CampService's TICK
	staySeconds: number?, -- how long a camper stays: the mean of CampService's STAY_SECONDS (540 to 900)
	-- How long a bed earns nothing between two campers, at every camp size; Pacing.bedHeld of the camp's beds when nil.
	bedHeldSeconds: number?,
	happiness: number?, -- the campers' mean happiness, 0 to 1: assumed
	cash2x: boolean?, -- the 2x Cash game pass
	limitHours: number?, -- stop here if the seasons are not done
	lastSeason: number?, -- the season the run ends with: the last that opens a tier, or a later one
}

export type Season = {
	season: number,
	minutes: number, -- from the season's start to the next season's (the last: to every site owned)
	rebuildMinutes: number, -- from the season's start until every site owned when the last season ended is owned again
	longestWaitMinutes: number, -- the longest gap between purchases (the season's start and its price count)
	purchases: number, -- things bought, the next season's price included
}

export type Result = { seasons: { Season }, totalHours: number }

local Pacing = {}

Pacing.DEFAULTS = table.freeze({
	tick = 0.5,
	staySeconds = 720,
	-- In a camp with no crowd at the drop-off: the mean walk there from an activity, the ride's drive in, and the next
	-- camper's.
	bedHeldSeconds = 57,
	happiness = 0.75,
	cash2x = false,
	limitHours = 100,
	lastSeason = Seasons.LAST,
})

-- { beds, seconds a bed is held }: the mean of the simulated camp day at 4.25 stars. Every arrival and every ride home
-- share the drop-off's one stop, so the bigger the camp the longer a car waits its turn. That day was measured before
-- campers swam out to the water toys, which adds 4 s to the mean walk back, counted here at every size.
local HELD = table.freeze({ { 0, Pacing.DEFAULTS.bedHeldSeconds }, { 24, 58 }, { 48, 59 }, { 88, 69 } })

-- How long a bed earns nothing between two campers in a camp of `beds`, on the straight lines between HELD's sizes.
function Pacing.bedHeld(beds: number): number
	for i = 2, #HELD do
		local low, high = HELD[i - 1], HELD[i]
		if beds <= high[1] then
			return low[2] + (high[2] - low[2]) * (beds - low[1]) / (high[1] - low[1])
		end
	end
	error(`the drop-off's crowd is measured up to {HELD[#HELD][1]} beds, got {beds}`)
end

-- Whether every site of the tiers before the current season's is owned.
local function earlierOwned(owned: { [string]: boolean }, rebirths: number): boolean
	for season = 1, math.min(Seasons.season(rebirths) - 1, Seasons.LAST) do
		for _, id in Seasons.TIERS[season].sites do
			if not owned[id] then
				return false
			end
		end
	end
	return true
end

-- Whether every site in `sites` is owned.
local function ownsAll(owned: { [string]: boolean }, sites: { [string]: boolean }): boolean
	for id in sites do
		if not owned[id] then
			return false
		end
	end
	return true
end

function Pacing.simulate(config: Economy.Config, opts: Options?): Result
	local o = opts or {}
	local tick = o.tick or Pacing.DEFAULTS.tick
	local stay = o.staySeconds or Pacing.DEFAULTS.staySeconds
	local happiness = o.happiness or Pacing.DEFAULTS.happiness
	local cash2x = if o.cash2x == nil then Pacing.DEFAULTS.cash2x else o.cash2x
	local final = o.lastSeason or Pacing.DEFAULTS.lastSeason
	local limit = (o.limitHours or Pacing.DEFAULTS.limitHours) * 3600

	local profile = SaveData.default(config.startingCash, config.startingCabins)
	local boost = Economy.incomeMultiplier(config, 0, cash2x)
	local leaves: { number } = {} -- each camper's leaving time, in arrival order
	local first, inBeds = 1, 1 -- the first camper still present, and the first still holding a bed
	local queue = ArrivalQueue.new(ArrivalQueue.DEFAULT)
	local have: { [string]: boolean } = {} -- the activities owned, by id
	local stars = 0
	local now = 0
	local seasons: { Season } = {}
	local started, lastBuy, longest, purchases = 0, 0, 0, 0
	local rebuiltAt: number? = nil
	local previous: { [string]: boolean } = {} -- the sites owned when the last season ended

	local function bought()
		longest = math.max(longest, now - lastBuy)
		lastBuy = now
		purchases += 1
	end

	local function close()
		table.insert(seasons, {
			season = Seasons.season(profile.rebirths),
			minutes = (now - started) / 60,
			rebuildMinutes = ((rebuiltAt or started) - started) / 60,
			longestWaitMinutes = longest / 60,
			purchases = purchases,
		})
	end

	-- Buys what the player would this step: true once the last season has every site, else the cash it waits for (the
	-- next price), so the steps between purchases skip the shop.
	local function shop(): (boolean, number)
		while true do
			local owned = Seasons.ownedSites(#profile.cabinLevels, profile.activities)
			if rebuiltAt == nil and ownsAll(owned, previous) then
				rebuiltAt = now
			end
			local last = Seasons.season(profile.rebirths) >= final
			if last and earlierOwned(owned, final) and Seasons.tierComplete(owned, profile.rebirths) then
				close()
				return true, 0
			end
			if not last and Economy.canStartSeason(config, profile) then
				profile.cash -= Economy.rebirthCost(config, profile.rebirths)
				bought()
				close()
				previous = owned
				SaveData.applyRebirth(profile, config.startingCabins, config.startingCash)
				boost = Economy.incomeMultiplier(config, profile.rebirths, cash2x)
				leaves, first, inBeds, have = {}, 1, 1, {}
				queue = ArrivalQueue.new(ArrivalQueue.DEFAULT)
				started, lastBuy, longest, purchases, rebuiltAt = now, now, 0, 0, nil
				continue
			end

			-- The cheapest open thing, priced as if cash were no object.
			local rich: Economy.Owner = {
				cash = math.huge,
				rebirths = profile.rebirths,
				cabinLevels = profile.cabinLevels,
				activities = profile.activities,
			}
			local pick: (() -> ())? = nil
			local price = math.huge
			for _, activity in Economy.ACTIVITIES do
				if Economy.canBuyActivity(rich, activity.id) and activity.cost < price then
					price = activity.cost
					pick = function()
						table.insert(profile.activities, activity.id)
						have[activity.id] = true
					end
				end
			end
			local levels = profile.cabinLevels
			if Economy.canAddCabin(config, #levels, profile.rebirths) then
				local cost = Economy.cabinCost(config, #levels)
				if cost < price then
					price = cost
					pick = function()
						table.insert(levels, 1)
					end
				end
			end
			for slot, level in levels do
				if Economy.canUpgrade(config, levels, slot, profile.rebirths) then
					local cost = Economy.upgradeCost(config, level)
					if cost < price then
						price = cost
						pick = function()
							levels[slot] += 1
						end
					end
				end
			end
			if Economy.canHire(config, profile.counselors, Economy.capacity(config, levels), false) then
				local cost = Economy.counselorCost(config, profile.counselors, profile.rebirths)
				if cost < price then
					price = cost
					pick = function()
						profile.counselors += 1
					end
				end
			end
			-- With the tier complete, saving for a cheaper season price comes first.
			if not last and Seasons.tierComplete(owned, profile.rebirths) then
				local seasonPrice = Economy.rebirthCost(config, profile.rebirths)
				if seasonPrice < price then
					return false, seasonPrice
				end
			end
			if pick == nil or profile.cash < price then
				return false, price
			end
			profile.cash -= price
			pick()
			bought()
		end
	end

	local done, need = shop()
	if not done then
		while now < limit do
			now += tick
			-- Campers pay their fee as they drive in, at the last step's stars.
			local beds = Economy.capacity(config, profile.cabinLevels)
			local held = o.bedHeldSeconds or Pacing.bedHeld(beds)
			while leaves[inBeds] ~= nil and leaves[inBeds] + held <= now do
				inBeds += 1
			end
			local freeBeds = beds - (#leaves - inBeds + 1)
			local enters
			queue, enters =
				ArrivalQueue.step(ArrivalQueue.DEFAULT, queue, tick, Rating.arrivalInterval(stars), freeBeds)
			if enters then
				table.insert(leaves, now + stay)
				profile.cash += Economy.fee(config, stars, boost)
			end
			while leaves[first] ~= nil and leaves[first] <= now do
				first += 1
			end
			local present = #leaves - first + 1
			stars = Rating.stars({
				happiness = happiness,
				present = present,
				missing = 0,
				activitiesOwned = #profile.activities,
				activitiesTotal = Seasons.activitiesTotal(profile.rebirths, have),
			})
			profile.cash += Economy.tuitionPerSecond(config, present, stars, boost) * tick
			if profile.cash >= need then
				done, need = shop()
				if done then
					break
				end
			end
		end
	end

	local minutes = 0
	for _, row in seasons do
		minutes += row.minutes
	end
	return { seasons = seasons, totalHours = minutes / 60 }
end

return table.freeze(Pacing)
