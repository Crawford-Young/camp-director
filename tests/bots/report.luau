--!strict
-- What the runs add up to: medians and ranges, the owner's limits, the tables. Pure.

local Economy = require("../../src/shared/Economy")
local Pacing = require("../../src/shared/Pacing")

type Run = { [string]: any }

-- One way of playing: its name and its runs, one a seed.
type Column = { name: string, runs: { Run } }

local Report = {}

Report.LEGEND = [[
Every table shows medians, with (least-most) or /worst after them. "formula" is Pacing.simulate, which prices are set by.
In the second table: a money wait is how long until the camp had the cash for a purchase, a whole wait until it was made.
gone at once: campers missing at a time, of the beds. beds %: the share that pays. fights ended: by the player + by
counselors. rebuy %: of the season, spent waiting for sites owned before; unbuilt %: with any of them still missing (100:
one never came back).]]

Report.MONEY_LIMIT = 15
Report.REBUILD_LIMIT = 0.2

-- Median, least and most.
function Report.spread(values: { number }): (number, number, number)
	assert(#values > 0, "nothing to take the median of")
	local sorted = table.clone(values)
	table.sort(sorted)
	local mid = (#sorted + 1) / 2
	return (sorted[math.floor(mid)] + sorted[math.ceil(mid)]) / 2, sorted[1], sorted[#sorted]
end

-- `value` as JSON with its keys in order, so the same run is the same bytes.
function Report.encode(value: any): string
	if type(value) == "table" then
		local parts: { string } = {}
		if #value > 0 or next(value) == nil then
			for _, each in value do
				table.insert(parts, Report.encode(each))
			end
			return `[{table.concat(parts, ",")}]`
		end
		local keys: { string } = {}
		for key in value do
			table.insert(keys, key)
		end
		table.sort(keys)
		for _, key in keys do
			table.insert(parts, `{Report.encode(key)}:{Report.encode(value[key])}`)
		end
		return `\{{table.concat(parts, ",")}}`
	elseif type(value) == "string" then
		local escaped = string.gsub(value, '[%c"\\]', function(c: string): string
			return string.format("\\u%04x", string.byte(c))
		end)
		return `"{escaped}"`
	end
	return tostring(value)
end

-- One number of one season, from every run that finished that season.
local function column(runs: { Run }, season: number, key: string): { number }
	local values: { number } = {}
	for _, run in runs do
		local row = run.seasons[season]
		if row and row.done then
			table.insert(values, row[key])
		end
	end
	return values
end

-- The seasons at least one run finished.
local function finishedSeasons(runs: { Run }): number
	local count = 0
	while #column(runs, count + 1, "minutes") > 0 do
		count += 1
	end
	return count
end

local function hours(run: Run): number
	local total = 0
	for _, season in run.seasons do
		total += season.minutes / 60
	end
	return total
end

-- Where a run was when its hours ran out; nil when it finished.
function Report.stuck(run: Run): string?
	if run.finished then
		return nil
	end
	local last = run.seasons[#run.seasons]
	return string.format(
		"seed %d not finished, stuck in season %d after %.1f h (%.1f h of them in it)",
		run.seed,
		#run.seasons,
		hours(run),
		last.minutes / 60
	)
end

local function allFinished(runs: { Run }): boolean
	for _, run in runs do
		if not run.finished then
			return false
		end
	end
	return true
end

-- Hours in all: median (least-most), and how many runs never finished, whose hours are where they were stopped.
local function total(runs: { Run }): (string, number)
	local all: { number }, stopped = {}, 0
	for i, run in runs do
		all[i] = hours(run)
		stopped += if run.finished then 0 else 1
	end
	local mid, low, high = Report.spread(all)
	local text = string.format("%.1f (%.1f-%.1f) h", mid, low, high)
	return if stopped > 0 then `at least {text}, {stopped} of {#runs} not finished` else text, mid
end

local NONE = "no season finished"
export type Limit = { name: string, met: boolean, found: string }

-- Each of the owner's limits against one player's runs, always on medians, the worst single run shown next to them. With
-- no season finished there is nothing to judge, so none is met.
function Report.limits(runs: { Run }): { Limit }
	local count = finishedSeasons(runs)
	local any = count > 0
	local minutes: { number } = {}
	for season = 1, count do
		minutes[season] = Report.spread(column(runs, season, "minutes"))
	end
	-- The season with the highest median, that median, and the worst of any run.
	local function top(key: string): (number, number, number)
		local most, at, worst = -1, 1, -1
		for season = 1, count do
			local mid, _, high = Report.spread(column(runs, season, key))
			if mid > most then
				most, at = mid, season
			end
			worst = math.max(worst, high)
		end
		return most, at, worst
	end
	local shorter: { string } = {}
	for season = 2, count do
		if minutes[season] <= minutes[season - 1] then
			table.insert(shorter, `season {season} isn't`)
		end
	end
	local finished = allFinished(runs)
	local note = if finished then "" else " (finished seasons only)"
	local text, mid = total(runs)
	local wait, waitSeason, longest = top("moneyWait")
	local rebuy, rebuySeason, mostRebuy = top("rebuyShare")
	local gone, goneSeason, mostGone = top("missingShare")
	local function share(value: number, season: number, worst: number): string
		return if any
			then string.format("%.0f%% in season %d, worst %.0f%%", value * 100, season, worst * 100) .. note
			else NONE
	end
	return {
		{
			name = "season 1 takes 30 to 45 minutes",
			met = any and minutes[1] >= 30 and minutes[1] <= 45,
			found = if any then string.format("%.1f min", minutes[1]) else NONE,
		},
		{
			name = "each later season is longer than the last",
			met = any and #shorter == 0,
			found = if any then (if #shorter == 0 then "all are" else table.concat(shorter, ", ")) .. note else NONE,
		},
		{ name = "10 to 20 hours in all", met = finished and mid >= 10 and mid <= 20, found = text },
		{
			name = "no purchase is more than 15 minutes of income away",
			met = any and wait <= Report.MONEY_LIMIT,
			found = if any
				then string.format("%.1f min in season %d, worst %.1f", wait, waitSeason, longest) .. note
				else NONE,
		},
		{
			name = "rebuilding under 20% of a season, as the wait for sites owned before",
			met = any and rebuy < Report.REBUILD_LIMIT,
			found = share(rebuy, rebuySeason, mostRebuy),
		},
		{
			name = "rebuilding under 20% of a season, as the time until all of them are back",
			met = any and gone < Report.REBUILD_LIMIT,
			found = share(gone, goneSeason, mostGone),
		},
	}
end

local function line(cells: { string }, widths: { number }): string
	local out: { string } = {}
	for i, cell in cells do
		out[i] = cell .. string.rep(" ", math.max(widths[i] - #cell, 0))
	end
	return (string.gsub(table.concat(out, "  "), "%s+$", ""))
end

-- A wait's median, its worst run and what that one was for.
local function wait(runs: { Run }, season: number, key: string): string
	local most, what = -1, ""
	for _, run in runs do
		local s = run.seasons[season]
		if s and s.done and s[key] > most then
			most, what = s[key], s[`{key}For`]
		end
	end
	return string.format("%.1f/%.1f %s", (Report.spread(column(runs, season, key))), most, what)
end

local function padded(rows: { { string } }): string
	local widths: { number } = {}
	for _, row in rows do
		for i, cell in row do
			widths[i] = math.max(widths[i] or 0, #cell)
		end
	end
	local out: { string } = {}
	for i, row in rows do
		out[i] = "  " .. line(row, widths)
	end
	return table.concat(out, "\n")
end

-- How long each season took, the hours in all and the owner's limits, a column for each way of playing.
function Report.sides(name: string, columns: { Column }): string
	local formula = Pacing.simulate(Economy.DEFAULT)
	local rows: { { string } } = { { name } }
	local function add(title: string, cell: (runs: { Run }) -> string, last: string)
		local row = { title }
		for _, column in columns do
			table.insert(row, cell(column.runs))
		end
		table.insert(row, last)
		table.insert(rows, row)
	end
	for _, column in columns do
		table.insert(rows[1], column.name)
	end
	table.insert(rows[1], "formula")
	for season, model in formula.seasons do
		add(`season {season}, minutes`, function(runs)
			local minutes = column(runs, season, "minutes")
			return if #minutes > 0 then string.format("%.0f (%.0f-%.0f)", Report.spread(minutes)) else "never finished"
		end, string.format("%.0f", model.minutes))
	end
	add("all six, hours", function(runs)
		return (total(runs))
	end, string.format("%.1f h", formula.totalHours))
	for i, limit in Report.limits(columns[1].runs) do
		add(limit.name, function(runs)
			local own = Report.limits(runs)[i]
			local good = if allFinished(runs) then "met" else "so far"
			return `{if own.met then good else "BROKEN"}: {own.found}`
		end, "")
	end
	return padded(rows)
end

-- What filled the seasons of one way of playing.
local function detail(runs: { Run }): string
	local rows = {
		{
			"season",
			"money wait/worst",
			"whole wait/worst",
			"stars/lowest",
			"gone at once",
			"beds %",
			"lost/back",
			"fights/ended",
			"rebuy %",
			"unbuilt %",
			"walking %",
			"bought",
			"hired",
		},
	}
	for season = 1, finishedSeasons(runs) do
		local function mid(key: string): number
			return (Report.spread(column(runs, season, key)))
		end
		local _, lowest = Report.spread(column(runs, season, "lowest"))
		table.insert(rows, {
			tostring(season),
			wait(runs, season, "moneyWait"),
			wait(runs, season, "longestWait"),
			string.format("%.1f/%.1f", mid("stars"), lowest),
			string.format("%.1f of %.0f", mid("missing"), mid("bedCount")),
			string.format("%.0f", mid("bedsPaid") * 100),
			string.format("%.0f/%.0f", mid("lost"), mid("broughtBack")),
			string.format("%.0f/%.0f+%.0f", mid("fights"), mid("brokeUp"), mid("counselorBrokeUp")),
			string.format("%.0f", mid("rebuyShare") * 100),
			string.format("%.0f", mid("missingShare") * 100),
			string.format("%.0f", (mid("walkPads") + mid("walkTroubles")) / 60 / mid("minutes") * 100),
			string.format("%.0f", mid("purchases")),
			string.format("%.0f", mid("hired")),
		})
	end
	return padded(rows)
end

-- One player: its ways of playing side by side, then what filled each one's seasons, and what went wrong.
function Report.player(name: string, columns: { Column }): string
	local out = { `{name}, {#columns[1].runs} seeds`, Report.sides("", columns) }
	for _, column in columns do
		table.insert(out, `\n  {name}, {column.name}:`)
		table.insert(out, detail(column.runs))
		local bad = 0
		for _, run in column.runs do
			local stuck = Report.stuck(run)
			if stuck then
				table.insert(out, `  {stuck}`)
			end
			bad += #run.problems + run.refused
			for _, text in run.problems do
				table.insert(out, `  PROBLEM seed {run.seed}, {text}`)
			end
		end
		table.insert(out, `  errors, warnings, refusals, cash the prices don't explain: {bad}`)
	end
	return table.concat(out, "\n")
end

-- A variant's hours against its player's, on the seeds both have. A side that didn't finish only bounds the difference.
function Report.against(name: string, runs: { Run }, base: string, baseRuns: { Run }): string
	local function shared(from: { Run }, with: { Run }): { Run }
		local out: { Run } = {}
		for _, run in from do
			for _, other in with do
				if other.seed == run.seed then
					table.insert(out, run)
					break
				end
			end
		end
		return out
	end
	local ours, theirs = shared(runs, baseRuns), shared(baseRuns, runs)
	if #ours == 0 then
		return string.format("%-26s no seed in common with %s", name, base)
	end
	local text, mid = total(ours)
	local _, was = total(theirs)
	local oursDone, theirsDone = allFinished(ours), allFinished(theirs)
	local difference = if oursDone
		then string.format("so %s%+.1f h", if theirsDone then "" else "at most ", mid - was)
		elseif theirsDone then string.format("so at least %+.1f h", mid - was)
		else "difference unknown, neither finished"
	return string.format(
		"%-26s %s; %s %s%.1f h, %s",
		name,
		text,
		base,
		if theirsDone then "" else "at least ",
		was,
		difference
	)
end

return table.freeze(Report)
