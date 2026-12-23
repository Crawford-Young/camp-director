--!strict
-- The three headless players: a row of knobs each (their delays and habits), the two orders any of them can buy in, and
-- what they see for sale. Pure. A player reads only what the HUD shows (CampState) and the price rules the HUD uses.

local Economy = require("../../src/shared/Economy")
local Pacing = require("../../src/shared/Pacing")
local Seasons = require("../../src/shared/Seasons")
local Sites = require("../../src/shared/Sites")

export type Order = "payback" | "cheapest"
export type Knobs = {
	noticeCash: number,
	shopPanel: number,
	tap: number,
	detour: number,
	noticeTrouble: number,
	goes: number,
	idleShare: number,
	shoesMinutes: number,
	first: "shop" | "trouble",
}
export type Seen = {
	cash: number,
	income: number, -- a minute
	multiplier: number,
	stars: number,
	campers: number,
	levels: { number },
	counselors: number,
	canHire: boolean,
	rebirths: number,
	activities: { string },
}
export type Offer = {
	key: string,
	kind: string, -- what the HUD sends, with `args`
	args: { any },
	action: string, -- the pad's prompt
	title: string,
	price: number,
	site: string?, -- the site it builds
	gain: number, -- dollars a second it should bring, roughly
}

-- What a player makes of one trouble: when it notices, whether it goes, and when it asks itself again.
type Mind = { at: number, goes: boolean?, again: number }
type Dice = (low: number, high: number) -> number

local Players = {}
local config = Economy.DEFAULT
local BED_SECONDS = Pacing.DEFAULTS.staySeconds + Pacing.DEFAULTS.bedHeldSeconds -- from one camper's fee to the next
local IDLE_EVERY = { 150, 450 } -- seconds from the end of one rest to the next
local ASK_AGAIN = 60 -- seconds until a missing camper left alone is thought of again

Players.ORDERS = table.freeze({ payback = "best payback first", cheapest = "cheapest first" })

-- Why each knob is there. Every number is a guess at a person, not a measurement.
Players.WHY = table.freeze({
	noticeCash = "seconds until they see that they can afford something: the cash is on screen, but nobody stares at it",
	shopPanel = "share of purchases made in the HUD's shop, which sells from anywhere; the rest are walked to the pad",
	tap = "seconds to open the shop and find the row, standing still",
	detour = "studs they walk for each one of the way, straight or by trail: wrong turns, trees, bumping into things",
	noticeTrouble = "seconds until they see the red ! or the fight in the camper list",
	goes = "chance they go for a fight, and for a missing camper each minute it is gone",
	idleShare = "share of the time they do nothing: looking round, chatting, out of the room",
	shoesMinutes = "they buy Trail Shoes once the price is this many minutes of income or less",
	first = "what a free player does when it can buy and a camper needs help too: shop, because a purchase takes seconds and a rescue a minute; or trouble",
})

local sharp: Knobs = {
	noticeCash = 2,
	shopPanel = 1,
	tap = 2,
	detour = 1,
	noticeTrouble = 3,
	goes = 1,
	idleShare = 0.02,
	shoesMinutes = 1,
	first = "shop",
}
local sloppy: Knobs = {
	noticeCash = 20,
	shopPanel = 0,
	tap = 6,
	detour = 1.3,
	noticeTrouble = 25,
	goes = 0.5,
	idleShare = 0.2,
	shoesMinutes = 3,
	first = "shop",
}
local middling: any = { first = "shop" }
for knob, value in sharp :: any do
	if type(value) == "number" then
		middling[knob] = (value + (sloppy :: any)[knob]) / 2
	end
end
Players.ROWS = table.freeze({ sharp = sharp, middling = middling :: Knobs, sloppy = sloppy })
Players.NAMES = table.freeze({ "sharp", "middling", "sloppy" })

