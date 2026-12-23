--!nocheck
-- The headless players of tests/bots: their knobs and habits, what they see for sale and pick, how they walk, how a
-- season is counted and the report adds up, and a few minutes of a real camp, so they can't rot between full runs
-- (`just season-bots`). The real run checks rules and ranges only: any new random draw in the server changes what a seed
-- plays. Not --!strict: the stand-ins take any property.

local Book = require("./bots/book")
local Economy = require("../src/shared/Economy")
local Fights = require("../src/shared/Fights")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Legs = require("./bots/legs")
local MissingRules = require("../src/shared/MissingRules")
local Options = require("./bots/options")
local Pacing = require("../src/shared/Pacing")
local Play = require("./bots/play")
local Players = require("./bots/players")
local Report = require("./bots/report")
local Roblox = require("./roblox")
local Routes = require("../src/shared/Routes")
local SaveData = require("../src/shared/SaveData")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")
local Speed = require("../src/shared/Speed")
local Spots = require("../src/shared/Spots")
local Switches = require("./bots/switches")
local process = require("@lune/process")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local function camp(changes)
	local seen = {
		cash = 0,
		income = 60,
		multiplier = 1,
		stars = 3,
		campers = 4,
		levels = { 1 },
		counselors = 0,
		canHire = true,
		rebirths = 0,
		activities = {},
	}
	for key, value in changes or {} do
		seen[key] = value
	end
	return seen
end
local function keys(offers)
	local list = {}
	for _, offer in offers do
		table.insert(list, offer.key)
	end
	return list
end
-- A die that always lands `share` of the way from low to high.
local function die(share)
	return function(low, high)
		return low + (high - low) * share
	end
end

-- What `make` gives, made when a spec first asks: an error in a run fails the specs that use it, not the whole suite.
local function once(make)
	local made
	return function()
		made = made or table.pack(pcall(make))
		if not made[1] then
			error(made[2], 0)
		end
		return table.unpack(made, 2, made.n)
	end
end

describe("bots: players", function()
	it("gives every knob a reason, and middling half of each number between sharp's and sloppy's", function()
		for knob in Players.ROWS.sharp do
			expect(`{knob} {type(Players.WHY[knob])}`).toBe(`{knob} string`)
			local sharp, middling, sloppy =
				Players.ROWS.sharp[knob], Players.ROWS.middling[knob], Players.ROWS.sloppy[knob]
			if type(sharp) == "number" then
				expect(middling).toBeCloseTo((sharp + sloppy) / 2, 1e-9)
			else
				expect({ middling, sloppy }).toEqual({ sharp, sharp })
			end
		end
	end)

	-- The keys in order of name, once their prices are seen to rise: which one is cheaper is the prices' business.
	local function rising(offers)
		for i = 2, #offers do
			expect(offers[i].price >= offers[i - 1].price).toBe(true)
		end
		local list = keys(offers)
		table.sort(list)
		return list
	end

	it("sees what the season's shop shows, cheapest first", function()
		expect(rising(Players.offers(camp()))).toEqual({ "campfire", "counselor", "hammocks", "messHall" })
		expect(rising(Players.offers(camp({ rebirths = 1, canHire = false })))).toEqual({
			"cabin",
			"campfire",
			"craftHut",
			"hammocks",
			"messHall",
			"snackShack",
			"soccer",
			"upgrade 1",
		})
	end)

	it("offers the new season once its tier is built, never in the last season", function()
		local built = { "messHall", "hammocks", "campfire" }
		expect(rising(Players.offers(camp({ activities = built })))).toEqual({ "counselor", "season" })
		local all = {}
		for _, activity in Economy.ACTIVITIES do
			table.insert(all, activity.id)
		end
		local done = camp({ rebirths = 5, activities = all, levels = Economy.fullLevels(config), canHire = false })
		expect(keys(Players.offers(done))).toEqual({})
		expect(Players.finished(done)).toBe(true)
		expect(Players.finished(camp({ rebirths = 5, activities = all }))).toBe(false)
	end)

	it("buys the cheapest first, or what pays for itself soonest", function()
		-- 5000 for 1 a second pays back in 5000 s, 6000 for 10 a second in 600.
		local seen = camp()
		local offers = {
			{ key = "slow", price = 5000, gain = 1, site = "hammocks" },
			{ key = "fast", price = 6000, gain = 10, site = "campfire_ring" },
		}
		expect(Players.choose("cheapest", seen, offers).key).toBe("slow")
		expect(Players.choose("payback", seen, offers).key).toBe("fast")
	end)

	it("leaves out what won't pay for itself this season, but never what the season needs", function()
		-- The season is its own price and the hammocks' away. The upgrade pays back in 600 s, the hammocks in 3000.
		local left = Economy.rebirthCost(config, 0) + 300
		local offers = {
			{ key = "upgrade 1", price = 600, gain = 1 },
			{ key = "hammocks", price = 300, gain = 0.1, site = "hammocks" },
		}
		expect(Players.choose("payback", camp({ income = left / 20 }), offers).key).toBe("upgrade 1") -- 20 minutes to go
		expect(Players.choose("payback", camp({ income = left / 5 }), offers).key).toBe("hammocks") -- 5 minutes to go
	end)

	it("counts on a bed's tuition and fee, for a new cabin as for an upgrade", function()
		-- One bed's income at 3 stars, and its fee once a stay and the hold after it.
		local bed = Economy.incomePerMinute(config, 1, 3, 1.8) / 60
			+ Economy.fee(config, 3, 1.8) / (Pacing.DEFAULTS.staySeconds + Pacing.DEFAULTS.bedHeldSeconds)
		local found = {}
		for _, offer in Players.offers(camp({ rebirths = 1, multiplier = 1.8 })) do
			found[offer.key] = offer.gain
		end
		expect(found.cabin).toBeCloseTo(Economy.beds(config, 2, 1) * bed, 1e-6)
		local more = Economy.beds(config, 1, 2) - Economy.beds(config, 1, 1)
		expect(more > 0).toBe(true)
		expect(found["upgrade 1"]).toBeCloseTo(more * bed, 1e-6)
	end)

	it("guesses a counselor's gain below that of the beds it watches", function()
		local gain = {}
		local seen = camp({ rebirths = 1, levels = { 1 } })
		for _, offer in Players.offers(seen) do
			gain[offer.key] = offer.gain
		end
		-- A cabin's worth a bed, times the beds a counselor watches, times the two thirds of a stay they'd be lost for.
		local beds = Economy.beds(config, 2, 1)
		expect(gain.counselor).toBeCloseTo(gain.cabin / beds * config.counselorSupervises * 2 / 3, 1e-9)
	end)

	it("starts the season as soon as it can, whatever the order", function()
		local seen =
			camp({ activities = { "messHall", "hammocks", "campfire" }, cash = Economy.rebirthCost(config, 0) })
		for order in Players.ORDERS do
			expect(Players.choose(order, seen, Players.offers(seen)).key).toBe("season")
		end
	end)
end)

