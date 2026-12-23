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
	lodgeBeds: { number }, -- a lodge's beds at each level
	lodgeUpgradeCosts: { number }, -- cost of a lodge's levels 2, 3 and 4
	cabinBeds: number, -- a small cabin's beds; it has no levels
	counselorBaseCost: number, -- cost of the first counselor
	counselorGrowth: number, -- each further counselor costs this many times the previous one
	counselorSupervises: number, -- campers one counselor supervises
	baseFee: number, -- arrival fee at 0 stars
	feePerStar: number, -- fee = baseFee * (1 + feePerStar * stars) * multiplier
	tuitionPerSecond: number, -- per present camper at 0 stars
	tuitionPerStar: number, -- tuition scales by (1 + tuitionPerStar * stars)
	rebirthBaseCost: number, -- cash needed for the first rebirth
	rebirthGrowth: number, -- each rebirth costs this many times the previous one
	rebirthBonus: number, -- income bonus per rebirth (0.8 = +80%)
	cashPackMinutes: number, -- minutes of income a cash pack pays
	cashPackStars: number, -- the rating those minutes are taken at
	cashPackMinimum: number, -- a cash pack never pays less than this
}

export type Activity = { id: string, name: string, need: "fun" | "food" | "rest", cost: number }
-- What the season rules read of a save profile (SaveData.Profile has these and more).
export type Owner = { cash: number, rebirths: number, cabinLevels: { number }, activities: { string } }

local Economy = {}

Economy.DEFAULT = table.freeze({
	startingCash = 100,
	startingCabins = 1,
	maxCabins = 12,
	cabinBaseCost = 125,
	cabinGrowth = 2,
	lodgeBeds = table.freeze({ 4, 8, 12, 16 }),
	lodgeUpgradeCosts = table.freeze({ 4_000, 9_000, 22_000 }),
	cabinBeds = 3,
	counselorBaseCost = 1_600,
	counselorGrowth = 1.02,
	counselorSupervises = 3,
	baseFee = 5,
	feePerStar = 1,
	tuitionPerSecond = 0.47,
	tuitionPerStar = 0.2,
	rebirthBaseCost = 2_800,
	rebirthGrowth = 2.65,
	rebirthBonus = 0.8,
	cashPackMinutes = 10,
	cashPackStars = 3,
	cashPackMinimum = 250,
}) :: Config

