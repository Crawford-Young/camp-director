--!strict
-- Camper mood and the fights it starts (camp-director#14). Pure and deterministic: no random number decides anything,
-- so the same camp state always gives the same fight. Callers pass values in.
--
-- Mood is its own slow value, not Needs.happiness: a need refills in seconds, a mood takes a minute to mend. It moves
-- by the named rates below. Rating still reads Needs.happiness, so the pacing model's mean happiness (#17) is
-- untouched; fights reach the stars only through `penalty`.

local Needs = require("./Needs")
local Sites = require("./Sites")

type Point = Sites.Point

-- What a camper feels this tick. `at`: the need of the activity it is at (food is a meal, rest a sleep), nil when not
-- at one. `offered`: the needs some activity in camp fills (Fights.offered). `supervised`: a counselor watches it.
-- `watching`: within WATCH_RADIUS of a fight.
export type Conditions = {
	at: Needs.NeedName?,
	needs: Needs.Needs,
	offered: { [Needs.NeedName]: boolean },
	supervised: boolean,
	watching: boolean,
}

-- A camper as pair() sees it. `busy`: it can't be drawn into a fight (Fights.canFight of its state is false).
export type Camper = { id: string, x: number, z: number, mood: number, busy: boolean }

export type Stage = "brawl" | "costly" | "stormOff"
export type FightState = "fighting" | "coolingOff"
export type BreakUp = { moodA: number, moodB: number, coolLeft: number, site: string }

local Fights = {}

-- Mood ----------------------------------------------------------------------------------------------------------------

Fights.MAX = 1
Fights.START = 0.8 -- an arriving camper's mood
Fights.UNMET_BELOW = 30 -- a need under this is unmet: fun is bored, food is hungry, rest is tired
-- Per second; every rule that holds adds up.
Fights.RISE = 0.03 -- at an activity, a meal or asleep, with no other need unmet
Fights.UNMET_FALL = 0.011 -- each unmet need the camp has an activity for (on the way, or waiting)
Fights.UNSERVED_FALL = 0.025 -- each unmet need nothing in camp fills
Fights.SUPERVISED_RISE = 0.005
Fights.UNSUPERVISED_FALL = 0.0075
Fights.WATCH_FALL = 0.01

-- The camper's mood after `dt` seconds of `conditions`, clamped to 0..MAX. The need being filled never counts as unmet.
function Fights.step(mood: number, dt: number, conditions: Conditions): number
	assert(dt >= 0 and dt < math.huge, `dt must be >= 0 and finite, got {dt}`)
	local rate = 0
	for _, name in Needs.NAMES do
		if name ~= conditions.at and conditions.needs[name] < Fights.UNMET_BELOW then
			rate -= if conditions.offered[name] then Fights.UNMET_FALL else Fights.UNSERVED_FALL
		end
	end
	if conditions.at and rate == 0 then
		rate += Fights.RISE
	end
	rate += if conditions.supervised then Fights.SUPERVISED_RISE else -Fights.UNSUPERVISED_FALL
	if conditions.watching then
		rate -= Fights.WATCH_FALL
	end
	return math.clamp(mood + rate * dt, 0, Fights.MAX)
end

-- The needs that `activities` (id -> true, those campers can go to) fill, by `catalog` (Economy.ACTIVITIES).
function Fights.offered(
	activities: { [string]: boolean },
	catalog: { { id: string, need: Needs.NeedName } }
): { [Needs.NeedName]: boolean }
	local out: { [Needs.NeedName]: boolean } = {}
	for _, entry in catalog do
		if activities[entry.id] then
			out[entry.need] = true
		end
	end
	return out
end

-- Who fights ----------------------------------------------------------------------------------------------------------

Fights.FIGHT_MOOD = 0.4 -- both campers under this to fight
Fights.FIGHT_RANGE = 6 -- studs apart at most
Fights.CAMPERS_PER_FIGHT = 16

-- What campers do while they are free to be drawn into a fight. One arriving, being brought back, straying, missing,
-- leaving, asleep, cooling off or already fighting is not.
local MAY_FIGHT = table.freeze({ walking = true, activity = true, idle = true, watching = true })
-- And while they stop to watch one: not at an activity, which they finish.
local MAY_WATCH = table.freeze({ walking = true, idle = true })

function Fights.canFight(state: string): boolean
	return (MAY_FIGHT :: { [string]: boolean })[state] == true
end

function Fights.canWatch(state: string): boolean
	return (MAY_WATCH :: { [string]: boolean })[state] == true
end

-- Whether id `a` comes before id `b`: as numbers when both are (CampService's ids are arrival orders), else as text.
local function before(a: string, b: string): boolean
	local na, nb = tonumber(a), tonumber(b)
	if na and nb and na ~= nb then
		return na < nb
	end
	return a < b
end

-- Fights the camp may run at once among `campers`: one per CAMPERS_PER_FIGHT, at least one.
function Fights.cap(campers: number): number
	return math.max(1, campers // Fights.CAMPERS_PER_FIGHT)
end

-- The fight to start, lower id first: two free campers both under FIGHT_MOOD and within FIGHT_RANGE, the pair with
-- the lowest combined mood, ties to the lowest ids. Nil when none can, or `active` fights already fill the cap.
function Fights.pair(campers: { Camper }, active: number?): (string?, string?)
	if (active or 0) >= Fights.cap(#campers) then
		return nil, nil
	end
	local bestA, bestB, bestMood = nil :: string?, nil :: string?, math.huge
	for i, a in campers do
		if not a.busy and a.mood < Fights.FIGHT_MOOD then
			for j = i + 1, #campers do
				local b = campers[j]
				if
					not b.busy
					and b.mood < Fights.FIGHT_MOOD
					and (a.x - b.x) ^ 2 + (a.z - b.z) ^ 2 <= Fights.FIGHT_RANGE ^ 2
				then
					local lo, hi = a.id, b.id
					if before(hi, lo) then
						lo, hi = hi, lo
					end
					local combined = a.mood + b.mood
					local better = combined < bestMood
					if not better and combined == bestMood then
						local bA, bB = bestA :: string, bestB :: string
						better = before(lo, bA) or (lo == bA and before(hi, bB))
					end
					if better then
						bestA, bestB, bestMood = lo, hi, combined
					end
				end
			end
		end
	end
	return bestA, bestB
end

-- A fight's timeline --------------------------------------------------------------------------------------------------

Fights.COSTLY_AT = 30 -- seconds in, it starts costing stars
Fights.STORM_OFF_AT = 75 -- seconds in, one camper storms off towards the boundary
Fights.STAR_PENALTY = 0.5 -- stars each costly fight takes

function Fights.stage(elapsed: number): Stage
	assert(elapsed >= 0, `elapsed must be >= 0, got {elapsed}`)
	if elapsed >= Fights.STORM_OFF_AT then
		return "stormOff"
	elseif elapsed >= Fights.COSTLY_AT then
		return "costly"
	end
	return "brawl"
end

-- The stars a fight `elapsed` seconds in takes; sum over the running fights for Rating's `penalty` input.
function Fights.penalty(elapsed: number): number
	return if Fights.stage(elapsed) == "costly" then Fights.STAR_PENALTY else 0
end

-- Which of the two storms off: the lower mood, ties to the lowest id.
function Fights.stormer(a: { id: string, mood: number }, b: { id: string, mood: number }): string
	if a.mood ~= b.mood then
		return if a.mood < b.mood then a.id else b.id
	end
	return if before(a.id, b.id) then a.id else b.id
end

-- Watchers ------------------------------------------------------------------------------------------------------------

Fights.WATCH_RADIUS = 24 -- studs from a fight's centre that campers watch it from
Fights.GATHER_RING = 6 -- studs from the centre that watchers gather at

-- Whether (x, z) is within WATCH_RADIUS of any fight centre.
function Fights.watching(x: number, z: number, fights: { Point }): boolean
	for _, f in fights do
		if (x - f.x) ^ 2 + (z - f.z) ^ 2 <= Fights.WATCH_RADIUS ^ 2 then
			return true
		end
	end
	return false
end

-- Where a watcher at (x, z) gathers round a fight at (fx, fz): GATHER_RING out on its own side (+x when on the centre).
function Fights.gatherAt(fx: number, fz: number, x: number, z: number): (number, number)
	local dx, dz = x - fx, z - fz
	local d = math.sqrt(dx * dx + dz * dz)
	if d == 0 then
		dx, dz, d = 1, 0, 1
	end
	return fx + dx / d * Fights.GATHER_RING, fz + dz / d * Fights.GATHER_RING
end

-- Breaking up ---------------------------------------------------------------------------------------------------------

Fights.COOL_OFF = 45 -- seconds both campers cool off, once there
Fights.COOL_MOOD = 0.6 -- the mood a broken-up camper is raised to: above FIGHT_MOOD, so no refight at once
Fights.COOL_OFF_SITE = "camp_office" -- where they cool off: a free standing spot of Spots.forSite
Fights.COUNSELOR_RANGE = 16 -- studs from the fight's centre
Fights.COUNSELOR_TIME = 5 -- seconds a counselor stays in range to break it up

-- A mood raised to at least COOL_MOOD.
function Fights.calm(mood: number): number
	return math.max(mood, Fights.COOL_MOOD)
end

-- A broken-up fight: both campers calmed, sent to COOL_OFF_SITE for COOL_OFF seconds.
function Fights.breakUp(moodA: number, moodB: number): BreakUp
	return {
		moodA = Fights.calm(moodA),
		moodB = Fights.calm(moodB),
		coolLeft = Fights.COOL_OFF,
		site = Fights.COOL_OFF_SITE,
	}
end

-- The seconds some counselor has stood within COUNSELOR_RANGE of the fight after `dt` more (back to 0 when none is),
-- and whether that breaks it up.
function Fights.counselorStep(nearFor: number, dt: number, fight: Point, counselors: { Point }): (number, boolean)
	for _, c in counselors do
		if (c.x - fight.x) ^ 2 + (c.z - fight.z) ^ 2 <= Fights.COUNSELOR_RANGE ^ 2 then
			local t = nearFor + dt
			return t, t >= Fights.COUNSELOR_TIME
		end
	end
	return 0, false
end

-- The camper list -----------------------------------------------------------------------------------------------------

Fights.HAPPY_AT = 0.7 -- "Happy" from here up
Fights.GRUMPY_BELOW = 0.55 -- "Grumpy" under this, "Angry" under FIGHT_MOOD, "Okay" between

function Fights.label(mood: number, state: FightState?): string
	if state == "fighting" then
		return "Fighting!"
	elseif state == "coolingOff" then
		return "Cooling off"
	elseif mood >= Fights.HAPPY_AT then
		return "Happy"
	elseif mood >= Fights.GRUMPY_BELOW then
		return "Okay"
	elseif mood >= Fights.FIGHT_MOOD then
		return "Grumpy"
	end
	return "Angry"
end

return table.freeze(Fights)
