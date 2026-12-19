--!strict
-- Pure camp economy math and the activity catalog: no Roblox APIs, so Lune tests it outside Studio.

local Seasons = require("./Seasons")
local Sites = require("./Sites")

export type Config = {
	startingCash: number, -- cash a brand-new player starts with
	startingCabins: number, -- cabins owned at the start (and after a rebirth)
	maxCabins: number, -- cabin cap
	cabinBaseCost: number, -- cost of the 2nd cabin
	cabinGrowth: number, -- each further cabin costs this many times the previous one
	cabinCapacity: number, -- campers per cabin
	maxCounselors: number, -- counselor cap
	counselorBaseCost: number, -- cost of the first counselor
	counselorGrowth: number, -- each further counselor costs this many times the previous one
	counselorSeasonGrowth: number, -- counselors are rehired each season at this many times the last season's prices
	counselorSupervises: number, -- campers one counselor supervises
	baseFee: number, -- arrival fee at 0 stars
	feePerStar: number, -- fee = baseFee * (1 + feePerStar * stars) * multiplier
	tuitionPerSecond: number, -- per present camper at 0 stars
	tuitionPerStar: number, -- tuition scales by (1 + tuitionPerStar * stars)
	rebirthBaseCost: number, -- cash needed for the first rebirth
	rebirthGrowth: number, -- each rebirth costs this many times the previous one
	rebirthBonus: number, -- income bonus per rebirth (0.5 = +50%)
	cashPackMinutes: number, -- minutes of income a cash pack pays
	cashPackMinimum: number, -- a cash pack never pays less than this
}

export type Activity = { id: string, name: string, need: "fun" | "food" | "rest", cost: number }
-- What the season rules read of a save profile (SaveData.Profile has these and more).
export type Owner = { cash: number, rebirths: number, cabins: number, activities: { string } }

local Economy = {}

Economy.DEFAULT = table.freeze({
	startingCash = 100,
	startingCabins = 1,
	maxCabins = 12,
	cabinBaseCost = 140,
	cabinGrowth = 2,
	cabinCapacity = 4,
	maxCounselors = 16,
	counselorBaseCost = 280,
	counselorGrowth = 1.03,
	counselorSeasonGrowth = 1.4,
	counselorSupervises = 3,
	baseFee = 5,
	feePerStar = 1,
	tuitionPerSecond = 0.5,
	tuitionPerStar = 0.2,
	rebirthBaseCost = 2_400,
	rebirthGrowth = 2.5,
	rebirthBonus = 0.8,
	cashPackMinutes = 10,
	cashPackMinimum = 250,
}) :: Config

Economy.ACTIVITIES = table.freeze({
	table.freeze({ id = "messHall", name = "Mess Hall", need = "food", cost = 25 }),
	table.freeze({ id = "hammocks", name = "Hammock Grove", need = "rest", cost = 150 }),
	table.freeze({ id = "campfire", name = "Campfire Ring", need = "fun", cost = 280 }),
	table.freeze({ id = "craftHut", name = "Arts & Crafts", need = "fun", cost = 950 }),
	table.freeze({ id = "snackShack", name = "Snack Shack", need = "food", cost = 560 }),
	table.freeze({ id = "stargazing", name = "Stargazing Deck", need = "rest", cost = 142_000 }),
	-- The fields, courts and waterfront.
	table.freeze({ id = "soccer", name = "Soccer Pitch", need = "fun", cost = 4_000 }),
	table.freeze({ id = "basketball", name = "Basketball Pavilion", need = "fun", cost = 4_800 }),
	table.freeze({ id = "tennis", name = "Tennis Court", need = "fun", cost = 8_000 }),
	table.freeze({ id = "swimDock", name = "Swim Dock", need = "fun", cost = 8_000 }),
	table.freeze({ id = "archery", name = "Archery Range", need = "fun", cost = 26_000 }),
	table.freeze({ id = "waterBlob", name = "Water Blob", need = "fun", cost = 30_000 }),
	table.freeze({ id = "highDive", name = "High Dive", need = "fun", cost = 34_000 }),
	table.freeze({ id = "guitar", name = "Guitar Clearing", need = "rest", cost = 40_000 }),
	table.freeze({ id = "waterslide", name = "Waterslide", need = "fun", cost = 74_000 }),
}) :: { Activity }

local function isWhole(value: number): boolean
	return value >= 0 and value < math.huge and value == math.floor(value)
end

local function assertStars(stars: number)
	assert(stars >= 0 and stars <= 5, `stars must be between 0 and 5, got {stars}`)
end

local function assertMultiplier(multiplier: number)
	assert(multiplier > 0 and multiplier < math.huge, `multiplier must be > 0 and finite, got {multiplier}`)
end

-- Lookup by id; nil when unknown.
function Economy.activity(id: string): Activity?
	for _, entry in Economy.ACTIVITIES do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

