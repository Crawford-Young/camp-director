--!strict
local Harness = require("./harness")
local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Fights = require("../src/shared/Fights")
local MissingRules = require("../src/shared/MissingRules")
local Needs = require("../src/shared/Needs")
local Spots = require("../src/shared/Spots")
local Sites = require("../src/shared/Sites")
local Timetable = require("../src/shared/Timetable")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- Nothing unmet, supervised, not at an activity, every need served by the camp.
local function calm(): Fights.Conditions
	return {
		at = nil,
		needs = Needs.full(),
		offered = { fun = true, food = true, rest = true },
		supervised = true,
		watching = false,
	}
end

local function needs(changes: { [string]: number }): Needs.Needs
	local n: any = Needs.full()
	for key, value in changes do
		n[key] = value
	end
	return n
end

local function with(changes: { [string]: any }): Fights.Conditions
	local c: any = calm()
	for key, value in changes do
		c[key] = value
	end
	return c
end

local function camper(id: string, x: number, z: number, mood: number, busy: boolean?): Fights.Camper
	return { id = id, x = x, z = z, mood = mood, busy = busy == true }
end

describe("Fights constants", function()
	it("exposes the tuned values", function()
		expect(Fights.MAX).toBe(1)
		expect(Fights.START).toBe(0.8)
		expect(Fights.UNMET_BELOW).toBe(30)
		expect(Fights.RISE).toBe(0.03)
		expect(Fights.UNMET_FALL).toBe(0.011)
		expect(Fights.UNSERVED_FALL).toBe(0.025)
		expect(Fights.SUPERVISED_RISE).toBe(0.005)
		expect(Fights.UNSUPERVISED_FALL).toBe(0.0075)
		expect(Fights.WATCH_FALL).toBe(0.01)
		expect(Fights.FIGHT_MOOD).toBe(0.4)
		expect(Fights.FIGHT_RANGE).toBe(6)
		expect(Fights.CAMPERS_PER_FIGHT).toBe(16)
		expect(Fights.COSTLY_AT).toBe(30)
		expect(Fights.STORM_OFF_AT).toBe(75)
		expect(Fights.STAR_PENALTY).toBe(0.5)
		expect(Fights.WATCH_RADIUS).toBe(24)
		expect(Fights.GATHER_RING).toBe(6)
		expect(Fights.COOL_OFF).toBe(45)
		expect(Fights.COOL_MOOD).toBe(0.6)
		expect(Fights.COUNSELOR_RANGE).toBe(16)
		expect(Fights.COUNSELOR_TIME).toBe(5)
		expect(Fights.COOL_OFF_SITE).toBe("camp_office")
		expect(Fights.HAPPY_AT).toBe(0.7)
		expect(Fights.GRUMPY_BELOW).toBe(0.55)
	end)
	it("keeps the cool-off mood above the fight mood, so a broken-up pair cannot refight at once", function()
		expect(Fights.COOL_MOOD > Fights.FIGHT_MOOD).toBe(true)
	end)
	it("orders the timeline: costly before storm-off", function()
		expect(Fights.COSTLY_AT < Fights.STORM_OFF_AT).toBe(true)
	end)
end)

