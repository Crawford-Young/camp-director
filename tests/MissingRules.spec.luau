--!strict
local Harness = require("./harness")
local Boundary = require("../src/shared/Boundary")
local Heightmap = require("../src/shared/Heightmap")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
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

describe("MissingRules constants", function()
	it("exposes the tuned values", function()
		expect(MissingRules.WANDER_CHANCE_PER_SECOND).toBeCloseTo(1 / 120)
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

describe("MissingRules.hideouts", function()
	local function hideouts(): { Sites.Point }
		return MissingRules.hideouts()
	end
	it("is 8 to 12 spots, the same each call", function()
		local spots = hideouts()
		expect(#spots >= 8 and #spots <= 12).toBe(true)
		expect(MissingRules.hideouts()).toBe(spots)
		expect(table.isfrozen(spots)).toBe(true)
	end)
	it("stands each 25 to 90 studs outside the fence, inside the terrain's edges less 40", function()
		for _, h in hideouts() do
			expect(Boundary.inside(h.x, h.z)).toBe(false)
			local d = fenceDistance(h.x, h.z)
			if d < 25 or d > 90 then
				error(`hideout {h.x}, {h.z} is {d} from the fence`)
			end
			expect(math.abs(h.x) <= Heightmap.X_HALF - 40).toBe(true)
			expect(h.z >= Heightmap.Z_MIN + 40 and h.z <= Heightmap.Z_MAX - 40).toBe(true)
		end
	end)
	it("stands each on dry ground a player can walk", function()
		for _, h in hideouts() do
			expect(Heightmap.water(h.x, h.z)).toBe(nil)
			local y = Heightmap.height(h.x, h.z)
			for k = 0, 7 do
				local a = k * math.pi / 4
				local x, z = h.x + math.cos(a) * 4, h.z + math.sin(a) * 4
				expect(Heightmap.water(x, z)).toBe(nil)
				local grade = math.abs(Heightmap.height(x, z) - y) / 4
				if grade >= Scale.WALK_GRADE_MAX then
					error(`hideout {h.x}, {h.z} has a {grade} grade`)
				end
			end
		end
	end)
	it("keeps each at least 60 from every other", function()
		for i, a in hideouts() do
			for j, b in hideouts() do
				if i < j and math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) < 60 then
					error(`hideouts {i} and {j} are within 60`)
				end
			end
		end
	end)
	it("spreads them round the camp: no gap of more than 120 degrees between neighbours", function()
		local cx, cz = 0, 0
		for _, p in Boundary.POLYGON do
			cx += p.x / #Boundary.POLYGON
			cz += p.z / #Boundary.POLYGON
		end
		local angles = {}
		for _, h in hideouts() do
			table.insert(angles, math.atan2(h.z - cz, h.x - cx))
		end
		table.sort(angles)
		local widest = angles[1] + 2 * math.pi - angles[#angles]
		for i = 2, #angles do
			widest = math.max(widest, angles[i] - angles[i - 1])
		end
		expect(widest <= math.rad(120)).toBe(true)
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
		for _, h in MissingRules.hideouts() do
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
	it("goes straight-ish: at most 9 times the straight line", function()
		for _, h in MissingRules.hideouts() do
			for _, s in starts do
				local route = MissingRules.exitFor(s.x, s.z, h)
				local walked, prev = 0, s
				for _, p in route do
					walked += math.sqrt((p.x - prev.x) ^ 2 + (p.z - prev.z) ^ 2)
					prev = p
				end
				local straight = math.sqrt((h.x - s.x) ^ 2 + (h.z - s.z) ^ 2)
				-- 9, not 1.6: the creek splits the valley south of z -245 with no dry crossing, so a hideout across
				-- it is reached round the creek's north end (worst: snack shack -> -112, 232 walks 8.59 times).
				if walked > 9 * straight then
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
		for _, h in MissingRules.hideouts() do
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
			for _, h in MissingRules.hideouts() do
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
	it("crosses from inside to outside exactly once", function()
		for name, s in starts do
			for _, h in MissingRules.hideouts() do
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
		local function onTrail(x: number, z: number): boolean
			for _, seg in Paths.BUILT do
				if Paths.pointToSegment(x, z, seg.a, seg.b) <= seg.width / 2 + 1 then
					return true
				end
			end
			return false
		end
		for name, s in starts do
			for _, h in MissingRules.hideouts() do
				local route = MissingRules.walkOut(s.x, s.z, h)
				for i = 2, #route do
					local a, b = route[i - 1], route[i]
					local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)))
					for k = 0, n do
						local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
						if Heightmap.water(x, z) ~= nil and not onTrail(x, z) then
							error(`{name} -> {h.x}, {h.z} wades at {x}, {z}`)
						end
					end
				end
			end
		end
	end)
end)

describe("MissingRules.wanders", function()
	it("never happens to a supervised camper", function()
		expect(MissingRules.wanders(true, 1000, 0)).toBe(false)
	end)
	it("compares the roll to 1 - (1 - p)^dt with the default chance", function()
		-- dt 1: 1 - 119/120 = 0.008333
		expect(MissingRules.wanders(false, 1, 0.005)).toBe(true)
		expect(MissingRules.wanders(false, 1, 0.01)).toBe(false)
		-- dt 10: 1 - (119/120)^10 = 0.0803
		expect(MissingRules.wanders(false, 10, 0.07)).toBe(true)
		expect(MissingRules.wanders(false, 10, 0.09)).toBe(false)
	end)
	it("uses a custom chance when given", function()
		-- p 0.5, dt 1: threshold 0.5
		expect(MissingRules.wanders(false, 1, 0.4, 0.5)).toBe(true)
		expect(MissingRules.wanders(false, 1, 0.6, 0.5)).toBe(false)
	end)
	it("needs the roll strictly below the threshold", function()
		expect(MissingRules.wanders(false, 1, 0.5, 0.5)).toBe(false)
		-- dt 0: threshold 0, so even roll 0 does not wander
		expect(MissingRules.wanders(false, 0, 0)).toBe(false)
	end)
end)

describe("MissingRules grace period", function()
	it("is 30 seconds", function()
		expect(MissingRules.RESCUE_GRACE).toBe(30)
	end)
	it("blocks the random wander while grace remains", function()
		expect(MissingRules.wanders(false, 1, 0, nil, 10)).toBe(false)
		expect(MissingRules.wanders(false, 1, 0, nil, 0.1)).toBe(false)
	end)
	it("allows the random wander once grace is spent", function()
		expect(MissingRules.wanders(false, 1, 0, nil, 0)).toBe(true)
		expect(MissingRules.wanders(false, 1, 0, nil, nil)).toBe(true)
	end)
	it("does not affect the outside or depleted checks", function()
		local outside = { depleted = false, x = 230, z = 0, supervised = false }
		local depleted = { depleted = true, x = 0, z = 0, supervised = false }
		-- check takes no grace input, so a rescued camper still goes missing for these
		expect(MissingRules.check(outside)).toBe("wandered")
		expect(MissingRules.check(depleted)).toBe("unhappy")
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
