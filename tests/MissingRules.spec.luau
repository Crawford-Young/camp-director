--!strict
local Harness = require("./harness")
local Boundary = require("../src/shared/Boundary")
local CampDay = require("../src/shared/CampDay")
local Fights = require("../src/shared/Fights")
local Heightmap = require("../src/shared/Heightmap")
local HidingSpots = require("../src/shared/HidingSpots")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- Distance from (x, z) to the nearest fence edge.
local function fenceDistance(x: number, z: number): number
	local poly = Boundary.POLYGON
	local best = math.huge
	for i, a in poly do
		best = math.min(best, Paths.pointToSegment(x, z, a, poly[i % #poly + 1]))
	end
	return best
end

-- The first water on a straight walk from a to b that no trail or bridge carries it over.
local function wades(a: Sites.Point, b: Sites.Point): Sites.Point?
	local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)))
	for k = 0, n do
		local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
		if Heightmap.water(x, z) ~= nil then
			local onTrail = false
			for _, seg in Paths.BUILT do
				onTrail = onTrail or Paths.pointToSegment(x, z, seg.a, seg.b) <= seg.width / 2 + 1
			end
			if not onTrail then
				return { x = x, z = z }
			end
		end
	end
	return nil
end

describe("MissingRules constants", function()
	it("exposes the tuned values", function()
		expect(MissingRules.RESCUE_RANGE).toBe(12)
		expect(MissingRules.RETURN_FLOOR).toBe(60)
	end)
end)

describe("MissingRules.slots", function()
	it("is counselors times perCounselor", function()
		expect(MissingRules.slots(2, 3)).toBe(6)
		expect(MissingRules.slots(0, 3)).toBe(0)
	end)
	it("rejects negative and fractional counselors", function()
		expect(function()
			MissingRules.slots(-1, 3)
		end).toThrow("counselors must be a whole number")
		expect(function()
			MissingRules.slots(0.5, 3)
		end).toThrow("counselors must be a whole number")
	end)
end)

describe("MissingRules.supervised", function()
	it("supervises the first slots campers in arrival order", function()
		local out = MissingRules.supervised({ "a", "b", "c" }, 2)
		expect(out).toEqual({ a = true, b = true })
		expect(out.c).toBe(nil)
	end)
	it("supervises nobody with 0 slots", function()
		expect(MissingRules.supervised({ "a", "b" }, 0)).toEqual({})
	end)
	it("supervises everyone when slots exceed campers", function()
		expect(MissingRules.supervised({ "a", "b" }, 5)).toEqual({ a = true, b = true })
	end)
end)

describe("MissingRules.isOutside", function()
	it("is true beyond the camp boundary", function()
		expect(MissingRules.isOutside(230, 0)).toBe(true)
		expect(MissingRules.isOutside(-230, 100)).toBe(true)
		expect(MissingRules.isOutside(250, 0)).toBe(true)
		expect(MissingRules.isOutside(0, 300)).toBe(true)
		expect(MissingRules.isOutside(Sites.GATE.x, Sites.GATE.z)).toBe(true)
		for _, slot in Sites.CAR_QUEUE do
			expect(MissingRules.isOutside(slot.x, slot.z)).toBe(true)
		end
	end)
	it("is false inside the camp", function()
		expect(MissingRules.isOutside(0, 0)).toBe(false)
		expect(MissingRules.isOutside(Sites.SPAWN.x, Sites.SPAWN.z)).toBe(false)
		expect(MissingRules.isOutside(Sites.CABINS[12].x, Sites.CABINS[12].z)).toBe(false)
		expect(MissingRules.isOutside(-200, 0)).toBe(false)
	end)
	it("is outside the boundary by more than OUTSIDE_MARGIN", function()
		expect(MissingRules.OUTSIDE_MARGIN > 0 and MissingRules.OUTSIDE_MARGIN <= 6).toBe(true)
		for x = -260, 260, 4 do
			for z = -360, 360, 4 do
				local expected = not Boundary.inside(x, z) and fenceDistance(x, z) > MissingRules.OUTSIDE_MARGIN
				expect(MissingRules.isOutside(x, z)).toBe(expected)
			end
		end
	end)
	it("is false just past the fence, within the margin", function()
		-- The fence's east edge runs x = 202 from z -210 to 145.
		local m = MissingRules.OUTSIDE_MARGIN
		expect(MissingRules.isOutside(202 + m / 2, 0)).toBe(false)
		expect(MissingRules.isOutside(202 + m + 0.5, 0)).toBe(true)
	end)
end)

