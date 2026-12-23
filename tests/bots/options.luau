--!strict
-- The `key=value` words of `just season-bots` (tests/bots/run.luau), read before anything is played: a run takes hours,
-- so a misspelled one stops here instead.

local Switches = require("./switches") :: any

export type Options = {
	players: { string }?,
	seeds: number?,
	jobs: number?,
	out: string?,
	resume: boolean?,
	switches: boolean?,
	variants: { string }?,
	variantSeeds: number?,
	one: string?,
	seed: number?,
}

local Options = {}

local function text(_: string, value: string): string
	return value
end
local function yes(key: string, value: string): boolean
	assert(value == "yes", `{key}={value}? It is {key}=yes, or left out`)
	return true
end
local function count(key: string, value: string): number
	local number = if string.match(value, "^%d+$") then tonumber(value) else nil
	assert(number and number > 0, `{key}={value}? It takes a whole number above 0`)
	return number
end
local function switches(_: string, value: string): { string }
	local names = string.split(value, ";")
	for _, name in names do
		assert(
			table.find(Switches.VARIANTS, name),
			`no switch {name}; there are {table.concat(Switches.VARIANTS, "; ")}`
		)
	end
	return names
end

local READ: { [string]: (string, string) -> any } = table.freeze({
	players = function(_: string, value: string): any
		return string.split(value, ",")
	end,
	seeds = count,
	jobs = count,
	out = text,
	resume = yes,
	switches = yes,
	variants = switches,
	variantSeeds = count,
	one = text,
	seed = count,
}) :: any

function Options.read(args: { string }): Options
	local options: any = {}
	for _, arg in args do
		local key, value = string.match(arg, "^(%w+)=(.*)$")
		assert(key and value, `what is {arg}?`)
		local read = READ[key]
		if not read then
			local known = {}
			for name in READ do
				table.insert(known, name)
			end
			table.sort(known)
			error(`no option {key}; there are {table.concat(known, ", ")}`)
		end
		options[key] = read(key, value)
	end
	assert(options.seed or not options.one, "one= needs a seed=")
	return options
end

return table.freeze(Options)
