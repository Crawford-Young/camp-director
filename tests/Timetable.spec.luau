--!strict
local Harness = require("./harness")
local CampDay = require("../src/shared/CampDay")
local Fights = require("../src/shared/Fights")
local Timetable = require("../src/shared/Timetable")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FINE = { fun = 80, food = 80, rest = 80 }

local function place(id: string, need: any, heads: number?, room: number?): Timetable.Place
	return { id = id, need = need, heads = heads or 0, room = room or 10 }
end

local MESS = place("messHall", "food")
local SNACK = place("snackShack", "food")
local FIRE = place("campfire", "fun")
local SOCCER = place("soccer", "fun")
local HAMMOCKS = place("hammocks", "rest")

describe("Timetable.goal", function()
	it("sends every camper to its own bed at lights out, whatever it needs", function()
		expect(Timetable.goal("lightsOut", { fun = 5, food = 5, rest = 90 }, { MESS, SOCCER }, 0)).toEqual({
			kind = "bed",
		})
	end)
	it("sends them to the mess hall from wake-up through breakfast, at lunch and at dinner, until the bell", function()
		for _, block in { "wakeUp", "breakfast", "lunch", "dinner" } do
			expect(Timetable.goal(block, FINE, { SOCCER, SNACK, MESS }, 0)).toEqual({
				kind = "activity",
				id = "messHall",
			})
		end
	end)
	it("feeds them at the snack shack without a mess hall", function()
		expect(Timetable.goal("lunch", FINE, { SOCCER, SNACK }, 0).id).toBe("snackShack")
	end)
	it("leaves them hungry with nowhere to eat", function()
		expect(Timetable.goal("lunch", FINE, { SOCCER }, 0)).toEqual({ kind = "idle", why = "Hungry: nowhere to eat" })
	end)
	it("gathers them at the campfire at dusk until the bell", function()
		expect(Timetable.goal("campfire", FINE, { SOCCER, FIRE }, 0)).toEqual({ kind = "activity", id = "campfire" })
	end)
	it("makes dusk free time without a campfire", function()
		expect(Timetable.goal("campfire", FINE, { SOCCER }, 0)).toEqual({
			kind = "activity",
			id = "soccer",
			seconds = Timetable.STOP_SECONDS,
		})
	end)
	it("spreads them over the activities, the quietest first, never to eat", function()
		local places = { MESS, place("soccer", "fun", 3), place("tennis", "fun", 1), place("hammocks", "rest", 2) }
		expect(Timetable.goal("morning", FINE, places, 0).id).toBe("tennis")
	end)
	it("breaks a tie by the roll", function()
		local places = { SOCCER, HAMMOCKS }
		expect(Timetable.goal("afternoon", FINE, places, 0).id).toBe("soccer")
		expect(Timetable.goal("afternoon", FINE, places, 0.49).id).toBe("soccer")
		expect(Timetable.goal("afternoon", FINE, places, 0.5).id).toBe("hammocks")
		expect(Timetable.goal("afternoon", FINE, places, 0.99).id).toBe("hammocks")
	end)
	it("fills a place's spots before crowding a smaller one", function()
		local places = { place("tennis", "fun", 4, 4), place("soccer", "fun", 9, 12) }
		expect(Timetable.goal("morning", FINE, places, 0).id).toBe("soccer")
	end)
	it("still sends them somewhere once every place is full, the least crowded", function()
		local places = { place("tennis", "fun", 5, 4), place("soccer", "fun", 12, 12) }
		expect(Timetable.goal("morning", FINE, places, 0).id).toBe("tennis")
	end)
	it("answers the lowest need under TOP_UP first, food included", function()
		local places = { MESS, SOCCER, place("hammocks", "rest", 5) }
		expect(Timetable.goal("morning", { fun = 45, food = 40, rest = 30 }, places, 0).id).toBe("hammocks")
		expect(Timetable.goal("morning", { fun = 45, food = 40, rest = 60 }, places, 0).id).toBe("messHall")
		expect(Timetable.goal("morning", { fun = 30, food = 40, rest = 45 }, places, 0).id).toBe("soccer")
		expect(Timetable.goal("morning", { fun = 80, food = 50, rest = 80 }, places, 0).id).toBe("soccer")
	end)
	it("goes on to the next-lowest need when no place fills the lowest", function()
		expect(Timetable.goal("morning", { fun = 45, food = 20, rest = 40 }, { SOCCER, HAMMOCKS }, 0).id).toBe(
			"hammocks"
		)
	end)
	it("leaves them bored with nothing to do, a mess hall not being something to do", function()
		expect(Timetable.goal("morning", FINE, {}, 0)).toEqual({ kind = "idle", why = "Bored: nothing to do" })
		expect(Timetable.goal("morning", FINE, { MESS }, 0).kind).toBe("idle")
	end)
	it("has a goal for every block of the day", function()
		for _, blocks in { CampDay.DEFAULT.day, CampDay.DEFAULT.night } do
			for _, block in blocks do
				local goal = Timetable.goal(block.id, FINE, { MESS, FIRE, SOCCER }, 0)
				expect(goal.kind).toBe(if block.id == "lightsOut" then "bed" else "activity")
			end
		end
	end)
	it("rejects a roll outside [0, 1)", function()
		for _, roll in { -0.1, 1 } do
			expect(function()
				Timetable.goal("morning", FINE, { SOCCER }, roll)
			end).toThrow("roll must be in [0, 1)")
		end
	end)
end)