describe("MissingRules.exitFor", function()
	local starts: { Sites.Point } = { Sites.SPAWN, Paths.DROP_OFF }
	for activity, p in Sites.ACTIVITIES do
		-- A waterfront site's pad is in the lake: a camper leaves it from its stop on the shore trail.
		local id = Sites.activitySite(activity) :: string
		table.insert(starts, if Heightmap.water(p.x, p.z) ~= nil then Routes.stop(id) else p)
	end
	for _, p in Sites.CABINS do
		table.insert(starts, p)
	end
	it("walks from a point in camp to the hideout on dry ground, in legs of at most 60", function()
		for _, h in HidingSpots.spots() do
			for _, s in starts do
				local route = MissingRules.exitFor(s.x, s.z, h)
				expect(#route >= 1).toBe(true)
				local last = route[#route]
				expect(last.x == h.x and last.z == h.z).toBe(true)
				local prev = s
				for _, p in route do
					local d = math.sqrt((p.x - prev.x) ^ 2 + (p.z - prev.z) ^ 2)
					if d > 60 then
						error(`a {d} leg from {s.x}, {s.z}`)
					end
					local n = math.max(1, math.ceil(d))
					for k = 0, n do
						local x, z = prev.x + (p.x - prev.x) * k / n, prev.z + (p.z - prev.z) * k / n
						if Heightmap.water(x, z) ~= nil then
							error(`wet at {x}, {z} from {s.x}, {s.z} to {h.x}, {h.z}`)
						end
					end
					prev = p
				end
			end
		end
	end)
	it("goes straight-ish: at most 7.5 times the straight line", function()
		for _, h in HidingSpots.spots() do
			for _, s in starts do
				local route = MissingRules.exitFor(s.x, s.z, h)
				local walked, prev = 0, s
				for _, p in route do
					walked += math.sqrt((p.x - prev.x) ^ 2 + (p.z - prev.z) ^ 2)
					prev = p
				end
				local straight = math.sqrt((h.x - s.x) ^ 2 + (h.z - s.z) ^ 2)
				-- 7.5, not 1.6: the creek splits the valley south of z -245 with no dry crossing, so a hideout across
				-- it is reached round the creek's north end (worst: -82, 118 -> -18, 246 walks 7.21 times).
				if walked > 7.5 * straight then
					error(`{walked} walked for {straight} from {s.x}, {s.z} to {h.x}, {h.z}`)
				end
			end
		end
	end)
end)

describe("MissingRules.stage", function()
	it("is inside just inside the fence and within the margin past it", function()
		-- The fence's east edge runs x = 202 from z -210 to 145.
		expect(MissingRules.stage(201, 0)).toBe("inside")
		expect(MissingRules.stage(202 + MissingRules.OUTSIDE_MARGIN / 2, 0)).toBe("inside")
		expect(MissingRules.stage(0, 0)).toBe("inside")
	end)
	it("is outside more than OUTSIDE_MARGIN past the fence", function()
		expect(MissingRules.stage(202 + MissingRules.OUTSIDE_MARGIN + 0.5, 0)).toBe("outside")
		expect(MissingRules.stage(250, 0)).toBe("outside")
	end)
	it("is outside at every hideout", function()
		for _, h in HidingSpots.spots() do
			expect(MissingRules.stage(h.x, h.z)).toBe("outside")
		end
	end)
end)

describe("MissingRules.walkOut", function()
	-- Real starts: the mess hall and lodge 1 stops, the campfire ring's middle, the swim dock's network stop on shore.
	local starts: { [string]: Sites.Point } = {
		messHall = Routes.stop("mess_hall"),
		lodge1 = Routes.stop("lodge_1"),
		campfire = Sites.ACTIVITIES.campfire,
		dockShore = Routes.nearest(-75.5, -55),
	}
	-- And every other camper stop: the road out under the arch must not take a walk out and back in.
	for _, id in Routes.STOP_IDS do
		starts[id] = Routes.stop(id)
	end
	it("starts where the camper stands and ends at the hideout", function()
		for name, s in starts do
			expect(Heightmap.water(s.x, s.z)).toBe(nil)
			for _, h in HidingSpots.spots() do
				local route = MissingRules.walkOut(s.x, s.z, h)
				expect(#route >= 2).toBe(true)
				if route[1].x ~= s.x or route[1].z ~= s.z then
					error(`{name}'s walk out starts at {route[1].x}, {route[1].z}`)
				end
				local last = route[#route]
				expect(last.x == h.x and last.z == h.z).toBe(true)
			end
		end
	end)
	it("leaves the trails by the legs exits() lists for the hideout, and by no others", function()
		for _, h in HidingSpots.spots() do
			local listed: { [string]: boolean } = {}
			local left = 0
			for _, leg in MissingRules.exits(h) do
				local key = `{leg.a.x},{leg.a.z},{leg.b.x},{leg.b.z}`
				expect(listed[key]).toBe(nil)
				listed[key] = false
				left += 1
			end
			for _, id in Routes.STOP_IDS do
				local s = Routes.stop(id)
				local route = MissingRules.walkOut(s.x, s.z, h)
				-- The trail part is what Routes.path starts with too.
				local trail, i = Routes.path(s.x, s.z, h.x, h.z), 1
				while
					i < #trail - 1
					and route[i + 1].x == trail[i + 1].x
					and route[i + 1].z == trail[i + 1].z
					and not MissingRules.isOutside(trail[i + 1].x, trail[i + 1].z)
				do
					i += 1
				end
				for k = i + 1, #route do
					local a, b = route[k - 1], route[k]
					local key = `{a.x},{a.z},{b.x},{b.z}`
					if listed[key] == nil then
						error(`{id} -> {h.x}, {h.z} takes an unlisted leg from {a.x}, {a.z}`)
					elseif listed[key] == false then
						listed[key] = true
						left -= 1
					end
				end
			end
			expect(left).toBe(0)
		end
	end)
	it("crosses from inside to outside exactly once", function()
		for name, s in starts do
			for _, h in HidingSpots.spots() do
				local route = MissingRules.walkOut(s.x, s.z, h)
				local stage = MissingRules.stage(s.x, s.z)
				expect(stage).toBe("inside")
				local flips = 0
				for i = 2, #route do
					local a, b = route[i - 1], route[i]
					local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)))
					for k = 1, n do
						local now = MissingRules.stage(a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n)
						if now ~= stage then
							flips += 1
							stage = now
						end
					end
				end
				if flips ~= 1 or stage ~= "outside" then
					error(`{name} -> {h.x}, {h.z}: {flips} flips, ends {stage}`)
				end
			end
		end
	end)
	it("never wades: every step is dry ground or on a trail (bridges cross the creek)", function()
		for name, s in starts do
			for _, h in HidingSpots.spots() do
				local route = MissingRules.walkOut(s.x, s.z, h)
				for i = 2, #route do
					local wet = wades(route[i - 1], route[i])
					if wet then
						error(`{name} -> {h.x}, {h.z} wades at {wet.x}, {wet.z}`)
					end
				end
			end
		end
	end)
	it("goes round the headwall's crag and the river's boulders", function()
		for name, s in starts do
			for _, h in HidingSpots.spots() do
				local route = MissingRules.walkOut(s.x, s.z, h)
				for i = 2, #route do
					local a, b = route[i - 1], route[i]
					for _, r in Scatter.riverBoulders() do
						if Paths.pointToSegment(r.x, r.z, a, b) < r.radius then
							error(`{name} -> {h.x}, {h.z} walks through the boulder at {r.x}, {r.z}`)
						end
					end
					local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)))
					for k = 0, n do
						local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
						if math.abs(x + 10) < 40 and z < -225 then
							error(`{name} -> {h.x}, {h.z} climbs the crag at {x}, {z}`)
						end
					end
				end
			end
		end
	end)
	it("lets a camper found anywhere on it walk the trails back to RESCUE_TO without wading", function()
		local found = 0
		for name, s in starts do
			for _, h in HidingSpots.spots() do
				local route = MissingRules.walkOut(s.x, s.z, h)
				for i = 2, #route do
					local a, b = route[i - 1], route[i]
					local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) / 6))
					for k = 0, n do
						local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
						if MissingRules.stage(x, z) == "outside" then
							found += 1
							local back = Routes.path(x, z, MissingRules.RESCUE_TO.x, MissingRules.RESCUE_TO.z)
							for j = 2, #back do
								local wet = wades(back[j - 1], back[j])
								if wet then
									error(`{name}, found at {x}, {z}, wades at {wet.x}, {wet.z} on the way back`)
								end
							end
						end
					end
				end
			end
		end
		expect(found > 0).toBe(true)
	end)
