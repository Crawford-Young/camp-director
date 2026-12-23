--!strict
-- Six seasons for each headless player and seed, in parallel processes, and the report. `just season-bots`, or:
--   lune run tests/bots/run [players=sharp,robot] [seeds=5] [jobs=4] [out=file.json] [resume=yes] [frame=0.25]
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

local options: { [string]: string } = {}
for _, arg in process.args do
	local key, value = string.match(arg, "^(%w+)=(.*)$")
	assert(key and value, `what is {arg}?`)
	options[key] = value
end

if options.one then
	local name = options.one
	local row = Switches.ROWS[name] or {}
	local run = Play.run({
		knobs = Switches.knobs(name),
		seed = assert(tonumber(options.seed)),
		frame = tonumber(options.frame),
		instant = row.instant,
		hours = row.hours,
		swaps = Switches.swaps(name),
	})
	for _, text in Switches.check(name, run) do
		table.insert(run.problems, text)
	end
	print(Report.encode(run))
	process.exit(0)
end

local names = if options.players then string.split(options.players, ",") else { "sharp", "middling", "sloppy", "robot" }
local variants: { string } = if options.variants
	then string.split(options.variants, ";")
	elseif options.switches then Switches.VARIANTS
	else {}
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
			local args = { "run", "tests/bots/run", `one={job.name}`, `seed={job.seed}` }
			if options.frame then
				table.insert(args, `frame={options.frame}`)
			end
			local began = os.clock()
			local done = process.exec("lune", args)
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

print("knob: sharp / middling / sloppy")
for knob, why in Players.WHY :: any do
	local rows = Players.ROWS :: any
	print(`{knob}: {rows.sharp[knob]} / {rows.middling[knob]} / {rows.sloppy[knob]}  {why}`)
end
print("\nstars: the median shown / the lowest. gone at once: campers missing at a time, of the beds. beds %: the share")
print(
	"that pays. *by the player + by counselors. rebuy/unbuilt %: of the season, spent waiting for sites owned before /"
)
print("with any of them still missing, 100 if one never came back.\n")
for _, name in names do
	print(Report.player(name, runsOf(name, seeds)) .. "\n")
end
for _, name in variants do
	print(Report.player(name, runsOf(name, variantSeeds)) .. "\n")
end
if #variants > 0 then
	print(
		"One thing changed at a time, hours in all against the same seeds unchanged. The differences don't add up: each"
	)
	print("is measured with everything else left as it was.")
end
for _, name in variants do
	local base = Switches.ROWS[name].base
	if results[base] then
		print("  " .. Report.against(name, runsOf(name, variantSeeds), base, runsOf(base, seeds)))
	end
end
