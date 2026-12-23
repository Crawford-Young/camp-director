--!strict
-- What one season took, added up as it is played. It only counts: no player reads it. Pure.

export type Shown = {
	cash: number,
	stars: number, -- half stars, as the HUD shows them
	present: number, -- campers who pay
	missing: number,
	beds: number,
}
type Sites = { [string]: boolean }

local Book = {}
Book.__index = Book

-- `before`: the sites owned as the last season ended. The caller adds to `count` itself.
function Book.new(season: number, now: number, before: Sites): any
	return setmetatable({
		season = season,
		started = now,
		before = before,
		count = {
			purchases = 0,
			hired = 0,
			lost = 0,
			broughtBack = 0,
			calledBack = 0,
			fights = 0,
			brokeUp = 0,
			counselorBrokeUp = 0,
			stormedOff = 0,
			arrivals = 0,
			walkPads = 0,
			walkTroubles = 0,
		},
		bought = {},
		boughtAt = now, -- the last purchase
		cash = {}, -- at every tick since
		rebuy = 0,
		backAfter = if next(before) then nil else 0, -- minutes until every site in `before` was owned again
		ticks = 0,
		starTicks = {},
		lowest = 5,
		missing = 0,
		present = 0,
		beds = 0,
	}, Book)
end

function Book.tick(self: any, now: number, shown: Shown)
	self.ticks += 1
	self.starTicks[shown.stars] = (self.starTicks[shown.stars] or 0) + 1
	self.lowest = math.min(self.lowest, shown.stars)
	self.missing += shown.missing
	self.present += shown.present
	self.beds += shown.beds
	table.insert(self.cash, { at = now, cash = shown.cash })
end

-- A purchase, called `name` in the report. Its wait runs from the one before it; the part for money ends at the first
-- tick whose cash covered it, and the rest is the player's.
function Book.buy(self: any, now: number, offer: { key: string, price: number, site: string? }, name: string)
	local wait = (now - self.boughtAt) / 60
	local money: number? = nil
	for _, tick in self.cash do
		if tick.cash >= offer.price then
			money = (tick.at - self.boughtAt) / 60
			break
		end
	end
	assert(money, `{name} was bought for {offer.price} with no tick that had it`)
	table.insert(self.bought, {
		key = name,
		at = (now - self.started) / 60,
		price = offer.price,
		wait = wait,
		money = money,
	})
	self.count.purchases += 1
	self.count.hired += if offer.key == "counselor" then 1 else 0
	self.rebuy += if offer.site and self.before[offer.site] then wait else 0
	self.boughtAt, self.cash = now, {}
end

-- The sites the HUD shows owned, in the season it shows.
function Book.owned(self: any, now: number, season: number, owned: Sites)
	if self.backAfter or season ~= self.season then
		return
	end
	for id in self.before do
		if not owned[id] then
			return
		end
	end
	self.backAfter = (now - self.started) / 60
end

-- The season's row in the report. `done`: it was finished, not stopped.
function Book.close(self: any, now: number, done: boolean): any
	local minutes = (now - self.started) / 60
	local row: any = table.clone(self.count)
	row.season, row.done, row.minutes, row.bought = self.season, done, minutes, self.bought
	row.longestWait, row.longestWaitFor, row.moneyWait, row.moneyWaitFor = 0, "", 0, ""
	for _, purchase in self.bought do
		if purchase.wait > row.longestWait then
			row.longestWait, row.longestWaitFor = purchase.wait, purchase.key
		end
		if purchase.money > row.moneyWait then
			row.moneyWait, row.moneyWaitFor = purchase.money, purchase.key
		end
	end
	-- Two meanings, never mixed: the share of the season spent waiting for sites owned before, and the share during which
	-- any of them was still missing (Pacing's rebuildMinutes; all of it when one never came back).
	local whole = math.max(minutes, 1e-9)
	row.rebuyShare = self.rebuy / whole
	row.missingShare = (self.backAfter or whole) / whole
	local half, seen = 0, self.starTicks[0] or 0 -- the median of the half stars shown
	while seen * 2 < self.ticks do
		half += 0.5
		seen += self.starTicks[half] or 0
	end
	row.stars, row.lowest = half, self.lowest
	row.missing = self.missing / math.max(self.ticks, 1)
	row.bedCount = self.beds / math.max(self.ticks, 1)
	row.bedsPaid = self.present / math.max(self.beds, 1)
	return row
end

return table.freeze(Book)
