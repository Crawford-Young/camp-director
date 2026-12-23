--!strict
local Harness = require("./harness")
local ArrivalQueue = require("../src/shared/ArrivalQueue")
local CampDay = require("../src/shared/CampDay")
local Cars = require("../src/shared/Cars")
local Decor = require("../src/shared/Decor")
local Economy = require("../src/shared/Economy")
local Paths = require("../src/shared/Paths")
local Rating = require("../src/shared/Rating")
local Sites = require("../src/shared/Sites")
local Timetable = require("../src/shared/Timetable")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FRAME = 1 / 30
local LANES: { Cars.Lane } = { "arrivals", "rides" }

type Box = { x: number, z: number, dx: number, dz: number }

-- A car's middle and the way it faces.
local function box(which: Cars.Lane, at: number): Box
	local front, back = Cars.axles(which, at)
	local d = math.sqrt((front.x - back.x) ^ 2 + (front.z - back.z) ^ 2)
	return {
		x = (front.x + back.x) / 2,
		z = (front.z + back.z) / 2,
		dx = (front.x - back.x) / d,
		dz = (front.z - back.z) / d,
	}
end

-- The gap between two cars' outlines: negative when they overlap.
local function gap(a: Box, b: Box): number
	local best = -math.huge
	for _, axis in { { a.dx, a.dz }, { -a.dz, a.dx }, { b.dx, b.dz }, { -b.dz, b.dx } } do
		local d = math.abs((a.x - b.x) * axis[1] + (a.z - b.z) * axis[2])
		for _, o in { a, b } do
			d -= Cars.LENGTH / 2 * math.abs(o.dx * axis[1] + o.dz * axis[2])
			d -= Cars.WIDTH / 2 * math.abs(-o.dz * axis[1] + o.dx * axis[2])
		end
		best = math.max(best, d)
	end
	return best
end

-- The point (u, v) of a car: u forward of its middle, v to its right.
local function corner(b: Box, u: number, v: number): Sites.Point
	return { x = b.x + b.dx * u - b.dz * v, z = b.z + b.dz * u + b.dx * v }
end

local function waiting(n: number): ArrivalQueue.Queue
	return { waiting = n, sinceArrival = 0, sinceEntry = 0 }
end

-- Steps the traffic for `seconds`, with `riders` at the kerb; returns the cars that stopped and when.
local function run(traffic: Cars.Traffic, seconds: number, riders: number): { { car: Cars.Car, after: number } }
	local stops = {}
	for i = 1, math.ceil(seconds / FRAME) do
		for _, car in Cars.step(traffic, FRAME, riders) do
			table.insert(stops, { car = car, after = i * FRAME })
		end
	end
	return stops
end

-- Fills the queue with `n` waiting cars, each in its slot.
local function queued(n: number): Cars.Traffic
	local traffic = Cars.new()
	for _ = 1, 40 do
		Cars.follow(traffic, waiting(n), false)
		run(traffic, 1, 0)
	end
	return traffic
end