describe("Fights.step", function()
	it("rises a little while a counselor watches and nothing is unmet", function()
		expect(Fights.step(0.5, 10, calm())).toBeCloseTo(0.5 + 0.005 * 10)
	end)
	it("falls while unsupervised", function()
		expect(Fights.step(0.5, 10, with({ supervised = false }))).toBeCloseTo(0.5 - 0.0075 * 10)
	end)
	it("rises at an activity, a meal and asleep", function()
		for _, name in Needs.NAMES do
			expect(Fights.step(0.5, 5, with({ at = name }))).toBeCloseTo(0.5 + (0.03 + 0.005) * 5)
		end
	end)
	it("falls for each unmet need: bored, hungry and tired", function()
		for _, name in Needs.NAMES do
			expect(Fights.step(0.5, 10, with({ needs = needs({ [name] = 29.9 }) }))).toBeCloseTo(
				0.5 + (0.005 - 0.011) * 10
			)
			expect(Fights.step(0.5, 10, with({ needs = needs({ [name] = 30 }) }))).toBeCloseTo(0.5 + 0.005 * 10)
		end
		local two = with({ needs = needs({ fun = 0, food = 0 }) })
		expect(Fights.step(0.5, 10, two)).toBeCloseTo(0.5 + (0.005 - 2 * 0.011) * 10)
	end)
	it("falls faster for an unmet need nothing in camp fills", function()
		local c = with({ needs = needs({ fun = 0 }), offered = { food = true, rest = true } })
		expect(Fights.step(0.5, 10, c)).toBeCloseTo(0.5 + (0.005 - 0.025) * 10)
	end)
	it("does not count the need being filled as unmet", function()
		local c = with({ at = "food", needs = needs({ food = 5 }) })
		expect(Fights.step(0.5, 5, c)).toBeCloseTo(0.5 + (0.03 + 0.005) * 5)
	end)
	it("does not rise at an activity while another need is unmet", function()
		local c = with({ at = "food", needs = needs({ fun = 5 }) })
		expect(Fights.step(0.5, 10, c)).toBeCloseTo(0.5 + (0.005 - 0.011) * 10)
	end)
	it("falls while watching a fight", function()
		expect(Fights.step(0.5, 10, with({ watching = true }))).toBeCloseTo(0.5 + (0.005 - 0.01) * 10)
	end)
	it("adds every rule that holds", function()
		-- hungry (served) + bored (unserved) + unsupervised + watching: 0.011 + 0.025 + 0.0075 + 0.01 = 0.0535 a second
		local all = with({
			needs = needs({ food = 0, fun = 0 }),
			offered = { food = true },
			supervised = false,
			watching = true,
		})
		expect(Fights.step(0.6, 10, all)).toBeCloseTo(0.6 - 0.0535 * 10)
	end)
	it("clamps to 0..MAX", function()
		expect(Fights.step(0.99, 10, with({ at = "fun" }))).toBe(1)
		expect(Fights.step(0.01, 10, with({ supervised = false }))).toBe(0)
	end)
	it("rejects a negative or infinite dt", function()
		expect(function()
			Fights.step(0.5, -1, calm())
		end).toThrow("dt must be >= 0 and finite")
		expect(function()
			Fights.step(0.5, math.huge, calm())
		end).toThrow("dt must be >= 0 and finite")
	end)
end)

describe("Fights.offered", function()
	it("is the needs the given activities fill, by the catalog", function()
		expect(Fights.offered({ messHall = true, campfire = true }, Economy.ACTIVITIES)).toEqual({
			food = true,
			fun = true,
		})
		expect(Fights.offered({ hammocks = true }, Economy.ACTIVITIES)).toEqual({ rest = true })
	end)
	it("is empty in a camp with nothing built", function()
		expect(Fights.offered({}, Economy.ACTIVITIES)).toEqual({})
	end)
end)

