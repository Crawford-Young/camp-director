--!strict
local CampDay = require("../src/shared/CampDay")
local Harness = require("./harness")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = CampDay.DEFAULT

local function at(seconds: number): CampDay.Now
	return CampDay.at(config, seconds)
end

describe("CampDay.DEFAULT", function()
	it("is a 12-minute day: 9 of daylight, 3 of night", function()
		expect(CampDay.seconds(config.day)).toBe(540)
		expect(CampDay.seconds(config.night)).toBe(180)
	end)
	it("runs from wake-up to lights out", function()
		local ids = {}
		for _, blocks in { config.day, config.night } do
			for _, block in blocks do
				table.insert(ids, block.id)
			end
		end
		expect(table.concat(ids, " ")).toBe("wakeUp breakfast morning lunch afternoon dinner campfire lightsOut")
	end)
end)

describe("CampDay.at", function()
	it("gives each block from its bell to the next", function()
		-- Starts: the running sum of the lengths 30, 60, 165, 60, 165, 60, 60, 120.
		local bells = {
			{ id = "wakeUp", from = 0, to = 30 },
			{ id = "breakfast", from = 30, to = 90 },
			{ id = "morning", from = 90, to = 255 },
			{ id = "lunch", from = 255, to = 315 },
			{ id = "afternoon", from = 315, to = 480 },
			{ id = "dinner", from = 480, to = 540 },
			{ id = "campfire", from = 540, to = 600 },
			{ id = "lightsOut", from = 600, to = 720 },
		}
		for _, bell in bells do
			local first, last = at(bell.from), at(bell.to - 0.5)
			expect(first.block.id).toBe(bell.id)
			expect(first.left).toBe(bell.to - bell.from)
			expect(last.block.id).toBe(bell.id)
			expect(last.left).toBe(0.5)
		end
	end)
	it("is night from the campfire until wake-up", function()
		expect(at(0).night).toBe(false)
		expect(at(539).night).toBe(false)
		expect(at(540).night).toBe(true)
		expect(at(719).night).toBe(true)
	end)
	it("starts the next day after 12 minutes", function()
		local again = at(720 * 3 + 100)
		expect(again.block.id).toBe("morning")
		expect(again.left).toBe(155)
		expect(again.clock).toBe(at(100).clock)
	end)
	it("moves the sky from sunrise to sunset by day and round to sunrise by night", function()
		expect(at(0).clock).toBeCloseTo(6)
		expect(at(270).clock).toBeCloseTo(12) -- half of the daylight
		expect(at(540).clock).toBeCloseTo(18)
		expect(at(600).clock).toBeCloseTo(22) -- a third of the night: 18 + 12 / 3
		expect(at(630).clock).toBeCloseTo(0) -- half of the night
		expect(at(719.99).clock).toBeCloseTo(6, 0.001)
	end)
	it("keeps the clock in 0..24 and moving without a jump", function()
		local before = at(0).clock
		for tick = 1, 720 * 2 do
			local clock = at(tick).clock
			assert(clock >= 0 and clock < 24, `clock {clock} at {tick}`)
			-- The night runs fastest: 12 hours in 180 seconds.
			local moved = (clock - before) % 24
			assert(moved > 0 and moved < 12 / 180 + 1e-6, `clock moved {moved} at {tick}`)
			before = clock
		end
	end)
	it("follows another config", function()
		local short = {
			sunrise = 5,
			sunset = 21,
			day = { { id = "play", name = "Play", seconds = 4 } },
			night = { { id = "sleep", name = "Sleep", seconds = 2 } },
		}
		local day, night = CampDay.at(short, 2), CampDay.at(short, 5)
		expect(day.block.id).toBe("play")
		expect(day.clock).toBeCloseTo(13) -- half of 5 to 21
		expect(night.block.id).toBe("sleep")
		expect(night.left).toBe(1)
		expect(night.clock).toBeCloseTo(1) -- half of 21 to 5
	end)
	it("rejects a time that isn't one", function()
		for _, bad in { -1, math.huge, 0 / 0 } do
			expect(function()
				at(bad)
			end).toThrow("seconds must be >= 0 and finite")
		end
	end)
end)