describe("the lanes", function()
	it("run from the far end of the road round to the drop-off and back out", function()
		for _, which in LANES do
			local first, last = Cars.span(which)
			expect(first < -Cars.GAP and last > Cars.GAP).toBe(true)
			local start, stop, out = box(which, first), box(which, 0), box(which, last)
			expect(start.z > 350 and out.z > 350).toBe(true)
			expect(math.abs(stop.x - Paths.DROP_OFF.x) < 0.5 and math.abs(stop.z - Paths.DROP_OFF.z) < 1).toBe(true)
			-- In on the right-hand side, driving towards the camp; out on the other, driving away.
			expect(start.dz).toBeCloseTo(-1)
			expect(out.dz).toBeCloseTo(1)
			expect(out.x < start.x).toBe(true)
			-- Past the stop from east to west.
			expect(stop.dx < -0.9).toBe(true)
		end
	end)

	it("keep every car on the road and the drive", function()
		for _, which in LANES do
			local first, last = Cars.span(which)
			local worst = -math.huge
			for at = first, last, 0.5 do
				local b = box(which, at)
				for _, u in { -Cars.LENGTH / 2, 0, Cars.LENGTH / 2 } do
					for _, v in { -Cars.WIDTH / 2, Cars.WIDTH / 2 } do
						local p = corner(b, u, v)
						local off = math.huge
						for _, s in Paths.SEGMENTS do
							if s.kind == "road" or s.kind == "drive" then
								off = math.min(off, Paths.pointToSegment(p.x, p.z, s.a, s.b) - s.width / 2)
							end
						end
						-- The road's own far end is not an edge a car can leave it by.
						if p.z < 355 then
							worst = math.max(worst, off)
						end
					end
				end
			end
			expect(worst < 0.3).toBe(true)
		end
	end)

	it("pass clear of every prop, the waiting campers and the ones getting out", function()
		local spots: { Sites.Point } = { Cars.GET_OUT }
		for _, spot in Cars.KERB do
			table.insert(spots, spot)
		end
		local props = 0
		for _, entry in Decor.world() do
			table.insert(spots, { x = entry.x, z = entry.z })
			props += 1
		end
		expect(props > 0).toBe(true)
		local nearest = math.huge
		for _, which in LANES do
			local first, last = Cars.span(which)
			for at = first, last, 0.5 do
				local b = box(which, at)
				for _, p in spots do
					local x, z = p.x - b.x, p.z - b.z
					local along = math.abs(x * b.dx + z * b.dz) - Cars.LENGTH / 2
					local side = math.abs(-x * b.dz + z * b.dx) - Cars.WIDTH / 2
					nearest = math.min(nearest, math.max(along, side))
				end
			end
		end
		expect(nearest >= 1).toBe(true)
	end)

	it("keep a car driving out clear of every car driving in or waiting", function()
		local worst = math.huge
		for _, inbound in LANES do
			local first = Cars.span(inbound)
			for at = first, -Cars.GAP, 2 do
				for _, outbound in LANES do
					local _, last = Cars.span(outbound)
					for out = Cars.GAP, last, 2 do
						worst = math.min(worst, gap(box(inbound, at), box(outbound, out)))
					end
				end
			end
		end
		expect(worst > 0).toBe(true)
	end)
end)

