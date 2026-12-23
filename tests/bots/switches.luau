--!nocheck
-- One thing changed at a time, on a real player: a knob, walks that take no time, or a rule of the server's switched
-- off by handing it a changed copy of a shared module (Roblox.new's swaps). The server's code and the real modules stay
-- as they are. Not --!strict: the copies take any field.

local Fights = require("../../src/shared/Fights")
local MissingRules = require("../../src/shared/MissingRules")
local Players = require("./players")

local Switches = {}

-- base: the player; off: the rules switched off; hours: a cap, for a player that may never finish.
Switches.ROWS = table.freeze({
	robot = {
		base = "middling",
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
	["sharp, trouble first"] = { base = "sharp", knobs = { first = "trouble" }, hours = 30 },
	["middling, trouble first"] = { base = "middling", knobs = { first = "trouble" }, hours = 30 },
	["no fights"] = { base = "middling", off = { "fights" } },
	["nobody leaves"] = { base = "middling", off = { "leaving" } },
	["no fights, nobody leaves"] = { base = "middling", off = { "fights", "leaving" } },
	["no walking time"] = { base = "middling", instant = true },
	["no buying delay"] = { base = "middling", knobs = { noticeCash = 0, shopPanel = 1, tap = 0 } },
	["every trouble at once"] = { base = "middling", knobs = { noticeTrouble = 0, goes = 1 } },
	["no idling"] = { base = "middling", knobs = { idleShare = 0 } },
	["best payback first"] = { base = "middling", knobs = { order = "payback" } },
	["sharp, cheapest first"] = { base = "sharp", knobs = { order = "cheapest" } },
})
Switches.VARIANTS = table.freeze({
	"sharp, trouble first",
	"middling, trouble first",
	"no fights",
	"nobody leaves",
	"no fights, nobody leaves",
	"no walking time",
	"no buying delay",
	"every trouble at once",
	"no idling",
	"best payback first",
	"sharp, cheapest first",
})

function Switches.knobs(name)
	local row = Switches.ROWS[name]
	local knobs = table.clone(assert(Players.ROWS[if row then row.base else name], `no player {name}`))
	for knob, value in row and row.knobs or {} do
		knobs[knob] = value
	end
	return knobs
end

local function off(name)
	local set = {}
	for _, rule in Switches.ROWS[name] and Switches.ROWS[name].off or {} do
		set[rule] = true
	end
	return set
end

-- The copies the server gets; nil when no rule is off. Fresh for each run.
function Switches.swaps(name)
	local rules = off(name)
	if not next(rules) then
		return nil
	end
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
	return { Fights = table.freeze(fights), MissingRules = table.freeze(missing) }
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
