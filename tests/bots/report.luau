--!strict
-- What the runs add up to: medians and ranges, the owner's limits, the tables. Pure.

local Economy = require("../../src/shared/Economy")
local Pacing = require("../../src/shared/Pacing")

type Run = { [string]: any }

local Report = {}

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

-- Seconds from `since` until `cash`, the camp's at each tick after it, first covered `price`: the part of a wait that
-- was for money. The rest is the player's.
function Report.moneyWait(cash: { { at: number, cash: number } }, since: number, price: number): number
	for _, tick in cash do
		if tick.cash >= price then
			return tick.at - since
		end
	end
	return 0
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

export type Limit = { name: string, met: boolean, found: string }

-- Each of the owner's limits against one player's runs, always on medians, the worst single run shown next to them.
function Report.limits(runs: { Run }): { Limit }
	local count = finishedSeasons(runs)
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
		return string.format("%.0f%% in season %d, worst %.0f%%", value * 100, season, worst * 100) .. note
	end
	return {
		{
			name = "season 1 takes 30 to 45 minutes",
			met = count > 0 and minutes[1] >= 30 and minutes[1] <= 45,
			found = if count > 0 then string.format("%.1f min", minutes[1]) else "never finished",
		},
		{
			name = "each later season is longer than the last",
			met = #shorter == 0,
			found = (if #shorter == 0 then "all are" else table.concat(shorter, ", ")) .. note,
		},
		{ name = "10 to 20 hours in all", met = finished and mid >= 10 and mid <= 20, found = text },
		{
			name = "no purchase is more than 15 minutes of income away",
			met = wait <= Report.MONEY_LIMIT,
			found = string.format("%.1f min in season %d, worst %.1f", wait, waitSeason, longest) .. note,
		},
		{
			name = "rebuilding under 20% of a season, as the wait for sites owned before",
			met = rebuy < Report.REBUILD_LIMIT,
			found = share(rebuy, rebuySeason, mostRebuy),
		},
		{
			name = "rebuilding under 20% of a season, as the time until all of them are back",
			met = gone < Report.REBUILD_LIMIT,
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

-- One player's table, its total and its limits.
function Report.player(name: string, runs: { Run }): string
	local formula = Pacing.simulate(Economy.DEFAULT)
	local widths = { 6, 15, 7, 5, 21, 21, 8, 12, 6, 11, 13, 13, 7, 7, 5 }
	local out = {
		`{name}, {#runs} seeds: medians (least-most, or /worst)`,
		line({
			"season",
			"minutes",
			"formula",
			"gap",
			"money wait/worst",
			"whole wait/worst",
			"stars",
			"gone at once",
			"beds %",
			"lost/back",
			"fights/ended*",
			"rebuy/unbuilt%",
			"walk %",
			"buys",
			"hired",
		}, widths),
	}
	for season = 1, finishedSeasons(runs) do
		local function mid(key: string): number
			return (Report.spread(column(runs, season, key)))
		end
		local minutes, low, high = Report.spread(column(runs, season, "minutes"))
		local model = formula.seasons[season].minutes
		local _, lowest = Report.spread(column(runs, season, "lowest"))
		table.insert(
			out,
			line({
				tostring(season),
				string.format("%.0f (%.0f-%.0f)", minutes, low, high),
				string.format("%.0f", model),
				string.format("%+.0f%%", (minutes / model - 1) * 100),
				wait(runs, season, "moneyWait"),
				wait(runs, season, "longestWait"),
				string.format("%.1f/%.1f", mid("stars"), lowest),
				string.format("%.1f of %.0f", mid("missing"), mid("bedCount")),
				string.format("%.0f", mid("bedsPaid") * 100),
				string.format("%.0f/%.0f", mid("lost"), mid("broughtBack")),
				string.format("%.0f/%.0f+%.0f", mid("fights"), mid("brokeUp"), mid("counselorBrokeUp")),
				string.format("%.0f/%.0f", mid("rebuyShare") * 100, mid("missingShare") * 100),
				string.format("%.0f", (mid("walkPads") + mid("walkTroubles")) / 60 / minutes * 100),
				string.format("%.0f", mid("purchases")),
				string.format("%.0f", mid("hired")),
			}, widths)
		)
	end
	table.insert(out, `total {(total(runs))}, formula {string.format("%.1f", formula.totalHours)} h`)
	for _, run in runs do
		local stuck = Report.stuck(run)
		if stuck then
			table.insert(out, `  {stuck}`)
		end
	end
	local good = if allFinished(runs) then "met   " else "so far"
	for _, limit in Report.limits(runs) do
		table.insert(out, `  {if limit.met then good else "BROKEN"} {limit.name}: {limit.found}`)
	end
	local bad = 0
	for _, run in runs do
		bad += #run.problems + run.refused
		for _, text in run.problems do
			table.insert(out, `  PROBLEM seed {run.seed}, {text}`)
		end
	end
	table.insert(out, `  errors, warnings, refusals, cash the prices don't explain: {bad}`)
	return table.concat(out, "\n")
end

-- A variant's hours against its player's on the same seeds.
function Report.against(name: string, runs: { Run }, base: string, baseRuns: { Run }): string
	local same: { Run } = {}
	for _, run in runs do
		for _, other in baseRuns do
			if other.seed == run.seed then
				table.insert(same, other)
			end
		end
	end
	local text, mid = total(runs)
	local _, was = total(same)
	return string.format("%-26s %s; %s %.1f h, so %+.1f h", name, text, base, was, mid - was)
end

return table.freeze(Report)
