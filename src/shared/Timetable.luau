--!strict
-- Where each block of the camp day (CampDay) sends a camper (camp-director#11): meals to eat, owned activities spread
-- over the campers, the campfire at dusk, its own bunk at lights out. Pure; callers pass values in.

local CampDay = require("./CampDay")
local Needs = require("./Needs")

-- What a camper does next. "activity": go to `id` and stay `seconds`, or until the next bell when nil. "bed": its own
-- bunk. "idle": the camp has nowhere for this block, and `why` says so.
export type Goal = {
	kind: "activity" | "bed" | "idle",
	id: string?,
	seconds: number?,
	why: string?,
}

-- An owned activity a camper can go to: the need it fills, the campers at it or on the way, and its standing spots.
export type Place = { id: string, need: Needs.NeedName, heads: number, room: number }

local Timetable = {}

Timetable.LOW = 30 -- a need under this shows on the camper (Fights.UNMET_BELOW)
Timetable.TOP_UP = 50 -- in an activity block, a need under this comes before spreading out
Timetable.FED = 90 -- a camper still on its way to a meal at the bell eats up to this first
Timetable.STOP_SECONDS = 40 -- at each activity in an activity block
-- Per second, an unsupervised sleeper's chance to sneak out: about one in four over a night's sleep.
Timetable.SNEAK_CHANCE_PER_SECOND = 1 / 240

local MEALS: { [string]: boolean } = { wakeUp = true, breakfast = true, lunch = true, dinner = true }
-- Where to eat, best first.
local KITCHENS = { "messHall", "snackShack" }
local CAMPFIRE = "campfire"
local LIGHTS_OUT = "lightsOut"
local FEELING: { [string]: string } = { fun = "bored", food = "hungry", rest = "tired" }

local function find(places: { Place }, id: string): Place?
	for _, place in places do
		if place.id == id then
			return place
		end
	end
	return nil
end

-- The place among those filling `need` (any but food when nil) with the fewest campers, one with a free spot first;
-- `roll` in [0, 1) breaks ties.
local function quietest(places: { Place }, need: Needs.NeedName?, roll: number): Place?
	local best: { Place } = {}
	local fewest = math.huge
	for _, place in places do
		local fits = if need then place.need == need else place.need ~= "food"
		if fits then
			local heads = place.heads + (if place.heads >= place.room then 1e6 else 0)
			if heads < fewest then
				best, fewest = {}, heads
			end
			if heads == fewest then
				table.insert(best, place)
			end
		end
	end
	return if #best > 0 then best[math.floor(roll * #best) + 1] else nil
end

-- Free time: the lowest need under TOP_UP that a place fills, else the quietest activity.
local function free(needs: Needs.Needs, places: { Place }, roll: number): Goal
	local pick: Place? = nil
	local lowest = Timetable.TOP_UP
	for _, name in Needs.NAMES do
		if needs[name] < lowest then
			local place = quietest(places, name, roll)
			if place then
				pick, lowest = place, needs[name]
			end
		end
	end
	pick = pick or quietest(places, nil, roll)
	if pick then
		return { kind = "activity", id = pick.id, seconds = Timetable.STOP_SECONDS }
	end
	return { kind = "idle", why = "Bored: nothing to do" }
end

-- What the block sends a camper with `needs` to, among `places`; `roll` in [0, 1) breaks ties. Breakfast is walked to
-- from wake-up on. With no campfire ring, dusk is free time.
function Timetable.goal(blockId: string, needs: Needs.Needs, places: { Place }, roll: number): Goal
	assert(roll >= 0 and roll < 1, `roll must be in [0, 1), got {roll}`)
	if blockId == LIGHTS_OUT then
		return { kind = "bed" }
	elseif MEALS[blockId] then
		for _, id in KITCHENS do
			if find(places, id) then
				return { kind = "activity", id = id }
			end
		end
		return { kind = "idle", why = "Hungry: nowhere to eat" }
	elseif blockId == CAMPFIRE and find(places, CAMPFIRE) then
		return { kind = "activity", id = CAMPFIRE }
	end
	return free(needs, places, roll)
end

-- Whether a camper answers the bell now. `need` is what the place it is at or walking to fills (nil for none): one
-- that is eating, or on its way to, finishes the meal first.
function Timetable.answersBell(need: Needs.NeedName?, needs: Needs.Needs): boolean
	return need ~= "food" or needs.food >= Timetable.FED
end

-- Whether a camper whose stay has `stayLeft` seconds to run goes home now: nobody leaves during lights out.
function Timetable.goesHome(stayLeft: number, blockId: string): boolean
	return stayLeft <= 0 and blockId ~= LIGHTS_OUT
end

-- How the camper's lowest need under LOW shows: "bored", "hungry" or "tired"; nil when none is.
function Timetable.feeling(needs: Needs.Needs): string?
	local name, value = Needs.lowest(needs)
	return if value < Timetable.LOW then FEELING[name] else nil
end

-- The lowest free bed number, nil when every one is in `taken`. `beds` is how many each cabin slot has; each slot's
-- numbers start `stride` after the last one's, the most beds a slot can have, so a lodge that grows renumbers nobody.
function Timetable.freeBed(taken: { [number]: boolean }, beds: { number }, stride: number): number?
	for slot, count in beds do
		for place = 1, count do
			local bed = (slot - 1) * stride + place
			if not taken[bed] then
				return bed
			end
		end
	end
	return nil
end

-- The cabin slot and the place in it (both from 1) of bed number `bed`, numbered as in freeBed.
function Timetable.bunk(bed: number, stride: number): (number, number)
	assert(bed >= 1 and bed == math.floor(bed), `bed must be a whole number >= 1, got {bed}`)
	return (bed - 1) // stride + 1, (bed - 1) % stride + 1
end

-- The HUD's line for `now`, to the last 5 minutes: "6:40 AM  ·  Breakfast".
function Timetable.text(now: CampDay.Now): string
	local minutes = math.floor(now.clock * 12 + 1e-6) * 5
	local hour = minutes // 60
	local shown = if hour % 12 == 0 then 12 else hour % 12
	return string.format("%d:%02d %s  ·  %s", shown, minutes % 60, if hour < 12 then "AM" else "PM", now.block.name)
end

return table.freeze(Timetable)