end)

describe("MissingRules.restless", function()
	-- The seconds an unwatched camper of a steady `mood` takes to leave, from calm, on the server's tick.
	local function leavesAfter(mood: number, asleep: boolean): number
		local restless, seconds = 0, 0
		while not MissingRules.leaves(restless) do
			restless = MissingRules.restless(restless, 0.5, mood, false, asleep)
			seconds += 0.5
			assert(seconds < 1000, "never leaves")
		end
		return seconds
	end

	it("exposes the tuned values", function()
		expect(MissingRules.LEAVES_HAPPY).toBe(240)
		expect(MissingRules.LEAVES_SAD).toBe(45)
		expect(MissingRules.IN_BED).toBe(0.75)
		expect(MissingRules.CALMS).toBe(30)
	end)
	it("fills in 45 s at the lowest mood and 240 s at the highest", function()
		expect(MissingRules.restless(0, 9, 0, false, false)).toBeCloseTo(9 / 45)
		expect(MissingRules.restless(0, 24, 1, false, false)).toBeCloseTo(24 / 240)
		expect(math.abs(leavesAfter(0, false) - 45) <= 0.5).toBe(true)
		expect(math.abs(leavesAfter(1, false) - 240) <= 0.5).toBe(true)
	end)
	it("fills on a straight line between the two rates", function()
		expect(MissingRules.restless(0.1, 10, 0.5, false, false)).toBeCloseTo(0.1 + 10 * (1 / 45 + 1 / 240) / 2)
	end)
	it("sends the unhappier camper off first", function()
		local last = 0
		for step = 0, 10 do
			local seconds = leavesAfter(step / 10, false)
			expect(seconds > last).toBe(true)
			last = seconds
		end
	end)
	it(
		"fills at three quarters of the rate in bed, so a contented camper sleeps the night unless it was restless",
		function()
			local night = CampDay.DEFAULT.night[2].seconds -- lights out
			expect(MissingRules.restless(0, 24, 1, false, true)).toBeCloseTo(0.75 * 24 / 240)
			expect(leavesAfter(1, true) > night).toBe(true)
			expect(leavesAfter(0, true) < night).toBe(true)
			expect(MissingRules.leaves(MissingRules.restless(0.8, 70, 1, false, true))).toBe(true)
		end
	)
	it("empties in 30 s under a counselor's watch, whatever the mood", function()
		for _, mood in { 0, 0.5, 1 } do
			expect(MissingRules.restless(0.8, 15, mood, true, false)).toBeCloseTo(0.3)
			expect(MissingRules.restless(0.8, 30, mood, true, true)).toBe(0)
		end
	end)
	it("never lets a watched camper leave", function()
		expect(MissingRules.leaves(MissingRules.restless(1, 0.5, 0, true, false))).toBe(false)
	end)
	it("keeps a rescued camper, back at 0, in camp for at least 30 s", function()
		expect(MissingRules.leaves(MissingRules.restless(0, 30, 0, false, false))).toBe(false)
	end)
	it("stays within 0..1 and still for no time at all", function()
		expect(MissingRules.restless(0.9, 1000, 0, false, false)).toBe(1)
		expect(MissingRules.restless(0.4, 0, 0, false, false)).toBe(0.4)
	end)
	it("rejects a negative or infinite dt", function()
		for _, dt in { -1, math.huge } do
			expect(function()
				MissingRules.restless(0, dt, 1, false, false)
			end).toThrow("dt must be >= 0 and finite")
		end
	end)
end)

