--!strict
-- The cars that bring and fetch campers (camp-director#12): each drives in along the county road, round the drop-off
-- loop to its stop and out again, one way round. ArrivalQueue says when the front car drives in; this module moves
-- them. Pure (the traffic is stepped in place); server CarModels draws each car between its `axles`.

local ArrivalQueue = require("./ArrivalQueue")
local Paths = require("./Paths")
local Sites = require("./Sites")

type Point = Sites.Point

-- "arrivals" carry a camper in and wait in Sites.CAR_QUEUE's slots; "rides" come empty for a camper going home and
-- drive in past the waiting cars.
export type Lane = "arrivals" | "rides"
export type Car = {
	id: number,
	lane: Lane,
	-- "waiting": in the queue on the road. "in": driving to the stop. "stopped": at it. "out": driving away.
	phase: "waiting" | "in" | "stopped" | "out",
	at: number, -- studs along its lane past the stop: negative on the way in, 0 at it
	hold: number, -- seconds left at the stop
}
-- The cars on the road, in the order they came.
export type Traffic = { cars: { Car }, nextId: number }

local Cars = {}

Cars.LENGTH = 11
Cars.WIDTH = 6
Cars.WHEELBASE = 7
Cars.SPEED = 24 -- studs a second
Cars.GAP = 16 -- studs between one car's middle and the next one's
Cars.STOP_SECONDS = 2
Cars.SEATS = 4 -- campers one ride takes home
-- A car slows over its last SPEED / BRAKE studs before a stop, never below CRAWL.
local BRAKE = 1.5
local CRAWL = 3

-- The road's three lanes, a car wide each: waiting cars, rides passing them, and cars driving out.
local FAR_Z = 356 -- where cars come and go, just short of the world's edge
local RIDES_X = -1.8
local OUT_X = -8.6
local MERGE_Z = 242 -- where a lane leaves the road for the drive, ahead of the first waiting car
local DRIVE_X = 4 -- either way on the drive between the road and the loop
local OUT_Z = 238 -- where the way out is back on the road
local DRIVE_Z = 230
local LOOP_Z = 227

-- Where campers wait for their ride: eight rows of six across the path beside the stop, off the drive, front row first.
-- Enough for everyone who goes home at wake-up from the biggest camp.
local kerb: { Point } = {}
for row = 0, 7 do
	for x = -5, 5, 2 do
		table.insert(kerb, table.freeze({ x = x, z = Paths.DROP_OFF.z - 10 - 2 * row }))
	end
end
Cars.KERB = table.freeze(kerb) :: { Point }
-- Where a camper gets out: right beside the stopped car.
Cars.GET_OUT = table.freeze({ x = Paths.DROP_OFF.x, z = Paths.DROP_OFF.z - 5 }) :: Point

type Line = { points: { Point }, along: { number } }

-- A lane's line from the far end of the road, round the loop and back, measured from the stop.
local function lane(x: number, last: number): Line
	local points: { Point } = {
		{ x = x, z = FAR_Z },
		{ x = x, z = last },
		{ x = DRIVE_X, z = DRIVE_Z },
		{ x = DRIVE_X, z = LOOP_Z },
	}
	-- Round by the east side to the stop and on by the west side; the corner at the drive is cut.
	local n = #Paths.LOOP
	local top = 1
	for i, p in Paths.LOOP do
		if p.z > Paths.LOOP[top].z then
			top = i
		end
	end
	local stop = 0
	for k = 1, n - 1 do
		local p = Paths.LOOP[(top - 1 - k) % n + 1]
		table.insert(points, p)
		if math.abs(p.x - Paths.DROP_OFF.x) < 1e-6 and math.abs(p.z - Paths.DROP_OFF.z) < 1e-6 then
			stop = #points
		end
	end
	for _, p in
		{
			{ x = -DRIVE_X, z = LOOP_Z },
			{ x = -DRIVE_X, z = DRIVE_Z },
			{ x = OUT_X, z = OUT_Z },
			{ x = OUT_X, z = FAR_Z },
		}
	do
		table.insert(points, p)
	end
	local along = { 0 }
	for i = 2, #points do
		along[i] = along[i - 1] + math.sqrt((points[i].x - points[i - 1].x) ^ 2 + (points[i].z - points[i - 1].z) ^ 2)
	end
	local zero = along[stop]
	for i, d in along do
		along[i] = d - zero
	end
	return { points = points, along = along }
end

local LINES: { [string]: Line } = {
	arrivals = lane(Sites.CAR_QUEUE[1].x, MERGE_Z),
	rides = lane(RIDES_X, MERGE_Z),
}

-- Studs along the arrivals lane to each queue slot, front first.
local SLOTS: { number } = {}
for i, slot in Sites.CAR_QUEUE do
	SLOTS[i] = LINES.arrivals.along[1] + (FAR_Z - slot.z)
end

-- Where a lane starts and ends, in studs past the stop.
function Cars.span(which: Lane): (number, number)
	local along = LINES[which].along
	return along[1], along[#along]
end

-- The point `at` studs past the stop on a lane; past either end, straight on.
local function pointAt(line: Line, at: number): Point
	local i = 1
	while i < #line.along - 1 and at > line.along[i + 1] do
		i += 1
	end
	local a, b = line.points[i], line.points[i + 1]
	local t = (at - line.along[i]) / (line.along[i + 1] - line.along[i])
	return { x = a.x + (b.x - a.x) * t, z = a.z + (b.z - a.z) * t }
end

-- The car's front and back axles when it is `at` studs past the stop: its middle is halfway, and it faces the front.
function Cars.axles(which: Lane, at: number): (Point, Point)
	local line = LINES[which]
	return pointAt(line, at + Cars.WHEELBASE / 2), pointAt(line, at - Cars.WHEELBASE / 2)
end

function Cars.new(): Traffic
	return { cars = {}, nextId = 1 }
end

local function add(traffic: Traffic, which: Lane, phase: "waiting" | "in")
	table.insert(
		traffic.cars,
		{
			id = traffic.nextId,
			lane = which,
			phase = phase,
			at = LINES[which].along[1],
			hold = 0,
		} :: Car
	)
	traffic.nextId += 1
end

local function count(traffic: Traffic, which: Lane, phase: string): number
	local n = 0
	for _, car in traffic.cars do
		if car.lane == which and car.phase == phase then
			n += 1
		end
	end
	return n
end

-- True when a car can come onto the lane: the last one there is clear of its far end.
local function clear(traffic: Traffic, which: Lane): boolean
	for _, car in traffic.cars do
		if car.lane == which and car.at < LINES[which].along[1] + Cars.GAP then
			return false
		end
	end
	return true
end

-- Arriving cars on their way in: each holds a bed for the camper it brings.
function Cars.arriving(traffic: Traffic): number
	return count(traffic, "arrivals", "in")
end

-- True when a camper's car can drive in: one waits, or the road is clear for one to come straight in.
function Cars.canEnter(traffic: Traffic): boolean
	return count(traffic, "arrivals", "waiting") > 0 or clear(traffic, "arrivals")
end

-- After an ArrivalQueue step: the front waiting car (one straight off the road if none waits) drives in when `enters`,
-- and another turns up while fewer than `queue.waiting` wait, one at a time as the road is clear.
function Cars.follow(traffic: Traffic, queue: ArrivalQueue.Queue, enters: boolean)
	if enters then
		local front: Car? = nil
		for _, car in traffic.cars do
			if car.phase == "waiting" then
				front = car
				break
			end
		end
		if front then
			front.phase = "in"
		else
			add(traffic, "arrivals", "in")
		end
	end
	if count(traffic, "arrivals", "waiting") < queue.waiting and clear(traffic, "arrivals") then
		add(traffic, "arrivals", "waiting")
	end
end

-- How far a car may drive now: to its slot or the stop, and GAP behind the nearest car ahead on its way. Rides and
-- waiting cars pass each other.
local function limit(traffic: Traffic, car: Car, place: number): number
	local far = if car.phase == "waiting" then SLOTS[place] else 0
	for _, other in traffic.cars do
		local passes = other.lane ~= car.lane and (other.phase == "waiting" or car.phase == "waiting")
		if other.at > car.at and not passes then
			far = math.min(far, other.at - Cars.GAP)
		end
	end
	return far
end

-- `dt` seconds later, with `riders` campers waiting at the kerb for a ride: calls a car for every SEATS of them,
-- moves every car and drops those that have left. Returns the cars that reached the stop.
function Cars.step(traffic: Traffic, dt: number, riders: number): { Car }
	assert(dt >= 0 and dt < math.huge, `dt must be >= 0 and finite, got {dt}`)
	if count(traffic, "rides", "in") * Cars.SEATS < riders and clear(traffic, "rides") then
		add(traffic, "rides", "in")
	end

	local stopped: { Car } = {}
	local place = 0
	for _, car in traffic.cars do
		if car.phase == "waiting" then
			place += 1
		end
		if car.phase == "waiting" or car.phase == "in" then
			local far = limit(traffic, car, place)
			local speed = math.clamp((far - car.at) * BRAKE, CRAWL, Cars.SPEED)
			car.at = math.max(car.at, math.min(car.at + speed * dt, far))
			if car.phase == "in" and car.at >= 0 then
				car.phase, car.hold = "stopped", Cars.STOP_SECONDS
				table.insert(stopped, car)
			end
		elseif car.phase == "stopped" then
			car.hold -= dt
			if car.hold <= 0 then
				car.phase = "out"
			end
		else
			car.at += Cars.SPEED * dt
		end
	end
	for i = #traffic.cars, 1, -1 do
		local car = traffic.cars[i]
		if car.at >= LINES[car.lane].along[#LINES[car.lane].along] then
			table.remove(traffic.cars, i)
		end
	end
	return stopped
end

return table.freeze(Cars)
