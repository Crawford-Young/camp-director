--!nocheck
-- What the name of a run stands for: a player and its order ("sharp, payback"), or one of ROWS, which is one of those
-- with one thing changed: a knob, how it walks, or a rule of the server's switched off by handing it a changed copy of a
-- shared module (Roblox.new's swaps). The server's code and the real modules stay as they are. Not --!strict: the copies
-- take any field.

local Fights = require("../../src/shared/Fights")
local MissingRules = require("../../src/shared/MissingRules")
local Players = require("./players")

local Switches = {}

-- base: the player and its order; off: the rules switched off; walk, instant: Play.run's; hours: a cap, for a player
-- that may never finish.
Switches.ROWS = table.freeze({
	robot = {
		base = "middling, cheapest",
		instant = true,
		knobs = {
			noticeCash = 0,
			shopPanel = 1,
			tap = 0,
			detour = 1,
			noticeTrouble = 0,
			goes = 1,
			idleShare = 0,
			shoesMinutes = 0,
		},
	},
	["sharp, trouble first"] = { base = "sharp, cheapest", knobs = { first = "trouble" }, hours = 30 },
	["middling, trouble first"] = { base = "middling, cheapest", knobs = { first = "trouble" }, hours = 30 },
	["no fights"] = { base = "middling, cheapest", off = { "fights" } },
	["nobody leaves"] = { base = "middling, cheapest", off = { "leaving" } },
	["no fights, nobody leaves"] = { base = "middling, cheapest", off = { "fights", "leaving" } },
	["trails only"] = { base = "middling, cheapest", walk = "trails" },
	["up any bank"] = { base = "middling, cheapest", walk = "banks" },
	["sharp, up any bank"] = { base = "sharp, payback", walk = "banks" },
	["no walking time"] = { base = "middling, cheapest", instant = true },
	["no buying delay"] = { base = "middling, cheapest", knobs = { noticeCash = 0, shopPanel = 1, tap = 0 } },
	["every trouble at once"] = { base = "middling, cheapest", knobs = { noticeTrouble = 0, goes = 1 } },
	["no idling"] = { base = "middling, cheapest", knobs = { idleShare = 0 } },
})
Switches.VARIANTS = table.freeze({
	"sharp, trouble first",
	"middling, trouble first",
	"no fights",
	"nobody leaves",
	"no fights, nobody leaves",
	"trails only",
	"up any bank",
	"sharp, up any bank",
	"no walking time",
	"no buying delay",
	"every trouble at once",
	"no idling",
})

local function parts(name)
	local row = Switches.ROWS[name]
	local player, order = string.match(if row then row.base else name, "^(%w+), (%w+)$")
	assert(Players.ROWS[player] and Players.ORDERS[order], `no run {name}`)
	return player, order, row
end

function Switches.knobs(name)
	local player, _, row = parts(name)
	local knobs = table.clone(Players.ROWS[player])
	for knob, value in row and row.knobs or {} do
		knobs[knob] = value
	end
	return knobs
end

function Switches.order(name)
	return (select(2, parts(name)))
end

local function off(name)
	local set = {}
	for _, rule in Switches.ROWS[name] and Switches.ROWS[name].off or {} do
		set[rule] = true
	end
	return set
end

-- The copies the server gets; nil when no rule is off. Fresh for each run. Then the count of fights the switch itself
-- has ended, which the server says a counselor broke up.
function Switches.swaps(name)
	local rules = off(name)
	if not next(rules) then
		return nil
	end
	local forced = { count = 0 }
	local fights, missing = table.clone(Fights), table.clone(MissingRules)
	if rules.fights then
		function fights.pair()
			return nil, nil
		end
	end
	if rules.leaving then
		function missing.leaves()
			return false
		end
		function missing.check()
			return nil
		end
		-- A fight left too long sends one camper off. Here it ends then as if broken up, so both cool off: each tick
		-- CampService asks counselorStep and then stage of the same fight.
		local asked, due = "", {}
		function fights.counselorStep(nearFor, dt, fight, counselors)
			asked = `{fight.x},{fight.z}`
			if due[asked] then
				due[asked] = nil
				forced.count += 1
				return nearFor, true
			end
			return Fights.counselorStep(nearFor, dt, fight, counselors)
		end
		function fights.stage(elapsed)
			local stage = Fights.stage(elapsed)
			if stage == "stormOff" then
				due[asked] = true
				return "costly"
			end
			return stage
		end
	end
	return { Fights = table.freeze(fights), MissingRules = table.freeze(missing) }, forced
end

-- What Play.run takes to play it.
function Switches.options(name, seed)
	local row = Switches.ROWS[name] or {}
	local swaps, forced = Switches.swaps(name)
	return {
		knobs = Switches.knobs(name),
		order = Switches.order(name),
		seed = seed,
		walk = row.walk,
		instant = row.instant,
		hours = row.hours,
		swaps = swaps,
		forced = forced,
	}
end

-- What a run shows of the rules that were meant to be off: empty, or the switch did nothing.
function Switches.check(name, run)
	local rules, out = off(name), {}
	local function none(rule, keys)
		local count = 0
		for _, season in run.seasons do
			for _, key in keys do
				count += season[key]
			end
		end
		if rules[rule] and count > 0 then
			table.insert(out, `{rule} was off, but happened {count} times`)
		end
	end
	none("fights", { "fights", "stormedOff" })
	none("leaving", { "lost", "calledBack", "stormedOff" })
	return out
end

return table.freeze(Switches)