describe("MissingRules.leaves", function()
	it("is once it is full", function()
		expect(MissingRules.leaves(0.999)).toBe(false)
		expect(MissingRules.leaves(1)).toBe(true)
	end)
end)

describe("MissingRules.reason", function()
	it("is unhappy for a camper the list calls grumpy or angry, else wandered", function()
		expect(MissingRules.reason(Fights.GRUMPY_BELOW - 0.01)).toBe("unhappy")
		expect(MissingRules.reason(Fights.GRUMPY_BELOW)).toBe("wandered")
	end)
end)

describe("MissingRules.check", function()
	local function camper(depleted: boolean, x: number, z: number, supervised: boolean)
		return { depleted = depleted, x = x, z = z, supervised = supervised }
	end

	it("reports wandered when outside, supervised or not", function()
		expect(MissingRules.check(camper(false, 230, 0, true))).toBe("wandered")
		expect(MissingRules.check(camper(false, 0, 300, false))).toBe("wandered")
	end)
	it("checks outside before depleted", function()
		expect(MissingRules.check(camper(true, 230, 0, false))).toBe("wandered")
	end)
	it("reports unhappy for an unsupervised depleted camper inside", function()
		expect(MissingRules.check(camper(true, 0, 0, false))).toBe("unhappy")
	end)
	it("reports nothing for a supervised depleted camper inside", function()
		expect(MissingRules.check(camper(true, 0, 0, true))).toBe(nil)
	end)
	it("reports nothing for a healthy camper inside", function()
		expect(MissingRules.check(camper(false, 0, 0, false))).toBe(nil)
	end)
end)

describe("MissingRules.canRescue", function()
	it("uses RESCUE_RANGE by default, inclusive", function()
		expect(MissingRules.canRescue(12)).toBe(true)
		expect(MissingRules.canRescue(5)).toBe(true)
		expect(MissingRules.canRescue(12.1)).toBe(false)
	end)
	it("uses a custom range when given", function()
		expect(MissingRules.canRescue(5, 5)).toBe(true)
		expect(MissingRules.canRescue(6, 5)).toBe(false)
	end)
end)
