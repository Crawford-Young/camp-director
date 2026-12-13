--!strict
local Harness = require("./harness")
local Patrol = require("../src/shared/Patrol")
local Routes = require("../src/shared/Routes")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local isStop: { [string]: boolean } = {}
for _, id in Routes.STOP_IDS do
	isStop[id] = true
end

-- The fixed camp's always-open sites plus a few more stops, in a scrambled order.
local OPEN: { string } = {}
for i = #Routes.STOP_IDS, 1, -1 do
	local id = Routes.STOP_IDS[i]
	if id ~= Routes.DROP_OFF and #OPEN < 6 then
		table.insert(OPEN, id)
	end
end
if not table.find(OPEN, "flagpole_green") then
	OPEN[1] = "flagpole_green"
end

local function sameSet(beat: { string }, open: { string }): boolean
	local want: { [string]: boolean } = {}
	for _, id in open do
		want[id] = true
	end
	local seen: { [string]: boolean } = {}
	for _, id in beat do
		if not want[id] or seen[id] then
			return false
		end
		seen[id] = true
	end
	for id in want do
		if not seen[id] then
			return false
		end
	end
	return true
end

describe("Patrol.beat", function()
	it("is a cycle over every open site, each once, every one a Routes stop", function()
		for total = 1, 9 do
			for index = 1, total do
				local beat = Patrol.beat(index, total, OPEN)
				expect(sameSet(beat, OPEN)).toBe(true)
				for _, id in beat do
					expect(isStop[id]).toBe(true)
				end
			end
		end
	end)

	it("never repeats a stop back to back, the wrap from last to first included, with 2+ sites open", function()
		for n = 2, #OPEN do
			local open = table.move(OPEN, 1, n, 1, {})
			for total = 1, 8 do
				for index = 1, total do
					local beat = Patrol.beat(index, total, open)
					for k = 1, #beat do
						local nextId = beat[k % #beat + 1]
						expect(beat[k] ~= nextId).toBe(true)
					end
				end
			end
		end
	end)

	it("starts every counselor at a different site while there are enough sites", function()
		for total = 1, #OPEN do
			local starts: { [string]: boolean } = {}
			for index = 1, total do
				local first = Patrol.beat(index, total, OPEN)[1]
				expect(starts[first]).toBe(nil)
				starts[first] = true
			end
		end
	end)

	it("spreads the starts over the whole beat, not bunched at its front", function()
		-- 2 counselors over 6 sites start half the cycle apart.
		local first = Patrol.beat(1, 2, OPEN)
		local second = Patrol.beat(2, 2, OPEN)
		expect(first[4]).toBe(second[1])
	end)

	it("shares the sites evenly when counselors outnumber them", function()
		local open = { "flagpole_green", "camp_office", "washhouse" }
		for _, total in { 4, 5, 6, 7, 9 } do
			local counts: { [string]: number } = {}
			for index = 1, total do
				local first = Patrol.beat(index, total, open)[1]
				counts[first] = (counts[first] or 0) + 1
			end
			local low, high = math.huge, 0
			for _, id in open do
				local c = counts[id] or 0
				low, high = math.min(low, c), math.max(high, c)
			end
			expect(high - low <= 1).toBe(true)
		end
	end)

	it("sends counselors who share a start opposite ways round", function()
		local open = { "flagpole_green", "camp_office", "washhouse" }
		local byStart: { [string]: { { string } } } = {}
		for index = 1, 6 do
			local beat = Patrol.beat(index, 6, open)
			byStart[beat[1]] = byStart[beat[1]] or {}
			table.insert(byStart[beat[1]], beat)
		end
		for _, beats in byStart do
			expect(#beats).toBe(2)
			expect(beats[1][2] ~= beats[2][2]).toBe(true)
		end
	end)

	it("is deterministic and ignores the order and duplicates of the open list", function()
		local shuffled = table.clone(OPEN)
		table.sort(shuffled, function(a, b)
			return a > b
		end)
		table.insert(shuffled, shuffled[1])
		for index = 1, 4 do
			expect(Patrol.beat(index, 4, shuffled)).toEqual(Patrol.beat(index, 4, OPEN))
			expect(Patrol.beat(index, 4, OPEN)).toEqual(Patrol.beat(index, 4, OPEN))
		end
	end)

	it("stands a lone site's counselor at that site", function()
		expect(Patrol.beat(1, 1, { "flagpole_green" })).toEqual({ "flagpole_green" })
		expect(Patrol.beat(3, 4, { "flagpole_green" })).toEqual({ "flagpole_green" })
	end)

	it("rejects a bad index, an empty list and a site that is not a stop", function()
		expect(function()
			Patrol.beat(0, 2, OPEN)
		end).toThrow("index must be a whole number in [1, total]")
		expect(function()
			Patrol.beat(3, 2, OPEN)
		end).toThrow("index must be a whole number in [1, total]")
		expect(function()
			Patrol.beat(1.5, 2, OPEN)
		end).toThrow("index must be a whole number in [1, total]")
		expect(function()
			Patrol.beat(1, 1, {})
		end).toThrow("open must not be empty")
		expect(function()
			Patrol.beat(1, 1, { "flagpole_green", "no_such_site" })
		end).toThrow("not a Routes stop: no_such_site")
	end)
end)
