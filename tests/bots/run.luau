--!strict
-- Six seasons for each headless player, buying order and seed, in parallel processes, and the report. `just season-bots`:
--   lune run tests/bots/run [players=sharp,robot] [seeds=5] [jobs=4] [out=file.json] [resume=yes]
--     [switches=yes]     every variant of tests/bots/switches.luau too, on the first `variantSeeds` seeds (3)
--     [variants=a;b]     or only these
-- A run takes minutes. `out` is written again after each one, and `resume` keeps the runs already in it: only for a file
-- made by the same code.

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local stdio = require("@lune/stdio")
local task = require("@lune/task")

local Play = require("./play")
local Players = require("./players")
local Report = require("./report")
local Switches = require("./switches") :: any

local OPTIONS = table.freeze({
	"players",
	"seeds",
	"jobs",
	"out",
	"resume",
	"switches",
	"variants",
	"variantSeeds",
	"one",
	"seed",
})
local options: { [string]: string } = {}
for _, arg in process.args do
	local key, value = string.match(arg, "^(%w+)=(.*)$")
	assert(key and value, `what is {arg}?`)
	assert(table.find(OPTIONS, key), `no option {key}; there are {table.concat(OPTIONS, ", ")}`)
	options[key] = value
end

if options.one then
	local name = options.one
	local row = Switches.ROWS[name] or {}
	local swaps, forced = Switches.swaps(name)
	local run = Play.run({
		knobs = Switches.knobs(name),
		order = Switches.order(name),
		seed = assert(tonumber(options.seed)),
		walk = row.walk,
		instant = row.instant,
		hours = row.hours,
		swaps = swaps,
		forced = forced,
	})
	for _, text in Switches.check(name, run) do
		table.insert(run.problems, text)
	end
	print(Report.encode(run))
	process.exit(0)
end

-- Each player's runs, a column of its table each: one for either order, and the robot's in the formula's.
local players = if options.players
	then string.split(options.players, ",")
	else { "sharp", "middling", "sloppy", "robot" }
local function columns(player: string): { { name: string, run: string } }
	if player == "robot" then
		return { { name = Players.ORDERS.cheapest, run = "robot" } }
	end
	local out = {}
	for _, order in { "payback", "cheapest" } do
		table.insert(out, { name = Players.ORDERS[order], run = `{player}, {order}` })
	end
	return out
end
local names: { string } = {}
for _, player in players do
	for _, column in columns(player) do
		table.insert(names, column.run)
	end
end
local variants: { string } = if options.variants
	then string.split(options.variants, ";")
	elseif options.switches then Switches.VARIANTS
	else {}
for _, name in variants do
	assert(table.find(Switches.VARIANTS, name), `no switch {name}; there are {table.concat(Switches.VARIANTS, "; ")}`)
end
local seeds = tonumber(options.seeds) or 5
local variantSeeds = math.min(tonumber(options.variantSeeds) or 3, seeds)

-- By name, then by seed as text: runs end in any order.
local results: { [string]: { [string]: any } } = {}
if options.resume and options.out and fs.isFile(options.out) then
	results = serde.decode("json", fs.readFile(options.out))
end
local waiting: { { name: string, seed: number } } = {}
local function plan(list: { string }, count: number)
	for seed = 1, count do
		for _, name in list do
			Switches.knobs(name) -- an unknown name stops here
			results[name] = results[name] or {}
			if not results[name][tostring(seed)] then
				table.insert(waiting, { name = name, seed = seed })
			end
		end
	end
end
plan(names, seeds)
plan(variants, variantSeeds)

local left = #waiting
local failed = false
for _ = 1, tonumber(options.jobs) or 4 do
	task.spawn(function()
		while #waiting > 0 do
			local job = table.remove(waiting, 1) :: { name: string, seed: number }
			local began = os.clock()
			local done = process.exec("lune", { "run", "tests/bots/run", `one={job.name}`, `seed={job.seed}` })
			left -= 1
			if done.ok then
				results[job.name][tostring(job.seed)] = serde.decode("json", done.stdout)
				if options.out then
					fs.writeFile(`{options.out}.part`, Report.encode(results))
					fs.move(`{options.out}.part`, options.out, true)
				end
				local took = os.clock() - began
				stdio.ewrite(string.format("%s, seed %d: %.0f s, %d to go\n", job.name, job.seed, took, left))
			else
				failed = true
				stdio.ewrite(`{job.name}, seed {job.seed} failed: {done.stderr}\n`)
			end
		end
	end)
end
while left > 0 do
	task.wait(0.2)
end
if failed then
	process.exit(1)
end

local function runsOf(name: string, count: number): { any }
	local runs = {}
	for seed = 1, count do
		runs[seed] = results[name][tostring(seed)]
	end
	return runs
end

print("The players: every number is a guess at a person, not a measurement. sharp / middling / sloppy")
for knob, why in Players.WHY :: any do
	local rows = Players.ROWS :: any
	print(`  {knob}: {rows.sharp[knob]} / {rows.middling[knob]} / {rows.sloppy[knob]}  {why}`)
end
print("\n" .. Report.LEGEND .. "\n")
for _, player in players do
	local runs = {}
	for i, column in columns(player) do
		runs[i] = { name = column.name, runs = runsOf(column.run, seeds) }
	end
	print(Report.player(player, runs) .. "\n")
end
for _, name in variants do
	print(Report.player(name, { { name = Switches.ROWS[name].base, runs = runsOf(name, variantSeeds) } }) .. "\n")
end
if #variants > 0 then
	print("One thing changed at a time, hours in all against the same seeds unchanged. The differences don't add up:")
	print("each is measured with everything else left as it was.")
end
for _, name in variants do
	local base = Switches.ROWS[name].base
	if results[base] then
		print("  " .. Report.against(name, runsOf(name, variantSeeds), base, runsOf(base, seeds)))
	end
end
