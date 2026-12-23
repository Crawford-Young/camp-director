--!nocheck
-- The headless players of tests/bots: their knobs, what they see for sale and pick, how they walk, how the report adds
-- up, and a few minutes of a real camp, so they can't rot between full runs (`just season-bots`). The real run checks
-- rules and ranges only: any new random draw in the server changes what a seed plays. Not --!strict: the stand-ins take
-- any property.

local Economy = require("../src/shared/Economy")
local Fights = require("../src/shared/Fights")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Legs = require("./bots/legs")
local MissingRules = require("../src/shared/MissingRules")
local Play = require("./bots/play")
local Players = require("./bots/players")
local Report = require("./bots/report")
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
local first = function(low)
	return low
end

describe("bots: players", function()
	it("gives every knob a reason, and middling half of each number", function()
		for knob in Players.ROWS.sharp do
			expect(`{knob} {type(Players.WHY[knob])}`).toBe(`{knob} string`)
			local sharp, middling, sloppy =
				Players.ROWS.sharp[knob], Players.ROWS.middling[knob], Players.ROWS.sloppy[knob]
			if type(sharp) == "number" then
				expect(middling).toBeCloseTo((sharp + sloppy) / 2, 1e-9)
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

	it("picks by each player's order", function()
		local seen = camp()
		local offers = Players.offers(seen)
		expect(Players.choose("cheapest", seen, offers, first).key).toBe("messHall")
		expect(Players.choose("whim", seen, offers, function(_, high)
			return high
		end).key).toBe("campfire")
		-- Food is the camp's first, for next to nothing.
		expect(Players.choose("payback", seen, offers, first).key).toBe("messHall")
	end)

	it("starts the season as soon as it can, whatever the order", function()
		local seen = camp({ activities = { "messHall", "hammocks", "campfire" }, cash = 2800 })
		for _, order in { "cheapest", "whim", "payback" } do
			expect(Players.choose(order, seen, Players.offers(seen), first).key).toBe("season")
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
		local legs = Legs.new(0, 0)
		legs:go({ { x = 3, z = 0 }, { x = 3, z = 4 } })
		legs:step(5)
		expect({ legs.x, legs.z, legs.walking }).toEqual({ 3, 2, true })
		legs:step(5)
		expect({ legs.x, legs.z, legs.walking }).toEqual({ 3, 4, false })
		expect(legs.walked).toBeCloseTo(7, 1e-9)
	end)
end)

describe("bots: report", function()
	it("takes the median and range", function()
		expect({ Report.spread({ 3, 1, 2 }) }).toEqual({ 2, 1, 3 })
		expect({ Report.spread({ 4, 1, 2, 3 }) }).toEqual({ 2.5, 1, 4 })
	end)

	it("counts what of a purchase's wait was for money", function()
		-- 10 a second from nothing: 100 is there after 10 s, bought after 15 s.
		local cash = {}
		for i = 1, 15 do
			table.insert(cash, { at = i, cash = i * 10 })
		end
		expect(Report.moneyWait(cash, 0, 100)).toBe(10)
		expect(Report.moneyWait(cash, 0, 5)).toBe(1)
		expect(Report.moneyWait({}, 0, 5)).toBe(0)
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
			local knobs, base = Switches.knobs(name), Players.ROWS[row.base]
			for knob, value in base do
				local changed = row.knobs and row.knobs[knob]
				expect(`{name} {knob} {knobs[knob]}`).toBe(`{name} {knob} {if changed ~= nil then changed else value}`)
			end
			for knob in row.knobs or {} do
				expect(`{knob} {base[knob] ~= nil}`).toBe(`{knob} true`)
			end
		end
		expect(Switches.knobs("sharp")).toEqual(Players.ROWS.sharp)
	end)

	it("takes fights away, in the server's copy only", function()
		expect({ Fights.pair(grumpy, 0) }).toEqual({ "1", "2" })
		expect({ Switches.swaps("no fights").Fights.pair(grumpy, 0) }).toEqual({})
		expect(Switches.swaps("middling")).toBe(nil)
	end)

	it("keeps every camper in, and ends a fight left too long with both cooling off", function()
		local swaps = Switches.swaps("nobody leaves")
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
		expect(select(2, rules.counselorStep(0, 0.5, at, {}))).toBe(true)
		expect(select(2, rules.counselorStep(0, 0.5, at, {}))).toBe(false)
	end)

	it("doesn't let a switch pass that did nothing", function()
		local lost = { seasons = { { lost = 1, fights = 2, stormedOff = 0, calledBack = 0 } } }
		expect(#Switches.check("middling", lost)).toBe(0)
		expect(#Switches.check("no fights", lost)).toBe(1)
		expect(#Switches.check("nobody leaves", lost)).toBe(1)
		expect(#Switches.check("no fights, nobody leaves", lost)).toBe(2)
	end)
end)

describe("bots: a real camp", function()
	local function short(player, seed)
		return Play.run({ knobs = Players.ROWS[player], seed = seed, minutes = 12 })
	end
	local helper = table.clone(Players.ROWS.middling)
	helper.first = "trouble"
	local runs = {
		sharp = short("sharp", 1),
		sloppy = short("sloppy", 2),
		helper = Play.run({ knobs = helper, seed = 3, minutes = 8 }),
	}

	it("plays without a script error, a warning, a refusal or cash the prices don't explain", function()
		for _, run in runs do
			expect(run.problems).toEqual({})
			expect(run.booksOff).toBe(0)
			expect(run.booksChecked > 900).toBe(true)
			expect(run.refused).toBe(0)
		end
	end)

	it("buys and never outruns its own legs", function()
		for _, run in runs do
			local season = run.seasons[1]
			expect(season.purchases >= 1).toBe(true)
			expect(run.fastest <= Speed.DEFAULT.baseWalkSpeed * (1 + Speed.DEFAULT.shoesBonus) + 1e-6).toBe(true)
			expect(season.lost >= season.broughtBack).toBe(true)
			expect(season.season).toBe(Seasons.season(0))
		end
	end)

	it("loses campers, but none with that switched off", function()
		local name = "no fights, nobody leaves"
		expect(runs.sloppy.seasons[1].lost > 0).toBe(true)
		local kept = Play.run({
			knobs = Players.ROWS.sloppy,
			seed = 2,
			minutes = 8,
			swaps = Switches.swaps(name),
		})
		expect(kept.problems).toEqual({})
		expect(Switches.check(name, kept)).toEqual({})
		expect(kept.seasons[1].arrivals > 0).toBe(true)
	end)

	it("plays the same camp twice from the same seed", function()
		expect(Report.encode(short("sharp", 1))).toBe(Report.encode(runs.sharp))
	end)
end)