describe("Timetable.answersBell", function()
	it("lets a camper finish its meal first", function()
		expect(Timetable.answersBell("food", { fun = 80, food = 89.9, rest = 80 })).toBe(false)
		expect(Timetable.answersBell("food", { fun = 80, food = 90, rest = 80 })).toBe(true)
	end)
	it("is at once from anywhere else, however hungry", function()
		expect(Timetable.answersBell("fun", { fun = 10, food = 10, rest = 10 })).toBe(true)
		expect(Timetable.answersBell(nil, { fun = 10, food = 10, rest = 10 })).toBe(true)
	end)
end)

describe("Timetable.goesHome", function()
	it("is once the stay is over", function()
		expect(Timetable.goesHome(0.5, "morning")).toBe(false)
		expect(Timetable.goesHome(0, "morning")).toBe(true)
		expect(Timetable.goesHome(-20, "campfire")).toBe(true)
	end)
	it("waits out the night's sleep", function()
		expect(Timetable.goesHome(-20, "lightsOut")).toBe(false)
	end)
end)

describe("Timetable.feeling", function()
	it("names the lowest need once it is under LOW", function()
		expect(Timetable.feeling({ fun = 80, food = 29, rest = 80 })).toBe("hungry")
		expect(Timetable.feeling({ fun = 80, food = 29, rest = 20 })).toBe("tired")
		expect(Timetable.feeling({ fun = 10, food = 29, rest = 20 })).toBe("bored")
	end)
	it("is nil when none is", function()
		expect(Timetable.feeling({ fun = 30, food = 30, rest = 30 })).toBe(nil)
	end)
	it("shows from where an unmet need starts to sour the mood", function()
		expect(Timetable.LOW).toBe(Fights.UNMET_BELOW)
	end)
end)

describe("Timetable.freeBed", function()
	it("is the lowest bed nobody has", function()
		expect(Timetable.freeBed({}, { 4 }, 16)).toBe(1)
		expect(Timetable.freeBed({ [1] = true, [3] = true }, { 4 }, 16)).toBe(2)
		expect(Timetable.freeBed({ [1] = true, [2] = true, [3] = true }, { 4 }, 16)).toBe(4)
	end)
	it("goes on to the next cabin's first number once a cabin's real beds are taken", function()
		expect(Timetable.freeBed({ [1] = true, [2] = true }, { 2, 3 }, 16)).toBe(17)
		expect(Timetable.freeBed({ [1] = true, [2] = true, [17] = true }, { 2, 3 }, 16)).toBe(18)
	end)
	it("offers a grown lodge's new beds, everyone else keeping theirs", function()
		local taken = { [1] = true, [2] = true, [17] = true }
		expect(Timetable.freeBed(taken, { 2, 1 }, 16)).toBe(nil)
		expect(Timetable.freeBed(taken, { 4, 1 }, 16)).toBe(3)
	end)
	it("is nil when every bed is taken", function()
		expect(Timetable.freeBed({ [1] = true, [2] = true }, { 2 }, 16)).toBe(nil)
		expect(Timetable.freeBed({}, {}, 16)).toBe(nil)
	end)
end)

describe("Timetable.bunk", function()
	it("counts a fixed stride of numbers to each cabin", function()
		for bed, want in { [1] = { 1, 1 }, [16] = { 1, 16 }, [17] = { 2, 1 }, [179] = { 12, 3 } } do
			expect({ Timetable.bunk(bed, 16) }).toEqual(want)
		end
	end)
	it("rejects anything but a whole bed number from 1", function()
		for _, bed in { 0, 1.5 } do
			expect(function()
				Timetable.bunk(bed, 16)
			end).toThrow("bed must be a whole number >= 1")
		end
	end)
end)

describe("Timetable.SNEAK_CHANCE_PER_SECOND", function()
	it("tempts about one unsupervised sleeper in four in a night", function()
		-- 120 s of lights out, about 50 of them spent walking from the campfire to the cabins
		local out = 1 - (1 - Timetable.SNEAK_CHANCE_PER_SECOND) ^ 70
		expect(out > 0.2 and out < 0.3).toBe(true)
	end)
end)

describe("Timetable.text", function()
	it("is the time and the block", function()
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 0))).toBe("6:00 AM  ·  Wake-up")
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 30))).toBe("6:40 AM  ·  Breakfast")
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 540))).toBe("6:00 PM  ·  Campfire")
	end)
	it("reads 12 at noon and at midnight", function()
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 270))).toBe("12:00 PM  ·  Lunch")
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 630))).toBe("12:00 AM  ·  Lights out")
	end)
	it("moves on every 5 minutes", function()
		-- 45 s an hour by day: 3.75 s is 5 minutes
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 3.7))).toBe("6:00 AM  ·  Wake-up")
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 3.8))).toBe("6:05 AM  ·  Wake-up")
		-- The clock comes out a hair under 0:20 here
		expect(Timetable.text(CampDay.at(CampDay.DEFAULT, 635))).toBe("12:20 AM  ·  Lights out")
	end)
end)