describe("Fights tuning", function()
	local TICK = 0.5
	local STAY = 900 -- the longest stay (CampService's STAY_SECONDS)

	-- One camper under the server's rules, there from the first sunrise: at each bell it walks `walk` seconds to where
	-- the block sends it (Timetable), stays its time there, and goes on. A supervised camper whose need runs out is
	-- topped up; an unsupervised one strays. Returns the second its mood first went under FIGHT_MOOD (nil if never), and
	-- the second it strayed (nil if never).
	local function run(owned: { [string]: boolean }, walk: number, supervised: boolean): (number?, number?)
		local mood, n = Fights.START, Needs.full()
		local offered = Fights.offered(owned, Economy.ACTIVITIES)
		local places: { Timetable.Place } = {}
		for _, activity in Economy.ACTIVITIES do
			if owned[activity.id] then
				table.insert(places, { id = activity.id, need = activity.need, heads = 0, room = 10 })
			end
		end
		local goal: Timetable.Goal = { kind = "idle" }
		local block, left, there = "", 0, false
		local function need(): Needs.NeedName?
			if goal.kind == "bed" then
				return "rest"
			end
			local entry = if goal.id then Economy.activity(goal.id) else nil
			return if entry then entry.need else nil
		end
		for t = TICK, STAY, TICK do
			local now = CampDay.at(CampDay.DEFAULT, t).block.id
			local bell = now ~= block and Timetable.answersBell(need(), n)
			if bell or left <= 0 then
				if there or bell or goal.kind == "idle" then
					goal, there, left, block = Timetable.goal(now, n, places, 0), false, walk, now
				else
					there, left = true, goal.seconds or math.huge
				end
			end
			left -= TICK
			local at = if there then need() else nil
			n = Needs.drain(n, TICK, at)
			if at then
				n = Needs.fill(n, at, Needs.FILL_RATE * TICK)
			end
			if Needs.isDepleted(n) then
				if not supervised then
					return nil, t
				end
				n = Needs.restore(n, MissingRules.RETURN_FLOOR)
			end
			mood = Fights.step(mood, TICK, {
				at = at,
				needs = n,
				offered = offered,
				supervised = supervised,
				watching = false,
			})
			if mood < Fights.FIGHT_MOOD then
				return t, nil
			end
		end
		return nil, nil
	end

	local ALL_NEEDS = { messHall = true, hammocks = true, campfire = true }

	it("a supervised camper with every need served never reaches FIGHT_MOOD in its stay", function()
		for _, walk in { 5, 10, 20, 30 } do
			expect((run(ALL_NEEDS, walk, true))).toBe(nil)
		end
	end)
	it("a supervised camper in a camp with nothing for fun gets angry in its stay", function()
		local angry = run({ messHall = true, hammocks = true }, 20, true)
		expect(angry ~= nil).toBe(true)
	end)
	it("a camper in an empty camp, unsupervised, gets angry before it strays", function()
		local angry, strayed = run({}, 20, false)
		expect(angry ~= nil).toBe(true)
		expect(strayed).toBe(nil)
	end)
	it("an unsupervised camper keeps its temper while every need is served, not with one unserved", function()
		expect((run(ALL_NEEDS, 25, false))).toBe(nil)
		local angry = run({ messHall = true, hammocks = true }, 25, false)
		expect(angry ~= nil).toBe(true)
	end)
end)

describe("Fights.cap", function()
	it("allows one fight per CAMPERS_PER_FIGHT campers, at least one", function()
		expect(Fights.cap(0)).toBe(1)
		expect(Fights.cap(15)).toBe(1)
		expect(Fights.cap(31)).toBe(1)
		expect(Fights.cap(32)).toBe(2)
		expect(Fights.cap(88)).toBe(5)
	end)
end)

describe("Fights.pair", function()
	it("pairs two campers under FIGHT_MOOD within FIGHT_RANGE", function()
		local a, b = Fights.pair({ camper("1", 0, 0, 0.3), camper("2", 5, 0, 0.35) })
		expect(a).toBe("1")
		expect(b).toBe("2")
	end)
	it("returns the lower id first", function()
		local a, b = Fights.pair({ camper("7", 0, 0, 0.1), camper("3", 5, 0, 0.35) })
		expect(a).toBe("3")
		expect(b).toBe("7")
	end)
	it("needs both campers under FIGHT_MOOD", function()
		expect(Fights.pair({ camper("1", 0, 0, 0.1), camper("2", 1, 0, 0.4) })).toBe(nil)
	end)
	it("needs them within FIGHT_RANGE", function()
		expect(Fights.pair({ camper("1", 0, 0, 0.1), camper("2", 6, 0, 0.1) })).toBe("1")
		expect(Fights.pair({ camper("1", 0, 0, 0.1), camper("2", 6.01, 0, 0.1) })).toBe(nil)
	end)
	it("skips busy campers", function()
		expect(Fights.pair({ camper("1", 0, 0, 0.1), camper("2", 1, 0, 0.1, true) })).toBe(nil)
	end)
	it("picks the pair with the lowest combined mood", function()
		local a, b = Fights.pair({
			camper("1", 0, 0, 0.3),
			camper("2", 1, 0, 0.3),
			camper("3", 100, 0, 0.2),
			camper("4", 101, 0, 0.2),
		})
		expect(a).toBe("3")
		expect(b).toBe("4")
	end)
	it("breaks combined-mood ties by the lowest ids, compared as numbers", function()
		local a, b = Fights.pair({
			camper("10", 0, 0, 0.2),
			camper("11", 1, 0, 0.2),
			camper("9", 100, 0, 0.2),
			camper("12", 101, 0, 0.2),
		})
		expect(a).toBe("9")
		expect(b).toBe("12")
	end)
	it("gives the same fight whatever order the campers come in", function()
		local list = {
			camper("4", 0, 0, 0.25),
			camper("2", 3, 0, 0.3),
			camper("3", 1, 1, 0.25),
			camper("1", 2, 2, 0.3),
		}
		local a1, b1 = Fights.pair(list)
		local reversed = {}
		for i = #list, 1, -1 do
			table.insert(reversed, list[i])
		end
		local a2, b2 = Fights.pair(reversed)
		expect(a1).toBe("3")
		expect(b1).toBe("4")
		expect(a2).toBe(a1)
		expect(b2).toBe(b1)
	end)
	it("starts none once the camp-wide cap is reached", function()
		local list = { camper("1", 0, 0, 0.1), camper("2", 1, 0, 0.1) }
		expect(Fights.pair(list, 0)).toBe("1")
		expect(Fights.pair(list, 1)).toBe(nil)
	end)
end)

describe("Fights.stage", function()
	it("is a brawl, then costly from COSTLY_AT, then a storm-off from STORM_OFF_AT", function()
		expect(Fights.stage(0)).toBe("brawl")
		expect(Fights.stage(29.9)).toBe("brawl")
		expect(Fights.stage(30)).toBe("costly")
		expect(Fights.stage(74.9)).toBe("costly")
		expect(Fights.stage(75)).toBe("stormOff")
	end)
	it("rejects a negative elapsed", function()
		expect(function()
			Fights.stage(-1)
		end).toThrow("elapsed must be >= 0")
	end)
end)

describe("Fights.penalty", function()
	it("costs STAR_PENALTY stars only while costly", function()
		expect(Fights.penalty(10)).toBe(0)
		expect(Fights.penalty(30)).toBe(0.5)
		expect(Fights.penalty(74)).toBe(0.5)
		expect(Fights.penalty(75)).toBe(0)
	end)
end)

describe("Fights.canFight and Fights.canWatch", function()
	it("draws in only campers out and about, and lets one at an activity finish before it watches", function()
		local fight, watch = {}, {}
		for _, state in
			{
				"arriving",
				"walking",
				"activity",
				"idle",
				"returning",
				"straying",
				"missing",
				"leaving",
				"fighting",
				"coolingOff",
				"asleep",
				"watching",
			}
		do
			if Fights.canFight(state) then
				table.insert(fight, state)
			end
			if Fights.canWatch(state) then
				table.insert(watch, state)
			end
		end
		expect(fight).toEqual({ "walking", "activity", "idle", "watching" })
		expect(watch).toEqual({ "walking", "idle" })
	end)
end)

describe("Fights.stormer", function()
	it("is the camper with the lower mood", function()
		expect(Fights.stormer({ id = "1", mood = 0.3 }, { id = "2", mood = 0.1 })).toBe("2")
	end)
	it("breaks a tie by the lowest id", function()
		expect(Fights.stormer({ id = "10", mood = 0.2 }, { id = "9", mood = 0.2 })).toBe("9")
	end)
	it("compares ids as text when either is not a number", function()
		expect(Fights.stormer({ id = "b", mood = 0.2 }, { id = "a", mood = 0.2 })).toBe("a")
		expect(Fights.stormer({ id = "x", mood = 0.2 }, { id = "9", mood = 0.2 })).toBe("9")
	end)
end)

describe("Fights.watching", function()
	it("is true within WATCH_RADIUS of any fight", function()
		local fights = { { x = 100, z = 100 }, { x = 0, z = 0 } }
		expect(Fights.watching(24, 0, fights)).toBe(true)
		expect(Fights.watching(24.01, 0, fights)).toBe(false)
		expect(Fights.watching(0, 0, {})).toBe(false)
	end)
end)

describe("Fights.gatherAt", function()
	it("is GATHER_RING from the fight, on the watcher's side", function()
		local x, z = Fights.gatherAt(10, 10, 10, 30)
		expect(x).toBeCloseTo(10)
		expect(z).toBeCloseTo(16)
	end)
	it("goes +x for a watcher on the fight's centre", function()
		local x, z = Fights.gatherAt(10, 10, 10, 10)
		expect(x).toBeCloseTo(16)
		expect(z).toBeCloseTo(10)
	end)
end)

describe("Fights.calm and Fights.breakUp", function()
	it("calm raises a mood to COOL_MOOD and never lowers one", function()
		expect(Fights.calm(0.1)).toBe(0.6)
		expect(Fights.calm(0.9)).toBe(0.9)
	end)
	it("breakUp calms both campers and sends them to cool off for COOL_OFF at COOL_OFF_SITE", function()
		local result = Fights.breakUp(0.1, 0.35)
		expect(result.moodA).toBe(0.6)
		expect(result.moodB).toBe(0.6)
		expect(result.coolLeft).toBe(45)
		expect(result.site).toBe("camp_office")
	end)
	it("a broken-up pair cannot pair again straight away", function()
		local result = Fights.breakUp(0.1, 0.1)
		expect(Fights.pair({ camper("1", 0, 0, result.moodA), camper("2", 1, 0, result.moodB) })).toBe(nil)
	end)
	it("the cool-off site is a real site with standing spots for a fight's two campers", function()
		-- More cooling-off campers than spots share them (CampService's activitySpot).
		local found = false
		for _, site in Sites.all() do
			if site.id == Fights.COOL_OFF_SITE then
				found = true
			end
		end
		expect(found).toBe(true)
		expect(#Spots.forSite(Fights.COOL_OFF_SITE) >= 2).toBe(true)
	end)
end)

describe("Fights.counselorStep", function()
	local fight = { x = 0, z = 0 }
	it("counts the time a counselor stands within COUNSELOR_RANGE", function()
		local nearFor, done = Fights.counselorStep(0, 0.5, fight, { { x = 50, z = 0 }, { x = 16, z = 0 } })
		expect(nearFor).toBe(0.5)
		expect(done).toBe(false)
	end)
	it("breaks the fight up after COUNSELOR_TIME seconds in range", function()
		local nearFor, done = Fights.counselorStep(4.5, 0.5, fight, { { x = 3, z = 4 } })
		expect(nearFor).toBe(5)
		expect(done).toBe(true)
	end)
	it("resets when no counselor is in range", function()
		local nearFor, done = Fights.counselorStep(4.5, 0.5, fight, { { x = 16.01, z = 0 } })
		expect(nearFor).toBe(0)
		expect(done).toBe(false)
	end)
end)

describe("Fights.label", function()
	it("marks a fight and a cool-off whatever the mood", function()
		expect(Fights.label(0.9, "fighting")).toBe("Fighting!")
		expect(Fights.label(0.1, "coolingOff")).toBe("Cooling off")
	end)
	it("names the mood by threshold", function()
		expect(Fights.label(1, nil)).toBe("Happy")
		expect(Fights.label(0.7, nil)).toBe("Happy")
		expect(Fights.label(0.69, nil)).toBe("Okay")
		expect(Fights.label(0.55, nil)).toBe("Okay")
		expect(Fights.label(0.54, nil)).toBe("Grumpy")
		expect(Fights.label(0.4, nil)).toBe("Grumpy")
		expect(Fights.label(0.39, nil)).toBe("Angry")
	end)
end)
