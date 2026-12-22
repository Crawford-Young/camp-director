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

describe("ArrivalQueue.length", function()
	it("is the demand the free beds can't take, up to the cap", function()
		expect(ArrivalQueue.length(0, 0, 5)).toBe(0)
		expect(ArrivalQueue.length(3, 0, 5)).toBe(3)
		expect(ArrivalQueue.length(5, 2, 5)).toBe(3)
		expect(ArrivalQueue.length(2, 4, 5)).toBe(0)
		expect(ArrivalQueue.length(9, 0, 5)).toBe(5)
		expect(ArrivalQueue.length(9, 6, 5)).toBe(3)
	end)
	it("rejects counts that aren't whole", function()
		for _, bad in { -1, 0.5, math.huge, 0 / 0 } do
			expect(function()
				ArrivalQueue.length(bad, 0, 5)
			end).toThrow("demand must be a whole number >= 0")
			expect(function()
				ArrivalQueue.length(0, bad, 5)
			end).toThrow("freeBeds must be a whole number >= 0")
		end
	end)
end)

describe("ArrivalQueue.step", function()
	it("lets a car in as it arrives while there are beds", function()
		local queue, entered = run(ArrivalQueue.new(config), 35, 10, 8)
		expect(entered).toEqual({ 10, 20, 30 })
		expect(queue.demand).toBe(0)
	end)
	it("keeps queueing cars when the camp is full, up to the cap", function()
		local queue, entered = run(ArrivalQueue.new(config), 30, 10, 0)
		expect(#entered).toBe(0)
		expect(ArrivalQueue.length(queue.demand, 0, config.cap)).toBe(3)
		queue = run(queue, 1000, 10, 0)
		expect(queue.demand).toBe(config.cap)
	end)
	it("lets the front car in at once when a bed opens", function()
		local queue = run(ArrivalQueue.new(config), 25, 10, 0)
		local after, enters = ArrivalQueue.step(config, queue, 0, 10, 1)
		expect(enters).toBe(true)
		expect(after.demand).toBe(1)
		expect(ArrivalQueue.length(after.demand, 0, config.cap)).toBe(1)
	end)
	it("lets a long queue in one car every gap, not one an arrival", function()
		local queue = { demand = 5, sinceArrival = 0, sinceEntry = config.gap }
		local _, entered = run(queue, 20, 1000, 4)
		expect(entered).toEqual({ 1, 1 + config.gap, 1 + 2 * config.gap, 1 + 3 * config.gap })
	end)
	it("empties a full queue even at the fastest arrivals", function()
		local queue = run(ArrivalQueue.new(config), 1000, FASTEST, 0)
		expect(queue.demand).toBe(config.cap)
		queue = run(queue, 60, FASTEST, 100)
		expect(queue.demand <= 1).toBe(true)
	end)
	it("drops demand past the cap when beds go away", function()
		local queue = { demand = 9, sinceArrival = 0, sinceEntry = 0 }
		local after = ArrivalQueue.step(config, queue, 1, 10, 0)
		expect(after.demand).toBe(config.cap)
	end)
	it("leaves the queue it was given alone", function()
		local queue = ArrivalQueue.new(config)
		ArrivalQueue.step(config, queue, 10, 10, 1)
		expect(queue).toEqual(ArrivalQueue.new(config))
	end)
	it("rejects a bad step or interval", function()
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
	end)
end)