describe("Cars.KERB", function()
	it("holds 48 campers going home at once", function()
		expect(#Cars.KERB).toBe(48)
	end)
	it("stands the campers apart, clear of the props, on the camp's side of the stop", function()
		for i, spot in Cars.KERB do
			for j = 1, i - 1 do
				local other = Cars.KERB[j]
				expect(math.sqrt((other.x - spot.x) ^ 2 + (other.z - spot.z) ^ 2) >= 2).toBe(true)
			end
			for _, entry in Decor.world() do
				expect(math.sqrt((entry.x - spot.x) ^ 2 + (entry.z - spot.z) ^ 2) > 4).toBe(true)
			end
			expect(spot.z < Cars.GET_OUT.z).toBe(true)
			-- The front rows fill first.
			expect(i == 1 or spot.z <= Cars.KERB[i - 1].z).toBe(true)
		end
	end)
end)

describe("Cars.follow", function()
	it("lines the waiting cars up in the queue's slots, front first", function()
		local traffic = queued(#Sites.CAR_QUEUE)
		expect(#traffic.cars).toBe(#Sites.CAR_QUEUE)
		for i, slot in Sites.CAR_QUEUE do
			local b = box("arrivals", traffic.cars[i].at)
			expect(b.x).toBeCloseTo(slot.x)
			expect(b.z).toBeCloseTo(slot.z)
			expect(traffic.cars[i].phase).toBe("waiting")
		end
	end)

	it("sends the front car in at once and moves the rest up a slot", function()
		local traffic = queued(3)
		local front = traffic.cars[1]
		Cars.follow(traffic, waiting(2), true)
		expect(front.phase).toBe("in")
		expect(Cars.arriving(traffic)).toBe(1)
		local stops = run(traffic, 8, 0)
		expect(#stops).toBe(1)
		expect(stops[1].car).toBe(front)
		expect(stops[1].after < 6).toBe(true)
		for i = 1, 2 do
			local b = box("arrivals", traffic.cars[i + 1].at)
			expect(b.z).toBeCloseTo(Sites.CAR_QUEUE[i].z)
		end
	end)

	it("sends a car straight in from the far end when none waits", function()
		local traffic = Cars.new()
		Cars.follow(traffic, waiting(0), true)
		expect(#traffic.cars).toBe(1)
		expect(traffic.cars[1].phase).toBe("in")
		expect(traffic.cars[1].at).toBe((Cars.span("arrivals")))
	end)

	it("brings waiting cars on one at a time, as the road is clear", function()
		local traffic = Cars.new()
		Cars.follow(traffic, waiting(3), false)
		Cars.follow(traffic, waiting(3), false)
		expect(#traffic.cars).toBe(1)
		run(traffic, 1, 0)
		Cars.follow(traffic, waiting(3), false)
		expect(#traffic.cars).toBe(2)
		expect(traffic.cars[1].id ~= traffic.cars[2].id).toBe(true)
	end)

	it("adds none past the queue", function()
		local traffic = queued(2)
		Cars.follow(traffic, waiting(2), false)
		Cars.follow(traffic, waiting(1), false)
		expect(#traffic.cars).toBe(2)
	end)
end)

describe("Cars.canEnter", function()
	it("needs a waiting car or a clear road", function()
		local traffic = Cars.new()
		expect(Cars.canEnter(traffic)).toBe(true)
		Cars.follow(traffic, waiting(0), true)
		expect(Cars.canEnter(traffic)).toBe(false)
		run(traffic, 1, 0)
		expect(Cars.canEnter(traffic)).toBe(true)
		-- One that waits can go, however close behind it the next one is.
		Cars.follow(traffic, waiting(1), false)
		expect(Cars.canEnter(traffic)).toBe(true)
	end)

	it("doesn't mind a ride at the far end", function()
		local traffic = Cars.new()
		Cars.step(traffic, FRAME, 1)
		expect(#traffic.cars).toBe(1)
		expect(Cars.canEnter(traffic)).toBe(true)
	end)
end)

describe("Cars.step", function()
	it("stops a car at the drop-off, tells once, then drives it away and drops it", function()
		local traffic = Cars.new()
		Cars.follow(traffic, waiting(0), true)
		local car = traffic.cars[1]
		local stops = run(traffic, 9.5, 0)
		expect(#stops).toBe(1)
		expect(stops[1].after > 8).toBe(true)
		expect(car.phase).toBe("stopped")
		expect(car.at).toBe(0)
		expect(Cars.arriving(traffic)).toBe(0)
		expect(#run(traffic, Cars.STOP_SECONDS, 0)).toBe(0)
		expect(car.phase).toBe("out")
		expect(#traffic.cars).toBe(1)
		run(traffic, 10, 0)
		expect(#traffic.cars).toBe(0)
	end)

	it("calls one ride for every SEATS campers at the kerb", function()
		for _, case in { { 1, 1 }, { Cars.SEATS, 1 }, { Cars.SEATS + 1, 2 }, { 2 * Cars.SEATS, 2 } } do
			local traffic = Cars.new()
			run(traffic, 5, case[1])
			expect(#traffic.cars).toBe(case[2])
			for _, car in traffic.cars do
				expect(car.lane).toBe("rides")
				expect(car.phase).toBe("in")
			end
			expect(Cars.arriving(traffic)).toBe(0)
		end
	end)

	it("drives a ride past a full queue", function()
		local traffic = queued(#Sites.CAR_QUEUE)
		local stops = run(traffic, 12, 1)
		expect(stops[1].car.lane).toBe("rides")
		expect(traffic.cars[1].phase).toBe("waiting")
	end)

	it("calls the next ride once the last is clear of the road's end", function()
		local traffic = Cars.new()
		while #traffic.cars < 2 do
			Cars.step(traffic, FRAME, Cars.SEATS + 1)
		end
		expect(traffic.cars[1].at - traffic.cars[2].at >= Cars.GAP - Cars.SPEED * FRAME).toBe(true)
	end)

	it("lets a waiting car drive up beside a ride", function()
		local traffic = Cars.new()
		Cars.step(traffic, FRAME, 1)
		Cars.follow(traffic, waiting(1), false)
		local car = traffic.cars[2]
		local at = car.at
		Cars.step(traffic, FRAME, 1)
		expect(car.phase).toBe("waiting")
		expect(car.at > at).toBe(true)
	end)

	it("lets the car that came first go ahead when two are level", function()
		local traffic = Cars.new()
		traffic.cars = {
			{ id = 1, lane = "arrivals", phase = "in", at = -100, hold = 0 },
			{ id = 2, lane = "rides", phase = "in", at = -100, hold = 0 },
		}
		run(traffic, 2, 0)
		expect(traffic.cars[1].at - traffic.cars[2].at >= Cars.GAP - 1e-6).toBe(true)
	end)

	it("holds a car behind the one at the stop", function()
		local traffic = Cars.new()
		Cars.follow(traffic, waiting(0), true)
		run(traffic, 1, 0)
		Cars.follow(traffic, waiting(0), true)
		local stops = run(traffic, 30, 0)
		expect(#stops).toBe(2)
		expect(stops[2].after - stops[1].after > Cars.STOP_SECONDS).toBe(true)
	end)

	it("never moves a car in a step of no time", function()
		local traffic = queued(2)
		Cars.follow(traffic, waiting(1), true)
		local at = traffic.cars[1].at
		Cars.step(traffic, 0, 0)
		expect(traffic.cars[1].at).toBe(at)
	end)

	it("never drives one car into another or backwards, in a busy camp", function()
		-- The biggest camp at 5 stars, for six camp days. Campers whose stay runs out during lights
		-- out all go home at wake-up.
		local traffic = Cars.new()
		local queue = ArrivalQueue.new(ArrivalQueue.DEFAULT)
		local seed = 7
		local function rand(): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return seed / 2147483648
		end
		local interval = Rating.arrivalInterval(Rating.MAX)
		local beds = Economy.capacity(Economy.DEFAULT, Economy.fullLevels(Economy.DEFAULT))
		-- Seconds of each camper's stay left, then of its walk to the kerb.
		local staying: { number }, walking: { number } = {}, {}
		local riders, arrived, left = 0, 0, 0
		local closest, back, full, goingHome = math.huge, 0, 0, 0
		local day = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
		for i = 1, 6 * day / FRAME do
			if i % 15 == 0 then
				local campers = #staying + #walking + riders
				assert(campers + Cars.arriving(traffic) <= beds, "more campers than beds")
				local free = beds - campers - Cars.arriving(traffic)
				local enters
				queue, enters = ArrivalQueue.step(
					ArrivalQueue.DEFAULT,
					queue,
					0.5,
					interval,
					if Cars.canEnter(traffic) then free else 0
				)
				Cars.follow(traffic, queue, enters)
				if queue.waiting == ArrivalQueue.DEFAULT.cap then
					full += 1
				end
				local block = CampDay.at(CampDay.DEFAULT, i * FRAME).block.id
				for c = #staying, 1, -1 do
					staying[c] -= 0.5
					if Timetable.goesHome(staying[c], block) then
						table.remove(staying, c)
						table.insert(walking, 20 + 60 * rand())
					end
				end
				for c = #walking, 1, -1 do
					walking[c] -= 0.5
					if walking[c] <= 0 then
						table.remove(walking, c)
						riders += 1
					end
				end
				goingHome = math.max(goingHome, #walking + riders)
			end
			local before: { [Cars.Car]: number } = {}
			for _, car in traffic.cars do
				before[car] = car.at
			end
			for _, car in Cars.step(traffic, FRAME, riders) do
				if car.lane == "arrivals" then
					-- CampService's STAY_SECONDS.
					table.insert(staying, 540 + 360 * rand())
					arrived += 1
				else
					local aboard = math.min(Cars.SEATS, riders)
					riders -= aboard
					left += aboard
				end
			end
			for a, car in traffic.cars do
				if before[car] and car.at < before[car] then
					back += 1
				end
				for b = a + 1, #traffic.cars do
					local other = traffic.cars[b]
					closest = math.min(closest, gap(box(car.lane, car.at), box(other.lane, other.at)))
				end
			end
		end
		expect(back).toBe(0)
		expect(closest > 0).toBe(true)
		-- The camp filled and the queue did too.
		expect(full > 0 and left > 100 and arrived > left).toBe(true)
		-- A wave went home at once, and there was a spot at the kerb for each of them.
		expect(goingHome > 6 and goingHome <= #Cars.KERB).toBe(true)
	end)

	it("rejects a bad step", function()
		for _, bad in { -1, math.huge, 0 / 0 } do
			expect(function()
				Cars.step(Cars.new(), bad, 0)
			end).toThrow("dt must be >= 0 and finite")
		end
	end)
end)