-- Cost of the next cabin when `cabins` are owned.
function Economy.cabinCost(config: Config, cabins: number): number
	assert(
		isWhole(cabins) and cabins >= config.startingCabins,
		`cabins must be a whole number >= {config.startingCabins}, got {cabins}`
	)
	return math.floor(config.cabinBaseCost * config.cabinGrowth ^ (cabins - config.startingCabins))
end

-- Cost of the next counselor when `hired` are already hired, after `rebirths` new seasons (none when omitted). Staff are
-- rehired every season at wages in step with the camp: times the cabin slots its open tiers hold, its season income
-- bonus and counselorSeasonGrowth per season gone by, so counselors stay a season's main sink as the camp grows.
function Economy.counselorCost(config: Config, hired: number, rebirths: number?): number
	assert(isWhole(hired), `hired must be a whole number >= 0, got {hired}`)
	local seasons = rebirths or 0
	assert(isWhole(seasons), `rebirths must be a whole number >= 0, got {seasons}`)
	local camp = Seasons.maxCabins(seasons) * (1 + seasons * config.rebirthBonus)
	return math.floor(
		config.counselorBaseCost * config.counselorGrowth ^ hired * config.counselorSeasonGrowth ^ seasons * camp
	)
end

-- Whether one more cabin may be bought: below the cap and, given the camp's rebirths, the next slot's site open this
-- season. Without rebirths only the cap is checked.
function Economy.canAddCabin(config: Config, cabins: number, rebirths: number?): boolean
	if cabins >= config.maxCabins then
		return false
	end
	if rebirths == nil then
		return true
	end
	local slot = Seasons.CABIN_SLOTS[cabins + 1]
	return slot ~= nil and Seasons.open(slot, rebirths)
end

-- Whether `owner` may buy activity `id` now; when not, why: "unknown", "owned", "locked" (its site's season has not
-- come) or "cash".
function Economy.canBuyActivity(_config: Config, owner: Owner, id: string): (boolean, string?)
	local activity = Economy.activity(id)
	if not activity then
		return false, "unknown"
	end
	if table.find(owner.activities, id) then
		return false, "owned"
	end
	if not Seasons.open(Sites.activitySite(id) :: string, owner.rebirths) then
		return false, "locked"
	end
	if owner.cash < activity.cost then
		return false, "cash"
	end
	return true, nil
end

function Economy.canHire(config: Config, hired: number): boolean
	return hired < config.maxCounselors
end

function Economy.capacity(config: Config, cabins: number): number
	return cabins * config.cabinCapacity
end

-- Income multiplier from rebirths and the 2x Cash game pass.
function Economy.incomeMultiplier(config: Config, rebirths: number, hasCash2x: boolean): number
	assert(isWhole(rebirths), `rebirths must be a whole number >= 0, got {rebirths}`)
	return (1 + rebirths * config.rebirthBonus) * (if hasCash2x then 2 else 1)
end

-- One-off fee a camper pays on arrival.
function Economy.fee(config: Config, stars: number, multiplier: number): number
	assertStars(stars)
	assertMultiplier(multiplier)
	return config.baseFee * (1 + config.feePerStar * stars) * multiplier
end

-- Cash per second from the campers currently present.
function Economy.tuitionPerSecond(config: Config, present: number, stars: number, multiplier: number): number
	assert(isWhole(present), `present must be a whole number >= 0, got {present}`)
	assertStars(stars)
	assertMultiplier(multiplier)
	return config.tuitionPerSecond * present * (1 + config.tuitionPerStar * stars) * multiplier
end

function Economy.incomePerMinute(config: Config, present: number, stars: number, multiplier: number): number
	return Economy.tuitionPerSecond(config, present, stars, multiplier) * 60
end

-- Cash a cash-pack purchase grants: a few minutes of income, never below the minimum.
function Economy.cashPackAmount(config: Config, incomePerMinute: number): number
	assert(
		incomePerMinute >= 0 and incomePerMinute < math.huge,
		`incomePerMinute must be >= 0 and finite, got {incomePerMinute}`
	)
	return math.max(config.cashPackMinimum, math.floor(incomePerMinute * config.cashPackMinutes))
end

-- Cash needed for the next rebirth after `rebirths` rebirths.
function Economy.rebirthCost(config: Config, rebirths: number): number
	assert(isWhole(rebirths), `rebirths must be a whole number >= 0, got {rebirths}`)
	return math.floor(config.rebirthBaseCost * config.rebirthGrowth ^ rebirths)
end

-- Whether `owner` may start the next season: the season's cash and every site of the current tier owned (what an old
-- save owns above its tier counts); after the last season, the cash alone.
function Economy.canStartSeason(config: Config, owner: Owner): boolean
	if owner.cash < Economy.rebirthCost(config, owner.rebirths) then
		return false
	end
	return Seasons.tierComplete(Seasons.ownedSites(owner.cabins, owner.activities), owner.rebirths)
end

return table.freeze(Economy)
