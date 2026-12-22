--!strict
local ArrivalQueue = require("../src/shared/ArrivalQueue")
local Harness = require("./harness")
local Rating = require("../src/shared/Rating")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = ArrivalQueue.DEFAULT
local FASTEST = Rating.arrivalInterval(Rating.MAX)

-- Steps one second at a time for `seconds`, taking a bed for every car that enters; returns when each one entered.
local function run(
	queue: ArrivalQueue.Queue,
	seconds: number,
	interval: number,
	freeBeds: number
): (ArrivalQueue.Queue, { number })
	local entered = {}
	for second = 1, seconds do
		local enters
		queue, enters = ArrivalQueue.step(config, queue, 1, interval, freeBeds)
		if enters then
			freeBeds -= 1
			table.insert(entered, second)
		end
	end
	return queue, entered
end

describe("ArrivalQueue.DEFAULT", function()
	it("has a waiting place on the road for every queued car", function()
		expect(config.cap).toBe(#Sites.CAR_QUEUE)
	end)
	it("lets queued cars in faster than new ones ever arrive", function()
		assert(config.gap < FASTEST, `gap {config.gap}, fastest arrival {FASTEST}`)
	end)
end)

describe("ArrivalQueue.step", function()
	it("lets a car in as it arrives while there are beds", function()
		local queue, entered = run(ArrivalQueue.new(config), 35, 10, 8)
		expect(entered).toEqual({ 10, 20, 30 })
		expect(queue.waiting).toBe(0)
	end)
	it("lets the first car in without waiting out a gap", function()
		local _, enters = ArrivalQueue.step(config, ArrivalQueue.new(config), 1, 1, 1)
		expect(enters).toBe(true)
	end)
	it("keeps queueing cars when the camp is full, up to the cap", function()
		local queue, entered = run(ArrivalQueue.new(config), 30, 10, 0)
		expect(#entered).toBe(0)
		expect(queue.waiting).toBe(3)
		queue = run(queue, 1000, 10, 0)
		expect(queue.waiting).toBe(config.cap)
	end)
	it("lets the front car in at once when a bed opens", function()
		local queue = run(ArrivalQueue.new(config), 25, 10, 0)
		local after, enters = ArrivalQueue.step(config, queue, 0, 10, 1)
		expect(enters).toBe(true)
		expect(after.waiting).toBe(1)
	end)
	it("drains a long queue one car every gap, however many beds open", function()
		local queue = { waiting = 5, sinceArrival = 0, sinceEntry = config.gap }
		local lengths, enters = {}, false
		for _ = 1, 4 do
			queue, enters = ArrivalQueue.step(config, queue, config.gap, 1000, 100)
			expect(enters).toBe(true)
			table.insert(lengths, queue.waiting)
		end
		expect(lengths).toEqual({ 4, 3, 2, 1 })
	end)
	it("restarts the gap at every car, even after a long wait", function()
		local _, entered = run({ waiting = 5, sinceArrival = 0, sinceEntry = 60 }, 10, 1000, 100)
		expect(entered).toEqual({ 1, 4, 7, 10 })
	end)
	it("restarts the arrival interval at each new car, like today's timer", function()
		-- 4-second steps against 10 seconds: cars turn up at 12 and 24, not at 12 and 20.
		local queue, lengths = ArrivalQueue.new(config), {}
		for _ = 1, 6 do
			queue = ArrivalQueue.step(config, queue, 4, 10, 0)
			table.insert(lengths, queue.waiting)
		end
		expect(lengths).toEqual({ 0, 0, 1, 1, 1, 2 })
	end)
	it("holds the next car until the gap is over", function()
		local queue = { waiting = 2, sinceArrival = 0, sinceEntry = 0 }
		local _, entered = run(queue, config.gap, 1000, 2)
		expect(entered).toEqual({ config.gap })
	end)
	it("stops letting cars in when the beds are full", function()
		local queue, entered = run({ waiting = 5, sinceArrival = 0, sinceEntry = config.gap }, 60, 1000, 2)
		expect(#entered).toBe(2)
		expect(queue.waiting).toBe(3)
	end)
	it("empties a full queue even at the fastest arrivals", function()
		local queue = run(ArrivalQueue.new(config), 1000, FASTEST, 0)
		expect(queue.waiting).toBe(config.cap)
		queue = run(queue, 60, FASTEST, 100)
		expect(queue.waiting <= 1).toBe(true)
	end)
	it("gives the place of a car driving in to one that turns up in the same step", function()
		local queue = { waiting = config.cap, sinceArrival = 9, sinceEntry = config.gap }
		local after, enters = ArrivalQueue.step(config, queue, 1, 10, 1)
		expect(enters).toBe(true)
		expect(after.waiting).toBe(config.cap)
	end)
	it("starts the gap again when a car drives in, and leaves the arrivals' clock alone", function()
		local after, enters = ArrivalQueue.step(config, { waiting = 1, sinceArrival = 8, sinceEntry = 3 }, 1, 10, 5)
		expect(enters).toBe(true)
		expect(after).toEqual({ waiting = 0, sinceArrival = 9, sinceEntry = 0 })
		local _, again = ArrivalQueue.step(config, after, 1, 10, 5)
		expect(again).toBe(false)
	end)
	it("leaves the queue it was given alone", function()
		local queue = ArrivalQueue.new(config)
		ArrivalQueue.step(config, queue, 10, 10, 1)
		expect(queue).toEqual(ArrivalQueue.new(config))
	end)
	it("rejects a bad step, interval or bed count", function()
		local queue = ArrivalQueue.new(config)
		for _, bad in { -1, math.huge, 0 / 0 } do
			expect(function()
				ArrivalQueue.step(config, queue, bad, 10, 1)
			end).toThrow("dt must be >= 0 and finite")
		end
		for _, bad in { 0, -1, 0 / 0 } do
			expect(function()
				ArrivalQueue.step(config, queue, 1, bad, 1)
			end).toThrow("interval must be > 0")
		end
		for _, bad in { -1, 0.5, math.huge, 0 / 0 } do
			expect(function()
				ArrivalQueue.step(config, queue, 1, 10, bad)
			end).toThrow("freeBeds must be a whole number >= 0")
		end
	end)
end)
