--!strict
-- Pure camp economy math and the activity catalog: no Roblox APIs, so Lune tests it outside Studio.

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

local Economy = {}

Economy.DEFAULT = table.freeze({
	startingCash = 200,
	startingCabins = 1,
	maxCabins = 12,
	cabinBaseCost = 40,
	cabinGrowth = 1.55,
	cabinCapacity = 4,
	maxCounselors = 10,
	counselorBaseCost = 120,
	counselorGrowth = 1.6,
	counselorSupervises = 3,
	baseFee = 5,
	feePerStar = 1,
	tuitionPerSecond = 0.5,
	tuitionPerStar = 0.2,
	rebirthBaseCost = 5_000,
	rebirthGrowth = 3,
	rebirthBonus = 0.5,
	cashPackMinutes = 10,
	cashPackMinimum = 250,
}) :: Config

Economy.ACTIVITIES = table.freeze({
	table.freeze({ id = "messHall", name = "Mess Hall", need = "food", cost = 25 }),
	table.freeze({ id = "hammocks", name = "Hammock Grove", need = "rest", cost = 75 }),
	table.freeze({ id = "campfire", name = "Campfire Ring", need = "fun", cost = 150 }),
	table.freeze({ id = "craftHut", name = "Arts & Crafts", need = "fun", cost = 600 }),
	table.freeze({ id = "snackShack", name = "Snack Shack", need = "food", cost = 2_000 }),
	table.freeze({ id = "stargazing", name = "Stargazing Deck", need = "rest", cost = 6_000 }),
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

-- Cost of the next counselor when `hired` are already hired.
function Economy.counselorCost(config: Config, hired: number): number
	assert(isWhole(hired), `hired must be a whole number >= 0, got {hired}`)
	return math.floor(config.counselorBaseCost * config.counselorGrowth ^ hired)
end

function Economy.canAddCabin(config: Config, cabins: number): boolean
	return cabins < config.maxCabins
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

return table.freeze(Economy)