describe("bots: what a free player does", function()
	it("shops first or helps first, by its knob, and rests only when there is neither", function()
		expect(Players.next("shop", true, true)).toBe("shop")
		expect(Players.next("trouble", true, true)).toBe("trouble")
		for _, first in { "shop", "trouble" } do
			expect(Players.next(first, true, false)).toBe("trouble")
			expect(Players.next(first, false, true)).toBe("shop")
			expect(Players.next(first, false, false)).toBe(nil)
		end
	end)

	it("knows of fights and missing campers from the list, but of a stray only within its prompt's reach", function()
		expect(Players.knows("fight", false, false)).toBe(true)
		expect(Players.knows("missing", false, false)).toBe(true)
		expect(Players.knows("stray", false, false)).toBe(false)
		expect(Players.knows("stray", false, true)).toBe(true)
		expect(Players.knows("stray", true, false)).toBe(true) -- seen before
	end)

	it("goes for a trouble once it has noticed it, if the dice say so", function()
		local knobs = { noticeTrouble = 10, goes = 0.5 }
		local minds = {}
		-- Noticed after 5 to 15 s, 9 on these dice.
		expect(Players.goes(minds, "a", "fight", 100, knobs, die(0.4))).toBe(false)
		expect(Players.goes(minds, "a", "fight", 108.5, knobs, die(0.4))).toBe(false)
		expect(Players.goes(minds, "a", "fight", 109, knobs, die(0.4))).toBe(true)
	end)

	it("leaves a fight alone for good, but asks itself again about a missing camper each minute", function()
		local knobs = { noticeTrouble = 0, goes = 0.5 }
		local minds = {}
		for _, kind in { "fight", "missing" } do
			expect(Players.goes(minds, kind, kind, 0, knobs, die(0.6))).toBe(false)
			expect(Players.goes(minds, kind, kind, 59, knobs, die(0.4))).toBe(false)
			expect(Players.goes(minds, kind, kind, 60, knobs, die(0.4))).toBe(kind == "missing")
		end
	end)

	it("rests for its share of the time, when a rest is due", function()
		-- A rest is due every 300 s on the middle of the dice: 100 s of rest to each 300 of play is a quarter.
		expect(Players.restDue(50, die(0.5))).toBe(350)
		expect(Players.rest({ idleShare = 0.25 }, 350, 350, die(0.5))).toBe(450)
		expect(Players.rest({ idleShare = 0.25 }, 349, 350, die(0.5))).toBe(nil)
		expect(Players.rest({ idleShare = 0 }, 350, 350, die(0.5))).toBe(nil)
	end)

	it("holds a prompt as long as it asks, from well inside its reach, and starts over when it walked off", function()
		local job = {}
		expect(Players.hold(job, 10, 2, 9.5, 10)).toBe("walk")
		expect(Players.hold(job, 11, 2, 9, 10)).toBe("hold")
		expect(Players.hold(job, 12.5, 2, 9, 10)).toBe("hold")
		expect(Players.hold(job, 13, 2, 10, 10)).toBe("done")
		job = {}
		expect(Players.hold(job, 20, 2, 5, 10)).toBe("hold")
		expect(Players.hold(job, 21, 2, 10.5, 10)).toBe("walk")
		expect(Players.hold(job, 22, 2, 5, 10)).toBe("hold")
		expect(Players.hold(job, 23, 2, 5, 10)).toBe("hold")
		expect(Players.hold(job, 24, 2, 5, 10)).toBe("done")
	end)
end)

