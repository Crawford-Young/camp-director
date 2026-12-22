--!strict
-- The cars waiting at the gate: campers keep turning up while the camp is full, and drive in as beds open. Pure;
-- callers pass values in.

local Sites = require("./Sites")

export type Config = {
	cap: number, -- cars that wait on the road; past it, new ones don't stop
	gap: number, -- seconds between two cars driving in, shorter than any Rating.arrivalInterval so a queue drains
}

export type Queue = {
	waiting: number, -- cars on the road, 0 to the cap: the queue's length
	sinceArrival: number, -- seconds since the last one turned up
	sinceEntry: number, -- seconds since the last one drove in
}

local ArrivalQueue = {}

ArrivalQueue.DEFAULT = table.freeze({ cap = #Sites.CAR_QUEUE, gap = 3 }) :: Config

-- An empty road; the first car can drive in at once.
function ArrivalQueue.new(config: Config): Queue
	return { waiting = 0, sinceArrival = 0, sinceEntry = config.gap }
end

-- `dt` seconds later, with a camper turning up every `interval` seconds (Rating.arrivalInterval): the new queue, and
-- whether the front car drives in now and takes a bed. At most one turns up and one drives in per step.
function ArrivalQueue.step(
	config: Config,
	queue: Queue,
	dt: number,
	interval: number,
	freeBeds: number
): (Queue, boolean)
	assert(dt >= 0 and dt < math.huge, `dt must be >= 0 and finite, got {dt}`)
	assert(interval > 0, `interval must be > 0, got {interval}`)
	assert(
		freeBeds >= 0 and freeBeds < math.huge and freeBeds == math.floor(freeBeds),
		`freeBeds must be a whole number >= 0, got {freeBeds}`
	)
	local waiting, sinceArrival, sinceEntry = queue.waiting, queue.sinceArrival + dt, queue.sinceEntry + dt
	if sinceArrival >= interval then
		waiting += 1
		sinceArrival = 0
	end
	local enters = waiting > 0 and freeBeds > 0 and sinceEntry >= config.gap
	if enters then
		waiting -= 1
		sinceEntry = 0
	end
	-- Clamped last, so a car driving in frees its place for one that just turned up.
	return { waiting = math.min(waiting, config.cap), sinceArrival = sinceArrival, sinceEntry = sinceEntry }, enters
end

return table.freeze(ArrivalQueue)