Economy.ACTIVITIES = table.freeze({
	table.freeze({ id = "messHall", name = "Mess Hall", need = "food", cost = 25 }),
	table.freeze({ id = "hammocks", name = "Hammock Grove", need = "rest", cost = 300 }),
	table.freeze({ id = "campfire", name = "Campfire Ring", need = "fun", cost = 900 }),
	table.freeze({ id = "craftHut", name = "Arts & Crafts", need = "fun", cost = 1_400 }),
	table.freeze({ id = "snackShack", name = "Snack Shack", need = "food", cost = 1_000 }),
	table.freeze({ id = "stargazing", name = "Stargazing Deck", need = "rest", cost = 175_000 }),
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

-- Cost of the next counselor when `hired` are already hired, after `rebirths` new seasons. Staff are rehired every
-- season at wages in step with the camp's income: times the cabin slots its open tiers hold and its season income bonus.
function Economy.counselorCost(config: Config, hired: number, rebirths: number): number
	assert(isWhole(hired), `hired must be a whole number >= 0, got {hired}`)
	assert(isWhole(rebirths), `rebirths must be a whole number >= 0, got {rebirths}`)
	local camp = Seasons.maxCabins(rebirths) * Economy.incomeMultiplier(config, rebirths, false)
	return math.floor(config.counselorBaseCost * config.counselorGrowth ^ hired * camp)
end

-- Whether one more cabin may be bought: below the cap, and the next slot's site open this season.
function Economy.canAddCabin(config: Config, cabins: number, rebirths: number): boolean
	if cabins >= config.maxCabins then
		return false
	end
	local slot = Seasons.CABIN_SLOTS[cabins + 1]
	return slot ~= nil and Seasons.open(slot, rebirths)
end

local function isLodge(slot: number): boolean
	local id = Seasons.CABIN_SLOTS[slot]
	return id ~= nil and Sites.shellKind(id) == "lodge"
end

-- Beds of cabin slot `slot` at `level`: a lodge's grow with it, a small cabin's never change.
function Economy.beds(config: Config, slot: number, level: number): number
	return if isLodge(slot) then config.lodgeBeds[level] else config.cabinBeds
end

-- Every cabin slot at its top level: the full camp.
function Economy.fullLevels(config: Config): { number }
	local levels: { number } = {}
	for slot in Seasons.CABIN_SLOTS do
		levels[slot] = if isLodge(slot) then #config.lodgeBeds else 1
	end
	return levels
end

-- Beds of each owned cabin slot, from their levels in slot order.
function Economy.slotBeds(config: Config, levels: { number }): { number }
	local beds: { number } = {}
	for slot, level in levels do
		beds[slot] = Economy.beds(config, slot, level)
	end
	return beds
end

-- Beds in the whole camp.
function Economy.capacity(config: Config, levels: { number }): number
	local total = 0
	for _, beds in Economy.slotBeds(config, levels) do
		total += beds
	end
	return total
end

-- Cost of raising a lodge from `level` to the next.
function Economy.upgradeCost(config: Config, level: number): number
	return config.lodgeUpgradeCosts[level]
end

-- Whether cabin slot `slot` may go up a level: an owned lodge below the top, one level opening each season. A level
-- above the season (an old save's) is kept, and goes on once its season comes.
function Economy.canUpgrade(config: Config, levels: { number }, slot: number, rebirths: number): boolean
	local level = levels[slot]
	return level ~= nil and isLodge(slot) and level < #config.lodgeBeds and level < Seasons.season(rebirths)
end

-- Whether `owner` may buy activity `id` now; when not, why: "unknown", "owned", "locked" (its site's season has not
-- come) or "cash".
function Economy.canBuyActivity(owner: Owner, id: string): (boolean, string?)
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

-- The most counselors a camp of `beds` beds can use: enough to watch every bed. One more would watch nobody.
function Economy.maxCounselors(config: Config, beds: number): number
	return math.ceil(beds / config.counselorSupervises)
end

-- Whether a camp can hire another; `headCounselor` is the game pass's extra counselor, who watches campers too.
function Economy.canHire(config: Config, hired: number, beds: number, headCounselor: boolean): boolean
	return hired + (if headCounselor then 1 else 0) < Economy.maxCounselors(config, beds)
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

-- Cash a cash-pack purchase grants: a few minutes of what the buyer's own camp earns with every bed full, never below
-- the minimum. It reads the buyer's save and not the camp of the moment, so the price button, a late receipt and a
-- change of director all give the same figure.
function Economy.cashPackAmount(config: Config, cabinLevels: { number }, multiplier: number): number
	local beds = Economy.capacity(config, cabinLevels)
	local incomePerMinute = Economy.incomePerMinute(config, beds, config.cashPackStars, multiplier)
	return math.max(config.cashPackMinimum, math.floor(incomePerMinute * config.cashPackMinutes))
end

-- Cash needed for the next rebirth after `rebirths` rebirths: rebirthGrowth times the last one while it opens a tier.
-- Once every tier is open the camp earns more only through its season bonus, so the price rises in step with that.
function Economy.rebirthCost(config: Config, rebirths: number): number
	assert(isWhole(rebirths), `rebirths must be a whole number >= 0, got {rebirths}`)
	local opening = math.min(rebirths, Seasons.LAST - 2) -- the rebirth that opens the last tier
	local risen = Economy.incomeMultiplier(config, rebirths, false) / Economy.incomeMultiplier(config, opening, false)
	return math.floor(config.rebirthBaseCost * config.rebirthGrowth ^ opening * risen)
end

-- Whether `owner` may start the next season: the season's cash and every site of the current tier owned (what an old
-- save owns above its tier counts); after the last season, the cash alone.
function Economy.canStartSeason(config: Config, owner: Owner): boolean
	if owner.cash < Economy.rebirthCost(config, owner.rebirths) then
		return false
	end
	return Seasons.tierComplete(Seasons.ownedSites(#owner.cabinLevels, owner.activities), owner.rebirths)
end

return table.freeze(Economy)
