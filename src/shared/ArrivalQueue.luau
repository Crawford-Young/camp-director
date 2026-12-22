--!strict
-- The cars waiting at the gate: campers keep turning up while the camp is full, and drive in as beds open. Pure;
-- callers pass values in.

local Sites = require("./Sites")

export type Config = {
	cap: number, -- cars that wait on the road; past it, new ones don't stop
	gap: number, -- seconds between two cars driving in, shorter than any Rating.arrivalInterval so a queue drains
}

export type Queue = {
	demand: number, -- campers who have turned up and not driven in yet
	sinceArrival: number, -- seconds since the last one turned up
	sinceEntry: number, -- seconds since the last one drove in
}

local ArrivalQueue = {}

ArrivalQueue.DEFAULT = table.freeze({ cap = #Sites.CAR_QUEUE, gap = 3 }) :: Config

local function assertWhole(name: string, value: number)
	assert(
		value >= 0 and value < math.huge and value == math.floor(value),
		`{name} must be a whole number >= 0, got {value}`
	)
end

-- An empty road; the first car can drive in at once.
function ArrivalQueue.new(config: Config): Queue
	return { demand = 0, sinceArrival = 0, sinceEntry = config.gap }
end

-- Cars held at the gate: the demand the free beds can't take, at most `cap`.
function ArrivalQueue.length(demand: number, freeBeds: number, cap: number): number
	assertWhole("demand", demand)
	assertWhole("freeBeds", freeBeds)
	return math.clamp(demand - freeBeds, 0, cap)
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
	assertWhole("freeBeds", freeBeds)
	local demand, sinceArrival, sinceEntry = queue.demand, queue.sinceArrival + dt, queue.sinceEntry + dt
	if sinceArrival >= interval then
		demand += 1
		sinceArrival = 0
	end
	demand = math.min(demand, freeBeds + config.cap)
	local enters = demand > 0 and freeBeds > 0 and sinceEntry >= config.gap
	if enters then
		demand -= 1
		sinceEntry = 0
	end
	return { demand = demand, sinceArrival = sinceArrival, sinceEntry = sinceEntry }, enters
end

return table.freeze(ArrivalQueue)
