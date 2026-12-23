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
local Play = require("./bots/play")
local Players = require("./bots/players")
local Report = require("./bots/report")
local Routes = require("../src/shared/Routes")
local SaveData = require("../src/shared/SaveData")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")
local Speed = require("../src/shared/Speed")
local Spots = require("../src/shared/Spots")
local Switches = require("./bots/switches")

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

	it("sees what the season's shop shows, cheapest first", function()
		expect(keys(Players.offers(camp()))).toEqual({ "messHall", "hammocks", "campfire", "counselor" })
		expect(keys(Players.offers(camp({ rebirths = 1, canHire = false })))).toEqual({
			"messHall",
			"cabin",
			"hammocks",
			"campfire",
			"snackShack",
			"craftHut",
			"soccer",
			"upgrade 1",
		})
	end)

	it("offers the new season once its tier is built, never in the last season", function()
		local built = { "messHall", "hammocks", "campfire" }
		expect(keys(Players.offers(camp({ activities = built })))).toEqual({ "counselor", "season" })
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
		local seen = camp({ activities = { "messHall", "hammocks", "campfire" }, cash = 2800 })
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
	local runs = {
		sharp = short("sharp", "payback", 1),
		sloppy = short("sloppy", "cheapest", 2),
		helper = Play.run({ knobs = helper, order = "cheapest", seed = 3, minutes = 8 }),
		changing = Play.run({ knobs = Players.ROWS.sharp, order = "cheapest", seed = 4, minutes = 4, save = rich }),
	}
	local LEGS = { sharp = "sharp", sloppy = "sloppy", helper = "middling", changing = "sharp" }

	it("plays without a script error, a warning, a refusal or cash the prices don't explain", function()
		for _, run in runs do
			expect(run.problems).toEqual({})
			expect(run.booksOff).toBe(0)
			expect(run.booksChecked > 400).toBe(true)
			expect(run.refused).toBe(0)
		end
	end)

	it("buys and never outruns its own legs", function()
		for name, run in runs do
			local season = run.seasons[1]
			expect(season.purchases >= 1).toBe(true)
			local most = Speed.DEFAULT.baseWalkSpeed * (1 + Speed.DEFAULT.shoesBonus) / Players.ROWS[LEGS[name]].detour
			expect(run.fastest <= most + 1e-6).toBe(true)
			expect(season.lost >= season.broughtBack).toBe(true)
			expect(season.season).toBe(Seasons.season(0))
		end
	end)

	it("starts the next season with its own book and the sites to win back", function()
		local first, second = table.unpack(runs.changing.seasons)
		expect({ first.done, first.purchases, first.bought[1].key }).toEqual({ true, 1, "season" })
		expect({ #runs.changing.seasons, second.season, second.done }).toEqual({ 2, 2, false })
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
		expect(runs.sloppy.seasons[1].lost > 0).toBe(true)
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
		expect(Report.encode(short("sharp", "payback", 1))).toBe(Report.encode(runs.sharp))
	end)
end)