describe("bots: legs", function()
	it("stands on the dock's boards, not on the lake bed under them", function()
		local x, z = -62.9, -52.9
		expect(Spots.siteAt(x, z)).toBe("waterfront_dock")
		expect(Legs.floor(x, z)).toBe(Spots.floor("waterfront_dock", x, z))
		expect(Legs.floor(x, z) > Heightmap.height(x, z) + 10).toBe(true)
		local green = Sites.SPAWN
		expect(Legs.floor(green.x, green.z)).toBeCloseTo(Heightmap.height(green.x, green.z), 1e-6)
	end)

	it("walks a route at a speed and stops at its end", function()
		local legs = Legs.new(0, 0, 1)
		legs:go({ { x = 3, z = 0 }, { x = 3, z = 4 } })
		legs:step(5)
		expect({ legs.x, legs.z, legs.walking }).toEqual({ 3, 2, true })
		legs:step(5)
		expect({ legs.x, legs.z, legs.walking }).toEqual({ 3, 4, false })
		expect(legs.walked).toBeCloseTo(7, 1e-9)
	end)

	it("gets less far by its detour", function()
		local legs = Legs.new(0, 0, 1.25)
		legs:go({ { x = 100, z = 0 } })
		legs:step(10)
		expect(legs.x).toBeCloseTo(8, 1e-9)
	end)

	it("measures how far off something is from the chest, height and all", function()
		local green = Sites.SPAWN
		local legs, chest = Legs.new(green.x, green.z, 1), Heightmap.height(green.x, green.z) + 3
		expect(legs:off({ X = green.x + 3, Y = chest, Z = green.z + 4 })).toBeCloseTo(5, 1e-6)
		expect(legs:off({ X = green.x, Y = chest + 12, Z = green.z })).toBeCloseTo(12, 1e-6)
	end)

	it("goes straight over open ground only: not through water, a building or up a bank too steep to walk", function()
		local function clear(a, b)
			return Legs.clear(a.x, a.z, b.x, b.z)
		end
		local function at(id, dx, dz)
			for _, site in Sites.all() do
				if site.id == id then
					return { x = site.x + dx, z = site.z + dz }
				end
			end
			error(`no site {id}`)
		end
		-- Across the soccer pitch, which is for sale or built but never in the way.
		expect(clear(at("soccer_pitch", -40, 20), at("soccer_pitch", 40, -20))).toBe(true)
		-- The lodge and the mess hall between two dry points beside them.
		expect(clear(at("lodge_1", -24, 0), at("lodge_1", 24, 0))).toBe(false)
		expect(clear(at("mess_hall", 0, -30), at("mess_hall", 0, 30))).toBe(false)
		-- The river, between two dry banks.
		local bank, far = { x = -150, z = -140 }, { x = -110, z = -140 }
		expect({ Heightmap.water(bank.x, bank.z), Heightmap.water(far.x, far.z) }).toEqual({})
		expect(clear(bank, far)).toBe(false)
		-- The terrace's bank, dry and empty, steeper than 1:1.
		expect(clear({ x = -70, z = 130 }, { x = -30, z = 130 })).toBe(false)
		expect(Legs.clear(-70, 130, -30, 130, true)).toBe(true)
		expect(Legs.clear(bank.x, bank.z, far.x, far.z, true)).toBe(false)
	end)

	it("cuts the trail's corners, and follows it where the straight line isn't clear", function()
		local from = Sites.SPAWN
		local shorter, steep = 0, 0
		for _, id in { "soccer_pitch", "archery", "stargazing", "waterslide" } do
			local to = Routes.stop(id)
			local trail = Routes.path(from.x, from.z, to.x, to.z)
			local route = Legs.route(from.x, from.z, to.x, to.z)
			expect({ route[#route].x, route[#route].z }).toEqual({ trail[#trail].x, trail[#trail].z })
			expect(Routes.length(Legs.route(from.x, from.z, to.x, to.z, "trails"))).toBe(Routes.length(trail))
			local on = {}
			for i, point in trail do
				on[`{point.x},{point.z}`] = i
			end
			for i = 2, #route do
				local a, b = route[i - 1], route[i]
				local along = on[`{b.x},{b.z}`] - on[`{a.x},{a.z}`]
				expect(along == 1 or Legs.clear(a.x, a.z, b.x, b.z)).toBe(true)
			end
			shorter += Routes.length(trail) - Routes.length(route)
			steep += Routes.length(route) - Routes.length(Legs.route(from.x, from.z, to.x, to.z, "banks"))
		end
		expect({ shorter > 50, steep > 50 }).toEqual({ true, true })
	end)
end)

describe("bots: a long slope", function()
	it("is as walkable as its steepest step", function()
		-- 7 studs down over 30: far more than one step may drop, but never in one step.
		expect(Heightmap.drawn(0, -170) - Heightmap.drawn(0, -140) > 5).toBe(true)
		expect(Legs.clear(0, -170, 0, -140)).toBe(true)
	end)
end)

describe("bots: a season's book", function()
	local shown = { cash = 0, stars = 3, present = 3, missing = 1, beds = 4 }
	local function tick(book, now, changes)
		local at = table.clone(shown)
		for key, value in changes do
			at[key] = value
		end
		book:tick(now, at)
	end
	local soccer = { key = "soccer", price = 100, site = "soccer_pitch" }

	it("tells the wait for money from the whole wait, each from the purchase before", function()
		local book = Book.new(1, 0, {})
		for i = 1, 5 do -- 25 a minute: 100 is there after 4 minutes, spent after 5
			tick(book, i * 60, { cash = i * 25 })
		end
		book:buy(300, soccer, "soccer")
		tick(book, 360, { cash = 100 })
		tick(book, 420, { cash = 200 })
		book:buy(420, soccer, "soccer")
		local row = book:close(600, true)
		expect({ row.bought[1].wait, row.bought[1].money }).toEqual({ 5, 4 })
		expect({ row.bought[2].wait, row.bought[2].money }).toEqual({ 2, 1 })
		expect({ row.longestWait, row.moneyWait, row.moneyWaitFor }).toEqual({ 5, 4, "soccer" })
		expect({ row.minutes, row.purchases, row.done }).toEqual({ 10, 2, true })
	end)

	it("stops at a purchase the cash never covered", function()
		local book = Book.new(1, 0, {})
		tick(book, 60, { cash = 99 })
		expect((pcall(book.buy, book, 60, soccer, "soccer"))).toBe(false)
	end)

	it(
		"counts as rebuying only the waits for sites owned before, and as unbuilt the time until all are back",
		function()
			local book = Book.new(2, 0, { soccer_pitch = true, hammocks = true })
			tick(book, 60, { cash = 1000 })
			book:buy(60, { key = "archery", price = 100, site = "archery" }, "archery")
			tick(book, 180, { cash = 1000 })
			book:buy(180, soccer, "soccer")
			book:owned(180, 1, { soccer_pitch = true, hammocks = true }) -- the HUD still shows last season
			book:owned(240, 2, { soccer_pitch = true })
			book:owned(300, 2, { soccer_pitch = true, hammocks = true })
			book:owned(360, 2, { soccer_pitch = true, hammocks = true })
			local row = book:close(600, true)
			expect(row.rebuyShare).toBeCloseTo(0.2, 1e-9)
			expect(row.missingShare).toBeCloseTo(0.5, 1e-9)
			expect(Book.new(2, 0, { hammocks = true }):close(600, true).missingShare).toBe(1)
			expect(Book.new(1, 0, {}):close(600, true).missingShare).toBe(0)
		end
	)

	it("takes the median and lowest stars, and the beds that pay", function()
		local book = Book.new(1, 0, {})
		for i, stars in { 5, 2.5, 0.5, 3, 2.5 } do
			tick(book, i, { stars = stars })
		end
		local row = book:close(5, true)
		expect({ row.stars, row.lowest }).toEqual({ 2.5, 0.5 })
		expect({ row.missing, row.bedCount, row.bedsPaid }).toEqual({ 1, 4, 0.75 })
	end)
end)

describe("bots: report", function()
	it("takes the median and range", function()
		expect({ Report.spread({ 3, 1, 2 }) }).toEqual({ 2, 1, 3 })
		expect({ Report.spread({ 4, 1, 2, 3 }) }).toEqual({ 2.5, 1, 4 })
	end)

	local function run(minutes, wait, changes)
		local seasons = {}
		for i, m in minutes do
			seasons[i] = {
				done = true,
				minutes = m,
				moneyWait = wait,
				moneyWaitFor = "soccer",
				rebuyShare = 0.1,
				missingShare = 0.1,
			}
			for key, value in changes or {} do
				seasons[i][key] = value
			end
		end
		return { seed = 1, finished = true, seasons = seasons }
	end
	local GOOD = { 40, 50, 60, 100, 200, 250 }
	local function met(runs)
		local out = {}
		for i, limit in Report.limits(runs) do
			out[i] = limit.met
		end
		return out
	end

	it("holds each limit to its number", function()
		expect(met({ run(GOOD, 10) })).toEqual({ true, true, true, true, true, true })
		expect(met({ run({ 50, 45, 60, 100, 100, 100 }, 16) })).toEqual({ false, false, false, false, true, true })
	end)

	it("calls no limit met before a season is finished", function()
		local stuck = run({ 900 }, 10)
		stuck.finished = false
		stuck.seasons[1].done = false
		expect(met({ stuck })).toEqual({ false, false, false, false, false, false })
	end)

	it("puts a player's orders side by side", function()
		local rows = Report.sides("sharp", {
			{ name = "best payback first", runs = { run(GOOD, 10) } },
			{ name = "cheapest first", runs = { run({ 20, 50, 60, 100, 200, 250 }, 20) } },
		})
		local found = {}
		for _, text in string.split(rows, "\n") do
			local head, cells = string.match(text, "^  (.-)%s%s+(%S.*)$")
			if head then
				found[head] = string.gsub(cells, "%s%s+", " | ")
			end
		end
		expect(string.find(found["season 1, minutes"], "40 (40-40) | 20 (20-20)", 1, true)).toBe(1)
		expect(found["season 1 takes 30 to 45 minutes"]).toBe("met: 40.0 min | BROKEN: 20.0 min")
	end)

	it("judges waits on the median and shows the worst next to it", function()
		local runs = { run(GOOD, 10), run(GOOD, 12), run(GOOD, 40) }
		expect(met(runs)[4]).toBe(true)
		expect(string.find(Report.limits(runs)[4].found, "worst 40.0", 1, true) ~= nil).toBe(true)
	end)

	it("keeps the two meanings of rebuilding apart", function()
		expect(met({ run(GOOD, 10, { missingShare = 1 }) })).toEqual({ true, true, true, true, true, false })
		expect(met({ run(GOOD, 10, { rebuyShare = 0.3 }) })).toEqual({ true, true, true, true, false, true })
	end)

	it("takes a money wait of 15 minutes, not more, and the worst of every season", function()
		expect(met({ run(GOOD, 15) })[4]).toBe(true)
		expect(met({ run(GOOD, 15.5) })[4]).toBe(false)
		local long = run(GOOD, 5)
		long.seasons[2].moneyWait = 12
		expect(string.find(Report.limits({ long })[4].found, "worst 12.0", 1, true) ~= nil).toBe(true)
	end)

	it("puts every number of a season under its own heading", function()
		local filled = {
			longestWait = 21,
			longestWaitFor = "soccer",
			stars = 4,
			lowest = 1.5,
			missing = 2,
			bedCount = 8,
			bedsPaid = 0.62,
			lost = 31,
			broughtBack = 23,
			fights = 47,
			brokeUp = 17,
			counselorBrokeUp = 19,
			rebuyShare = 0.11,
			missingShare = 0.13,
			walkPads = 240,
			walkTroubles = 120,
			purchases = 14,
			hired = 3,
		}
		local one, two = run({ 40 }, 9, filled), run({ 40 }, 9, filled)
		two.seasons[1].lowest = 0.5
		for _, each in { one, two } do
			each.problems, each.refused = {}, 0
		end
		two.problems = { "odd" }
		local text = Report.player("sharp", { { name = "cheapest first", runs = { one, two } } })
		local function cells(line)
			return string.split((string.gsub(string.match(line, "^%s*(.-)%s*$"), "%s%s+", "|")), "|")
		end
		local found, heads = {}, nil
		for _, line in string.split(text, "\n") do
			local row = cells(line)
			if row[1] == "season" and row[2] == "money wait/worst" then
				heads = row
			elseif heads and row[1] == "1" and #row == #heads then
				for i, head in heads do
					found[head] = row[i]
				end
			end
		end
		expect(found["stars/lowest"]).toBe("4.0/0.5")
		expect(found["gone at once"]).toBe("2.0 of 8")
		expect(found["beds %"]).toBe("62")
		expect(found["lost/back"]).toBe("31/23")
		expect(found["fights/ended"]).toBe("47/17+19")
		expect({ found["rebuy %"], found["unbuilt %"], found["walking %"] }).toEqual({ "11", "13", "15" })
		expect({ found.bought, found.hired }).toEqual({ "14", "3" })
		expect(string.find(found["money wait/worst"], "^9%.0") ~= nil).toBe(true)
		expect(string.find(found["whole wait/worst"], "^21%.0") ~= nil).toBe(true)
		expect(string.find(text, "PROBLEM seed 1, odd", 1, true) ~= nil).toBe(true)
	end)

	it("sets a variant against the same seeds of its player, and claims no more than they show", function()
		local function hours(seed, count, finished)
			local made = run({ count * 60 }, 5)
			made.seed, made.finished = seed, finished ~= false
			return made
		end
		local function has(text, part)
			expect(`{text}: {string.find(text, part, 1, true) ~= nil}`).toBe(`{text}: true`)
		end
		local base = { hours(1, 10), hours(2, 20), hours(3, 90) }
		has(Report.against("no fights", { hours(1, 13), hours(2, 23) }, "sharp", base), "sharp 15.0 h, so +3.0 h")
		-- Seed 9 has no other side, so it is in neither.
		local odd = Report.against("no fights", { hours(1, 8), hours(9, 99) }, "sharp", base)
		has(odd, "sharp 10.0 h, so -2.0 h")
		expect(string.find(odd, "99", 1, true)).toBe(nil)
		has(Report.against("no fights", { hours(9, 9) }, "sharp", base), "no seed in common")
		local stopped = { hours(1, 14, false) }
		has(Report.against("no fights", stopped, "sharp", base), "sharp 10.0 h, so at least +4.0 h")
		-- A base that stopped would have taken longer, so the difference can only shrink.
		has(Report.against("no fights", { hours(1, 9) }, "sharp", stopped), "sharp at least 14.0 h, so at most -5.0 h")
		has(Report.against("no fights", stopped, "sharp", stopped), "sharp at least 14.0 h, difference unknown")
	end)

	it("says where a run got stuck, and never calls its hours met", function()
		local stuck = run({ 40, 50, 800 }, 10)
		stuck.finished = false
		stuck.seasons[3].done = false
		expect(met({ stuck })[3]).toBe(false)
		expect(Report.stuck(stuck)).toBe("seed 1 not finished, stuck in season 3 after 14.8 h (13.3 h of them in it)")
		expect(Report.stuck(run(GOOD, 10))).toBe(nil)
	end)
end)

describe("bots: switches", function()
	local grumpy = {
		{ id = "1", x = 0, z = 0, mood = 0.1, busy = false },
		{ id = "2", x = 1, z = 0, mood = 0.1, busy = false },
	}

	it("starts from a real player and changes only what it names", function()
		for name, row in Switches.ROWS do
			local knobs, base = Switches.knobs(name), Switches.knobs(row.base)
			for knob, value in base do
				local changed = row.knobs and row.knobs[knob]
				expect(`{name} {knob} {knobs[knob]}`).toBe(`{name} {knob} {if changed ~= nil then changed else value}`)
			end
			for knob in row.knobs or {} do
				expect(`{knob} {base[knob] ~= nil}`).toBe(`{knob} true`)
			end
		end
		for order in Players.ORDERS do
			for player, knobs in Players.ROWS do
				expect(Switches.knobs(`{player}, {order}`)).toEqual(knobs)
				expect(Switches.order(`{player}, {order}`)).toBe(order)
			end
		end
		expect(Switches.order("trails only")).toBe("cheapest")
	end)

	it("takes fights away, in the server's copy only", function()
		expect({ Fights.pair(grumpy, 0) }).toEqual({ "1", "2" })
		expect({ Switches.swaps("no fights").Fights.pair(grumpy, 0) }).toEqual({})
		expect(Switches.swaps("middling, cheapest")).toBe(nil)
	end)

	it("keeps every camper in, and ends a fight left too long with both cooling off", function()
		local swaps, forced = Switches.swaps("nobody leaves")
		expect(MissingRules.leaves(1)).toBe(true)
		expect(swaps.MissingRules.leaves(1)).toBe(false)
		expect(swaps.MissingRules.check({ depleted = true, x = 0, z = 0, supervised = false })).toBe(nil)
		local rules, at = swaps.Fights, { x = 3, z = 4 }
		expect({ rules.pair(grumpy, 0) }).toEqual({ "1", "2" })
		expect({ rules.counselorStep(0, 0.5, at, {}) }).toEqual({ 0, false })
		expect(rules.stage(Fights.STORM_OFF_AT - 1)).toBe("costly")
		expect({ rules.counselorStep(0, 0.5, at, {}) }).toEqual({ 0, false })
		expect(rules.stage(Fights.STORM_OFF_AT)).toBe("costly")
		expect(select(2, rules.counselorStep(0, 0.5, { x = 9, z = 9 }, {}))).toBe(false)
		expect(forced.count).toBe(0)
		expect(select(2, rules.counselorStep(0, 0.5, at, {}))).toBe(true)
		expect(forced.count).toBe(1) -- so the count of what counselors ended leaves it out
		expect(select(2, rules.counselorStep(0, 0.5, at, {}))).toBe(false)
	end)

	it("hands every part of a switch on to the player", function()
		for name, row in Switches.ROWS do
			local made = Switches.options(name, 7)
			expect(`{name} {made.seed} {made.order}`).toBe(`{name} 7 {Switches.order(name)}`)
			expect(`{name} {made.walk} {made.instant} {made.hours}`).toBe(`{name} {row.walk} {row.instant} {row.hours}`)
			expect(made.knobs).toEqual(Switches.knobs(name))
			expect(`{name} {made.swaps ~= nil}`).toBe(`{name} {row.off ~= nil}`)
		end
		expect(Switches.options("robot", 1).instant).toBe(true)
		expect(Switches.options("trails only", 1).walk).toBe("trails")
		expect(Switches.options("sharp, trouble first", 1).hours).toBe(30)
		expect(Switches.options("nobody leaves", 1).forced.count).toBe(0)
		expect(Switches.options("sharp, payback", 1).order).toBe("payback")
	end)

	it("doesn't let a switch pass that did nothing", function()
		local lost = { seasons = { { lost = 1, fights = 2, stormedOff = 0, calledBack = 0 } } }
		expect(#Switches.check("middling, cheapest", lost)).toBe(0)
		expect(#Switches.check("no fights", lost)).toBe(1)
		expect(#Switches.check("nobody leaves", lost)).toBe(1)
		expect(#Switches.check("no fights, nobody leaves", lost)).toBe(2)
	end)
end)

describe("bots: a real camp", function()
	local function short(player, order, seed)
		return Play.run({ knobs = Players.ROWS[player], order = order, seed = seed, minutes = 12 })
	end
	local helper = table.clone(Players.ROWS.middling)
	helper.first = "trouble"
	-- Everything season 1 needs is built and paid for, so the first purchase is season 2.
	local rich = SaveData.default(5000, config.startingCabins)
	rich.activities = { "messHall", "campfire", "hammocks" }
	local runs = once(function()
		return {
			sharp = short("sharp", "payback", 1),
			sloppy = short("sloppy", "cheapest", 2),
			helper = Play.run({ knobs = helper, order = "cheapest", seed = 3, minutes = 8 }),
			changing = Play.run({ knobs = Players.ROWS.sharp, order = "cheapest", seed = 4, minutes = 4, save = rich }),
		}
	end)
	local LEGS = { sharp = "sharp", sloppy = "sloppy", helper = "middling", changing = "sharp" }

	it("plays without a script error, a warning, a refusal or cash the prices don't explain", function()
		for _, run in runs() do
			expect(run.problems).toEqual({})
			expect(run.booksOff).toBe(0)
			expect(run.booksChecked > 400).toBe(true)
			expect(run.refused).toBe(0)
		end
	end)

	it("buys and never outruns its own legs", function()
		for name, run in runs() do
			local season = run.seasons[1]
			expect(season.purchases >= 1).toBe(true)
			local most = Speed.DEFAULT.baseWalkSpeed * (1 + Speed.DEFAULT.shoesBonus) / Players.ROWS[LEGS[name]].detour
			expect(run.fastest <= most + 1e-6).toBe(true)
			expect(season.lost >= season.broughtBack).toBe(true)
			expect(season.season).toBe(Seasons.season(0))
		end
	end)

	it("starts the next season with its own book and the sites to win back", function()
		local first, second = table.unpack(runs().changing.seasons)
		expect({ first.done, first.purchases, first.bought[1].key }).toEqual({ true, 1, "season" })
		expect({ #runs().changing.seasons, second.season, second.done }).toEqual({ 2, 2, false })
		expect(second.purchases >= 1).toBe(true) -- the mess hall, from the cash a season starts with
		expect(second.bought[1].key).toBe("messHall")
		-- The three it had: their waits are the rebuying, and the last of them ends the time without.
		local waits, last = 0, 0
		for _, purchase in second.bought do
			if table.find(rich.activities, purchase.key) then
				waits, last = waits + purchase.wait, purchase.at
			end
		end
		expect(second.rebuyShare * second.minutes).toBeCloseTo(waits, 1e-6)
		expect(second.missingShare * second.minutes).toBeCloseTo(last, 0.05)
	end)

	it("loses campers, but none with that switched off", function()
		local name = "no fights, nobody leaves"
		expect(runs().sloppy.seasons[1].lost > 0).toBe(true)
		local kept = Play.run({
			knobs = Players.ROWS.sloppy,
			order = "cheapest",
			seed = 2,
			minutes = 8,
			swaps = Switches.swaps(name),
		})
		expect(kept.problems).toEqual({})
		expect(Switches.check(name, kept)).toEqual({})
		expect(kept.seasons[1].arrivals > 0).toBe(true)
	end)

	it("plays the same camp twice from the same seed", function()
		expect(Report.encode(short("sharp", "payback", 1))).toBe(Report.encode(runs().sharp))
	end)
end)

describe("bots: the runner's options", function()
	local function refused(...)
		local result = process.exec("lune", { "run", "tests/bots/run", ... })
		expect(result.ok).toBe(false)
		expect(result.stdout).toBe("") -- stopped before it played or planned anything
		return result.stderr
	end

	-- No such run and no such player, so a runner that misses the mistake stops there instead of playing for hours.
	it("names an option or a switch it doesn't know, before it plays", function()
		expect(string.find(refused("one=nobody", "seedz=9"), "seedz", 1, true) ~= nil).toBe(true)
		local text = refused("players=nobody", "variants=no fights;middling, payback")
		expect(string.find(text, "no switch middling, payback", 1, true) ~= nil).toBe(true)
	end)

	it("takes whole numbers above 0, and yes for a yes", function()
		for _, key in { "seeds", "jobs", "variantSeeds", "seed" } do
			expect(Options.read({ `{key}=12` })[key]).toBe(12)
			for _, value in { "0", "x", "1.5", "-1", "" } do
				expect(function()
					Options.read({ `{key}={value}` })
				end).toThrow(`{key}={value}?`)
			end
		end
		for _, key in { "resume", "switches" } do
			expect(Options.read({ `{key}=yes` })[key]).toBe(true)
			expect(Options.read({})[key]).toBe(nil)
			for _, value in { "no", "Yes", "" } do
				expect(function()
					Options.read({ `{key}={value}` })
				end).toThrow(`{key}={value}?`)
			end
		end
		expect(Options.read({ "players=sharp,robot" }).players).toEqual({ "sharp", "robot" })
		expect(Options.read({ "variants=no fights;no idling" }).variants).toEqual({ "no fights", "no idling" })
		expect(function()
			Options.read({ "one=robot" })
		end).toThrow("needs a seed=")
	end)
end)

describe("bots: a camp watched from outside", function()
	-- Play.run on a save, with a second pair of eyes: what the server told the player, and each step the camp's state and
	-- whether the character moved.
	local function watched(options, saved)
		local save = SaveData.default(saved.cash, config.startingCabins)
		for key, value in saved do
			save[key] = value
		end
		local knobs = table.clone(Players.ROWS.sharp)
		knobs.idleShare, knobs.noticeCash, knobs.tap, knobs.noticeTrouble = 0, 0, 0, 0
		for knob, value in options.knobs do
			knobs[knob] = value
		end
		options.save = save
		local seen = { told = {}, moved = 0, missing = 0, beds = 0, steps = 0, knobs = {}, options = {} }
		-- A table that writes down which of its fields were read.
		local function noted(from, reads)
			return setmetatable({}, {
				__index = function(_, key)
					reads[key] = true
					return from[key]
				end,
			})
		end
		options.knobs = noted(knobs, seen.knobs)
		local limit = (options.minutes or options.hours * 60) * 60 + 60
		local make, world = Roblox.new, nil
		Roblox.new = function(...)
			world = make(...)
			local step, join, player, at = world.step, world.join, nil, nil
			world.join = function(...)
				player = join(...)
				return player
			end
			world.step = function(dt)
				step(dt)
				assert(world.now < limit, "the run goes on past its time") -- or it would play for hours
				local state = world.ReplicatedStorage:FindFirstChild("CampState")
				local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if state and root then
					-- The character is put a tick further, one step in two.
					seen.moved += if at and (root.Position - at).Magnitude > 0.5 then 2 * dt else 0
					at = root.Position
					seen.steps += 1
					seen.missing += state:GetAttribute("Missing") or 0
					seen.beds += state:GetAttribute("Capacity") or 0
				end
			end
			return world
		end
		local ok, run = pcall(Play.run, noted(options, seen.options))
		Roblox.new = make
		assert(ok, run)
		for _, lines in world.told do
			for _, text in lines do
				table.insert(seen.told, text)
			end
		end
		expect(run.problems).toEqual({})
		return run, seen
	end
	local function sum(run, key)
		local all = 0
		for _, season in run.seasons do
			all += season[key]
		end
		return all
	end
	-- How many of the lines the player was told hold `part`.
	local function said(seen, part)
		local count = 0
		for _, text in seen.told do
			count += if string.find(text, part) then 1 else 0
		end
		return count
	end

	local slow = once(function()
		return watched({
			knobs = { noticeCash = 60, tap = 10, shopPanel = 1, goes = 0, shoesMinutes = 0 },
			order = "payback",
			seed = 1,
			minutes = 2,
		}, { cash = 1e5 })
	end)
	local function onFoot(changes)
		local options = { knobs = { shopPanel = 0, goes = 0, shoesMinutes = 1e9 }, order = "cheapest", seed = 1 }
		for key, value in changes do
			options[key] = value
		end
		return watched(options, { cash = 1e5 })
	end
	local banks = once(function()
		return onFoot({ minutes = 2, walk = "banks" })
	end)

	it("takes its own time over the first purchase, and only the panel's over the next", function()
		local run = slow()
		local bought = run.seasons[1].bought
		expect(#bought >= 3).toBe(true)
		local first = (bought[1].wait - bought[1].money) * 60
		expect(first >= 30 + 5 and first <= 90 + 15 + 3).toBe(true)
		for i = 2, #bought do
			local next = (bought[i].wait - bought[i].money) * 60
			expect(next >= 5 and next <= 15 + 3).toBe(true) -- a tap job, no second look at the cash
		end
		expect({ sum(run, "walkPads"), run.fastest }).toEqual({ 0, 0 }) -- the panel and nothing else
	end)

	it("walks to the pads in its shoes, and longer when kept to the trails", function()
		local pace = Speed.DEFAULT.baseWalkSpeed * (1 + Speed.DEFAULT.shoesBonus) / Players.ROWS.sharp.detour
		local run, seen = banks()
		local trails = onFoot({ minutes = 1, walk = "trails" })
		expect(run.fastest).toBeCloseTo(pace, 1e-6)
		expect(sum(run, "walkPads")).toBeCloseTo(seen.moved, 5)
		expect(trails.seasons[1].bought[1].at > run.seasons[1].bought[1].at).toBe(true)
	end)

	it("is there at once with no walking time, and stops when its hours are up", function()
		local run = onFoot({ hours = 0.02, instant = true })
		expect(sum(run, "purchases") >= 2).toBe(true)
		expect({ sum(run, "walkPads"), run.fastest }).toEqual({ 0, 0 })
		expect(sum(run, "minutes")).toBeCloseTo(0.02 * 60, 0.1)
	end)

	-- In season 2 with four cabins of level 2 and no money, and campers who are always angry, so they fight. `restless`:
	-- how restless a camper slips away, 0 to 1; more keeps them in.
	local function angryCamp(knobs, counselors, restless, off)
		local swaps, forced = {}, nil
		if off then
			swaps, forced = Switches.swaps(off)
		else
			swaps.MissingRules = table.clone(MissingRules)
			swaps.MissingRules.leaves = function(now)
				return now >= restless
			end
		end
		swaps.Fights = table.clone(swaps.Fights or Fights)
		swaps.Fights.step = function()
			return 0
		end
		return watched(
			{ knobs = knobs, order = "cheapest", seed = 2, minutes = 3, swaps = swaps, forced = forced },
			{ rebirths = 1, cabinLevels = { 2, 2, 2, 2 }, counselors = counselors, cash = 0 }
		)
	end
	local searcher = once(function()
		return angryCamp({ goes = 1, noticeTrouble = 8, first = "trouble" }, 0, 0.4)
	end)

	-- Each count against what the player was told of it; those in `some` have to have happened.
	local function agree(run, seen, some)
		local told = {
			fights = said(seen, "are fighting"),
			brokeUp = said(seen, "^Player broke up"),
			counselorBrokeUp = said(seen, "^A counselor broke up"),
			lost = said(seen, "wandered off!") + said(seen, "ran off!"),
		}
		for key, count in told do
			expect(`{key} {sum(run, key)}`).toBe(`{key} {count}`)
		end
		for _, key in some do
			expect(`{key} {sum(run, key) > 0}`).toBe(`{key} true`)
		end
		expect(sum(run, "broughtBack") + sum(run, "calledBack")).toBe(said(seen, "is back at camp"))
	end

	it("counts the fights it ends", function()
		local run, seen = angryCamp({ goes = 1, noticeTrouble = 4 }, 0, 2) -- none leaves, so fights are all there is
		agree(run, seen, { "fights", "brokeUp" })
	end)

	it("counts what a counselor ends as the counselor's", function()
		local run, seen = angryCamp({ goes = 0 }, 1, 2)
		agree(run, seen, { "fights", "counselorBrokeUp" })
	end)

	it("counts the campers who leave, and those it brings back", function()
		local run, seen = searcher()
		agree(run, seen, { "lost", "broughtBack" })
	end)

	it("books the beds, the missing and the walking the camp showed", function()
		local run, seen = searcher()
		local season = run.seasons[1]
		expect(season.bedCount).toBeCloseTo(seen.beds / seen.steps, 0.2)
		expect(seen.missing / seen.steps > 0.3).toBe(true)
		expect(season.missing).toBeCloseTo(seen.missing / seen.steps, 0.1)
		-- The tick a walk ends in moves it and isn't counted, and these walks are short. The pads' walks hold the exact time.
		expect(season.walkTroubles > seen.moved / 2 and season.walkTroubles <= seen.moved + 0.5).toBe(true)
	end)

	it("asks its own knob what goes first, and buys in the order it is given", function()
		-- What each answer means is Players.next's and Players.choose's. Which purchase or trouble a camp turns up first
		-- hangs on its prices and its dice, so only the asking is held here.
		local _, seen = searcher()
		expect({ seen.knobs.first, seen.options.order }).toEqual({ true, true })
	end)

	it("doesn't call a fight the switch ended a counselor's", function()
		local run, seen = angryCamp({ goes = 0 }, 0, nil, "nobody leaves")
		expect(said(seen, "^A counselor broke up") > 0).toBe(true)
		expect(sum(run, "counselorBrokeUp")).toBe(0)
	end)
end)