local function sites(seen: Seen): { [string]: boolean }
	return Seasons.ownedSites(#seen.levels, seen.activities)
end

-- Whether the last season has every site, which ends the run (as Pacing.simulate's does).
function Players.finished(seen: Seen): boolean
	if Seasons.season(seen.rebirths) < Seasons.LAST then
		return false
	end
	local owned = sites(seen)
	for _, tier in Seasons.TIERS do
		for _, id in tier.sites do
			if not owned[id] then
				return false
			end
		end
	end
	return true
end

-- Everything open to buy, whatever the cash, cheapest first. The new season is among them once its tier is built.
function Players.offers(seen: Seen): { Offer }
	local offers: { Offer } = {}
	local starsNow = 1 + config.tuitionPerStar * seen.stars
	local bed = (config.tuitionPerSecond * starsNow + Economy.fee(config, seen.stars, 1) / BED_SECONDS)
		* seen.multiplier
	local star = config.tuitionPerSecond * config.tuitionPerStar * seen.campers * seen.multiplier

	local have: { [string]: boolean } = {}
	local needs: { [string]: boolean } = {}
	for _, id in seen.activities do
		have[id] = true
		needs[(Economy.activity(id) :: Economy.Activity).need] = true
	end
	local total = Seasons.activitiesTotal(seen.rebirths, have)
	for _, activity in Economy.ACTIVITIES do
		local site = Sites.activitySite(activity.id) :: string
		if not have[activity.id] and Seasons.open(site, seen.rebirths) then
			-- Two stars are shared out over the activities, and a need nothing filled is a third of happiness: one more.
			local stars = 2 / total + (if needs[activity.need] then 0 else 1)
			table.insert(offers, {
				key = activity.id,
				kind = "activity",
				args = { activity.id },
				action = "Build",
				title = activity.name,
				price = activity.cost,
				site = site,
				gain = stars * star,
			})
		end
	end
	local cabins = #seen.levels
	if Economy.canAddCabin(config, cabins, seen.rebirths) then
		table.insert(offers, {
			key = "cabin",
			kind = "cabin",
			args = { cabins + 1 },
			action = "Buy",
			title = "",
			price = Economy.cabinCost(config, cabins),
			site = Seasons.CABIN_SLOTS[cabins + 1],
			gain = Economy.beds(config, cabins + 1, 1) * bed,
		})
	end
	for slot, level in seen.levels do
		if Economy.canUpgrade(config, seen.levels, slot, seen.rebirths) then
			table.insert(offers, {
				key = `upgrade {slot}`,
				kind = "upgrade",
				args = { slot, level + 1 },
				action = "Upgrade",
				title = Seasons.siteName(Seasons.CABIN_SLOTS[slot]),
				price = Economy.upgradeCost(config, level),
				site = nil,
				gain = (Economy.beds(config, slot, level + 1) - Economy.beds(config, slot, level)) * bed,
			})
		end
	end
	if seen.canHire then
		table.insert(offers, {
			key = "counselor",
			kind = "counselor",
			args = { seen.counselors + 1 },
			action = "Hire",
			title = "Counselor",
			price = Economy.counselorCost(config, seen.counselors, seen.rebirths),
			site = nil,
			-- An unwatched camper slips away within 4 minutes of a 12-minute stay: a watch is worth the other two thirds.
			gain = config.counselorSupervises * bed * 2 / 3,
		})
	end
	if Seasons.season(seen.rebirths) < Seasons.LAST and Seasons.tierComplete(sites(seen), seen.rebirths) then
		table.insert(offers, {
			key = "season",
			kind = "rebirth",
			args = {},
			action = "Start (resets camp)",
			title = "New Season",
			price = Economy.rebirthCost(config, seen.rebirths),
			site = nil,
			gain = 0,
		})
	end
	local order: { [string]: number } = {}
	for i, offer in offers do
		order[offer.key] = i
	end
	table.sort(offers, function(a, b)
		if a.price ~= b.price then
			return a.price < b.price
		end
		return order[a.key] < order[b.key]
	end)
	return offers
end

-- Whether the season can't end without it: its tier's sites, and in the last season every site. The cabins below a
-- needed one come with it, because slots are bought in order.
local function needed(seen: Seen, offer: Offer): boolean
	if not offer.site then
		return offer.key == "season"
	end
	local season = Seasons.season(seen.rebirths)
	if season >= Seasons.LAST or Seasons.tierOf(offer.site) == season then
		return true
	end
	return offer.key == "cabin" and #seen.levels < Seasons.maxCabins(seen.rebirths)
end

-- The thing whose cost comes back soonest, leaving out what won't pay for itself before the season can end.
local function byPayback(seen: Seen, offers: { Offer }): Offer?
	local left = if Seasons.season(seen.rebirths) < Seasons.LAST then Economy.rebirthCost(config, seen.rebirths) else 0
	for _, offer in offers do
		left += if needed(seen, offer) and offer.key ~= "season" then offer.price else 0
	end
	local seconds = math.max(left - seen.cash, 0) / math.max(seen.income / 60, 0.01)
	local best: Offer? = nil
	local soonest = math.huge
	for _, offer in offers do
		local payback = if offer.gain > 0 then offer.price / offer.gain else 1e12 + offer.price
		if (needed(seen, offer) or payback < seconds) and payback < soonest then
			best, soonest = offer, payback
		end
	end
	return best or offers[1]
end

-- What a free player does next, given whether it knows of a trouble to go to and has a purchase to make.
function Players.next(first: string, trouble: boolean, sale: boolean): string?
	if trouble and (first == "trouble" or not sale) then
		return "trouble"
	end
	return if sale then "shop" else nil
end

-- Whether the player can know of a trouble: a fight or a missing camper is in the camper list, but one slipping away (a
-- "stray") shows only by its prompt, within reach of it. `noticed`: it saw this one before.
function Players.knows(kind: string, noticed: boolean, inReach: boolean): boolean
	return kind ~= "stray" or noticed or inReach
end

-- `seconds`, give or take half.
function Players.around(seconds: number, dice: Dice): number
	return seconds * dice(0.5, 1.5)
end

-- Whether the player goes for a trouble it can know of: only once it noticed, and by one throw of the dice (one a
-- minute for a missing camper). `minds` keeps what it made of each trouble, by `key`.
function Players.goes(minds: { [any]: Mind }, key: any, kind: string, now: number, knobs: Knobs, dice: Dice): boolean
	local mind = minds[key]
	if not mind then
		mind = { at = now + Players.around(knobs.noticeTrouble, dice), again = 0 }
		minds[key] = mind
	end
	if now < mind.at then
		return false
	end
	if mind.goes == nil or (kind == "missing" and not mind.goes and now >= mind.again) then
		mind.goes = dice(0, 1) < knobs.goes
		mind.again = now + ASK_AGAIN
	end
	return mind.goes == true
end

-- When the next rest is due, and when one started now ends (nil: not due, or it never rests). A rest is as long as
-- makes it idleShare of the time, between the rests' own spacing.
function Players.restDue(now: number, dice: Dice): number
	return now + dice(IDLE_EVERY[1], IDLE_EVERY[2])
end
function Players.rest(knobs: Knobs, now: number, due: number, dice: Dice): number?
	if now < due or knobs.idleShare == 0 then
		return nil
	end
	local between = (IDLE_EVERY[1] + IDLE_EVERY[2]) / 2
	return now + Players.around(between * knobs.idleShare / (1 - knobs.idleShare), dice)
end

-- What to do about a prompt `off` studs away that asks to be held `seconds` within `reach`: walk to it, hold it, or it
-- is done. They start a stud inside its reach, and over again when it moves out of it.
function Players.hold(job: any, now: number, seconds: number, off: number, reach: number): "walk" | "hold" | "done"
	if job.holdEnds and off <= reach then
		return if now >= job.holdEnds then "done" else "hold"
	end
	job.holdEnds = if off <= reach - 1 then now + seconds else nil
	return if job.holdEnds then "hold" else "walk"
end

-- What the player saves for now.
function Players.choose(order: Order, seen: Seen, offers: { Offer }): Offer?
	for _, offer in offers do
		if offer.key == "season" and offer.price <= seen.cash then
			return offer
		end
	end
	return if order == "payback" then byPayback(seen, offers) else offers[1]
end

return table.freeze(Players)
