--!strict
-- Where a walker stands on the stair flights and the footbridge. The treads and the deck are worked out again here from
-- Greybox, Heightmap and Sites, so the module is held to the world and not to itself.
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Spots = require("../src/shared/Spots")
local Treads = require("../src/shared/Treads")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

type Point = Sites.Point
type Tread = { front: number, back: number, top: number }
type Leg = {
	index: number,
	low: Point,
	high: Point,
	base: number,
	top: number,
	width: number,
	length: number,
	riser: number,
	treads: { Tread },
}

local EPS = 1e-6
local SAMPLE = 0.5
local WALK_STEP = 2 -- CampService samples a walk this often
local DECK_LIFT = 0.3
local SANE_STEP = 1.5 -- the most a walker rises or drops from one sample of a walk to the next

local function dist(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Every stairs leg of the network, its treads in studs along it from its low end.
local legs: { Leg } = {}
for index, s in Paths.BUILT do
	if s.kind == "stairs" then
		local low, high = s.a, s.b
		if Heightmap.height(high.x, high.z) < Heightmap.height(low.x, low.z) then
			low, high = s.b, s.a
		end
		local base, top = Heightmap.height(low.x, low.z), Heightmap.height(high.x, high.z)
		local boxes, run = Greybox.stairs(top - base, s.width)
		local treads: { Tread } = {}
		for _, b in boxes do
			table.insert(treads, { front = b.cz - b.sz / 2, back = b.cz + b.sz / 2, top = base + b.cy + b.sy / 2 })
		end
		if run < dist(low, high) then
			table.insert(treads, { front = run, back = dist(low, high), top = top })
		end
		table.insert(legs, {
			index = index,
			low = low,
			high = high,
			base = base,
			top = top,
			width = s.width,
			length = dist(low, high),
			riser = treads[1].top - base,
			treads = treads,
		})
	end
end

-- The point `along` studs up a leg from its low end and `side` studs off its centreline.
local function on(leg: Leg, along: number, side: number): (number, number)
	local ux, uz = (leg.high.x - leg.low.x) / leg.length, (leg.high.z - leg.low.z) / leg.length
	return leg.low.x + ux * along - uz * side, leg.low.z + uz * along + ux * side
end

local function height(x: number, z: number): number
	return assert(Treads.height(x, z), `nothing to stand on at ({x}, {z})`)
end

local bridge: Sites.Site = nil :: any
for _, site in Sites.all() do
	if site.kind == "bridge" then
		bridge = site
	end
end
local WEST, EAST = bridge.x - bridge.w / 2, bridge.x + bridge.w / 2
-- The trail over the bridge, west end first.
local trail: { Point } = {}
for _, s in Paths.BUILT do
	if Paths.pointToSegment(bridge.x, bridge.z, s.a, s.b) < bridge.d / 2 then
		trail = if s.a.x < s.b.x then { s.a, s.b } else { s.b, s.a }
	end
end

local function trailAt(x: number): Point
	local a, b = trail[1], trail[2]
	return { x = x, z = a.z + (b.z - a.z) * (x - a.x) / (b.x - a.x) }
end

describe("Treads.FLIGHTS", function()
	it("lays every stairs leg of the network as Greybox's steps and a landing on to its high end", function()
		expect(#Treads.FLIGHTS).toBe(#legs)
		for i, leg in legs do
			local f = Treads.FLIGHTS[i]
			expect(f.index).toBe(leg.index)
			expect(f.low).toBe(leg.low)
			expect(f.high).toBe(leg.high)
			expect(f.yLow).toBe(leg.base)
			expect(f.yHigh).toBe(leg.top)
			expect(f.width).toBe(leg.width)
			expect(#f.treads).toBe(#leg.treads)
			for k, t in leg.treads do
				expect(f.treads[k].cz - f.treads[k].sz / 2).toBeCloseTo(t.front, EPS)
				expect(f.treads[k].cz + f.treads[k].sz / 2).toBeCloseTo(t.back, EPS)
				expect(f.treads[k].top).toBeCloseTo(t.top, EPS)
			end
		end
	end)
end)

-- The flights stand on slopes, which fall away under one corner of a step as often as under its middle.
describe("Treads.bottom", function()
	it("is in the ground all round the foot of every step and landing, so none shows a gap under it", function()
		local problems = {}
		for n, leg in legs do
			local f = Treads.FLIGHTS[n]
			for k, t in leg.treads do
				local bottom = Treads.bottom(f, f.treads[k])
				expect(bottom < t.top).toBe(true)
				local gap, where = 0, ""
				for i = 0, 8 do
					local along, side = t.front + (t.back - t.front) * i / 8, leg.width * (i / 8 - 0.5)
					local rim =
						{ { along, -leg.width / 2 }, { along, leg.width / 2 }, { t.front, side }, { t.back, side } }
					for _, p in rim do
						local x, z = on(leg, p[1], p[2])
						local over = bottom - math.min(Heightmap.drawn(x, z), Heightmap.height(x, z))
						if over > gap then
							gap, where = over, `({x}, {z})`
						end
					end
				end
				if gap > 0 then
					table.insert(problems, `step {k} of Stairs{leg.index} is {gap} over the ground at {where}`)
				end
			end
		end
		if #problems > 0 then
			error(table.concat(problems, "\n"))
		end
	end)
end)

describe("Treads.height on the stairs", function()
	it("stays within half a riser of the tread underfoot, and a whole one only on the first", function()
		for _, leg in legs do
			for along = 0, leg.length, SAMPLE do
				local y = height(on(leg, along, 0))
				local near = math.huge
				for k, t in leg.treads do
					if along >= t.front - EPS and along <= t.back + EPS then
						near = math.min(near, math.abs(y - t.top) / (if k == 1 then 2 else 1))
					end
				end
				if near > leg.riser / 2 + EPS then
					error(`flight {leg.index} stands {near} off its tread, {along} along`)
				end
			end
		end
	end)

	it("passes through the middle of every step and lies flat along the middle of every landing", function()
		for _, leg in legs do
			for _, t in leg.treads do
				local inset = math.min(Scale.STEP_TREAD, t.back - t.front) / 2
				for _, along in { t.front + inset, (t.front + t.back) / 2, t.back - inset } do
					expect(height(on(leg, along, 0))).toBeCloseTo(t.top, EPS)
				end
			end
		end
	end)

	-- The ground is cut down to the treads where it stands above them, so what is left of it is the lower of the two; a
	-- walker is up to half a riser into the tread it is stepping on to, never lower.
	it("is never under the ground the flight was cut to", function()
		for _, leg in legs do
			for along = 0, leg.length, SAMPLE do
				local x, z = on(leg, along, 0)
				local top = leg.base
				for _, t in leg.treads do
					if along >= t.front + EPS then
						top = t.top
					end
				end
				local ground = math.min(Heightmap.height(x, z), top - leg.riser / 2)
				if along >= Scale.STEP_TREAD / 2 and height(x, z) < ground - EPS then
					error(`flight {leg.index} puts a walker {ground - height(x, z)} under the ground, {along} along`)
				end
			end
		end
	end)

	-- The middle of the first step is a riser up and only half a tread in, so the way up on to it is twice as steep.
	it("climbs no faster than the stairs, twice that on to the first step, and never goes down", function()
		for _, leg in legs do
			local slope = leg.riser / Scale.STEP_TREAD
			local before = height(leg.low.x, leg.low.z)
			for along = SAMPLE, leg.length, SAMPLE do
				local y = height(on(leg, along, 0))
				local most = slope * SAMPLE * (if along - SAMPLE < Scale.STEP_TREAD / 2 then 2 else 1)
				if y - before > most + EPS or y < before - EPS then
					error(`flight {leg.index} goes from {before} to {y} at {along} along`)
				end
				before = y
			end
		end
	end)

	it("meets the ground at both ends, across the whole width", function()
		for _, leg in legs do
			for _, side in { -leg.width / 2, 0, leg.width / 2 } do
				expect(height(on(leg, 0, side))).toBeCloseTo(Heightmap.height(leg.low.x, leg.low.z), EPS)
				expect(height(on(leg, leg.length, side))).toBeCloseTo(Heightmap.height(leg.high.x, leg.high.z), EPS)
			end
		end
	end)

	it("is nil beside a flight and beyond its ends", function()
		for _, leg in legs do
			local out = leg.width / 2 + 0.01
			for along = 0, leg.length, SAMPLE do
				for _, side in { -out, out } do
					expect(Treads.height(on(leg, along, side))).toBe(nil)
				end
			end
			for _, along in { -0.01, leg.length + 0.01 } do
				expect(Treads.height(on(leg, along, 0))).toBe(nil)
			end
		end
	end)
end)

describe("Treads.height on the footbridge", function()
	it("carries the trail over the creek on the deck, clear of the water", function()
		local wet = 0
		local west, east = Heightmap.height(WEST, bridge.z), Heightmap.height(EAST, bridge.z)
		for x = WEST, EAST, SAMPLE do
			local p = trailAt(x)
			local y = height(p.x, p.z)
			expect(y).toBeCloseTo(west + (east - west) * (x - WEST) / (EAST - WEST) + DECK_LIFT, EPS)
			local water = Heightmap.water(p.x, p.z)
			if water then
				wet += 1
				expect(y > water).toBe(true)
			end
		end
		expect(wet > 0).toBe(true)
	end)

	it("is a deck's step above both banks", function()
		for _, x in { WEST, EAST } do
			local p = trailAt(x)
			expect(height(p.x, p.z) - Heightmap.height(p.x, p.z)).toBeCloseTo(DECK_LIFT, EPS)
		end
	end)

	it("is nil beside the deck and past the banks", function()
		for _, side in { -1, 1 } do
			expect(Treads.height(bridge.x, bridge.z + side * (bridge.d / 2 - 0.01)) ~= nil).toBe(true)
			expect(Treads.height(bridge.x, bridge.z + side * (bridge.d / 2 + 0.01))).toBe(nil)
			expect(Treads.height(bridge.x + side * (bridge.w / 2 + 0.6), bridge.z)).toBe(nil)
		end
	end)
end)

describe("Treads.height elsewhere", function()
	it("is nil on open ground, in the lake and off the map", function()
		for _, p in { Sites.SPAWN, Sites.GATE, Paths.DROP_OFF, { x = -120, z = -60 }, { x = 5000, z = 5000 } } do
			expect(Treads.height(p.x, p.z)).toBe(nil)
		end
	end)
end)

describe("Treads.overSide", function()
	it("is true through the bridge's rails, false along it and off its ends", function()
		local z = bridge.z
		for x = WEST + 0.5, EAST - 0.5, SAMPLE do
			for _, side in { -1, 1 } do
				expect(Treads.overSide(x, z, x, z + side * (bridge.d / 2 + 1))).toBe(true)
				expect(Treads.overSide(x, z + side * (bridge.d / 2 + 1), x, z)).toBe(true)
			end
		end
		expect(Treads.overSide(bridge.x, z - bridge.d, bridge.x, z + bridge.d)).toBe(true)
		expect(Treads.overSide(WEST - 5, z, EAST + 5, z)).toBe(false)
		expect(Treads.overSide(WEST + 1, z, WEST + 4, z + 2)).toBe(false)
		expect(Treads.overSide(WEST - 5, z - 20, WEST - 5, z + 20)).toBe(false)
	end)
	it("is true off the side of a flight where the ground is more than a step away, false where it is level", function()
		local over, level = 0, 0
		for _, leg in legs do
			for along = SAMPLE, leg.length - SAMPLE, SAMPLE do
				for _, side in { -1, 1 } do
					local x, z = on(leg, along, 0)
					local ox, oz = on(leg, along, side * (leg.width / 2 + 1))
					local ex, ez = on(leg, along, side * (leg.width / 2 + 0.01))
					local y = height(x, z)
					local drop =
						math.max(math.abs(y - Heightmap.height(ox, oz)), math.abs(y - Heightmap.height(ex, ez)))
					if drop > 1.01 then
						over += 1
						expect(Treads.overSide(x, z, ox, oz)).toBe(true)
					elseif drop < 0.99 then
						level += 1
						expect(Treads.overSide(x, z, ox, oz)).toBe(false)
					end
				end
			end
			expect(Treads.overSide(leg.low.x, leg.low.z, leg.high.x, leg.high.z)).toBe(false)
		end
		expect(over > 0 and level > 0).toBe(true)
	end)
end)

describe("Treads.height on real walks", function()
	-- Walks `route` the way CampService does, calling `visit` with each sample's height and whether it is on a tread or a
	-- deck.
	local function walk(route: { Point }, visit: (x: number, z: number, y: number, on: boolean) -> ())
		for i = 2, #route do
			local a, b = route[i - 1], route[i]
			local n = math.max(1, math.ceil(dist(a, b) / WALK_STEP))
			for k = 1, n do
				local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
				local y = Treads.height(x, z)
				visit(x, z, y or Heightmap.height(x, z), y ~= nil)
			end
		end
	end

	-- Every route from the drop-off, plus the ones between neighbours over the flights it never needs.
	local routes: { { Point } } = {}
	for _, id in Routes.STOP_IDS do
		local from, to = Routes.stop(Routes.DROP_OFF), Routes.stop(id)
		table.insert(routes, Routes.path(from.x, from.z, to.x, to.z, id))
	end
	for _, leg in legs do
		table.insert(routes, Routes.path(leg.low.x, leg.low.z, leg.high.x, leg.high.z))
	end

	it("never jumps between one sample and the next, over every flight and the bridge", function()
		local climbed: { [number]: boolean } = {}
		local crossed = false
		for _, route in routes do
			local before = Heightmap.height(route[1].x, route[1].z)
			walk(route, function(x, z, y, stands)
				if math.abs(y - before) > SANE_STEP then
					error(`steps from {before} to {y} at ({x}, {z})`)
				end
				before = y
				if stands then
					crossed = crossed or math.abs(x - bridge.x) < bridge.w / 2 and math.abs(z - bridge.z) < bridge.d / 2
					for _, leg in legs do
						if Paths.pointToSegment(x, z, leg.low, leg.high) < 1 then
							climbed[leg.index] = true
						end
					end
				end
			end)
		end
		expect(crossed).toBe(true)
		for _, leg in legs do
			expect(climbed[leg.index]).toBe(true)
		end
	end)

	-- Walks to and from open ground beside each flight and the bridge, where a camper idles or a fight is. Not the bare
	-- cliffs: the one between the summit stairs and cabin 8 has no clear way off, and nobody is ever sent there.
	it("gets on and off a flight and the bridge at the ends, not over the side", function()
		local beside: { Point } = {}
		local function steep(x: number, z: number): boolean
			local dx = (Heightmap.height(x + 1, z) - Heightmap.height(x - 1, z)) / 2
			local dz = (Heightmap.height(x, z + 1) - Heightmap.height(x, z - 1)) / 2
			return math.sqrt(dx * dx + dz * dz) > 0.7
		end
		local function around(cx: number, cz: number, reach: number)
			for dx = -reach, reach, 6 do
				for dz = -reach, reach, 6 do
					local x, z = cx + dx, cz + dz
					if
						not Heightmap.water(x, z)
						and not Treads.height(x, z)
						and not Spots.siteAt(x, z)
						and not steep(x, z)
					then
						table.insert(beside, { x = x, z = z })
					end
				end
			end
		end
		around(bridge.x, bridge.z, 24)
		for _, leg in legs do
			around(leg.low.x, leg.low.z, 12)
			around(leg.high.x, leg.high.z, 12)
		end
		local met = 0
		local function check(route: { Point })
			for i = 2, #route do
				local a, b = route[i - 1], route[i]
				local n = math.max(1, math.ceil(dist(a, b) / 0.25))
				local before = Treads.height(a.x, a.z)
				local beforeY = before or Heightmap.height(a.x, a.z)
				for k = 1, n do
					local x, z = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
					local now = Treads.height(x, z)
					local y = now or Heightmap.height(x, z)
					if (now == nil) ~= (before == nil) then
						met += 1
						if math.abs(y - beforeY) > SANE_STEP then
							error(`jumps from {beforeY} to {y} at ({x}, {z})`)
						end
					end
					before, beforeY = now, y
				end
			end
		end
		for _, p in beside do
			for _, id in { "flagpole_green", "soccer_pitch", "stargazing", "waterfront_dock" } do
				local stop = Routes.stop(id)
				check(Routes.path(p.x, p.z, stop.x, stop.z, id))
				check(Routes.path(stop.x, stop.z, p.x, p.z))
			end
		end
		expect(#beside > 100).toBe(true)
		expect(met > 100).toBe(true)
	end)
end)
