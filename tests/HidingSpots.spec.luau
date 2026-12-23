--!strict
-- Nothing here names a terrain coordinate, so the spec holds when the hills change. The walk and the sight lines are
-- measured again from Heightmap alone, with none of the module's helpers.
local Harness = require("./harness")
local Boundary = require("../src/shared/Boundary")
local Heightmap = require("../src/shared/Heightmap")
local HidingSpots = require("../src/shared/HidingSpots")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")
local fingerprint = require("./fingerprint")
local plain = require("./plain")

type Point = Sites.Point

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = HidingSpots.DEFAULT
local centre = HidingSpots.CENTRE
local scatter = Scatter.placed()

local function with(changes: { [string]: number }): HidingSpots.Config
	local copy: any = table.clone(config)
	for key, value in changes do
		copy[key] = value
	end
	return copy
end

local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- The ground a player really stands on: TerrainBuilder fills one column per GRID studs to Heightmap.height at the
-- column's middle, and the terrain runs straight between columns.
local columns: { [string]: number } = {}
local function column(x: number, z: number): number
	local key = `{x},{z}`
	local y = columns[key] or Heightmap.height(x, z)
	columns[key] = y
	return y
end

local function builtGround(x: number, z: number): number
	local size = Heightmap.GRID
	local function middle(value: number, from: number): number
		return from + (math.floor((value - from) / size - 0.5) + 0.5) * size
	end
	local x0, z0 = middle(x, -Heightmap.X_HALF), middle(z, Heightmap.Z_MIN)
	local fx, fz = (x - x0) / size, (z - z0) / size
	return (1 - fx) * (1 - fz) * column(x0, z0)
		+ fx * (1 - fz) * column(x0 + size, z0)
		+ (1 - fx) * fz * column(x0, z0 + size)
		+ fx * fz * column(x0 + size, z0 + size)
end

-- Every place that qualifies, not only the few picked, so a rule can't pass by luck; and again with a wider
-- edge, which rules some of them out.
local EDGE = 100
local all = HidingSpots.spots(with({ spacing = 1, count = 10_000 }))
local allWideEdge = HidingSpots.spots(with({ spacing = 1, count = 10_000, edge = EDGE }))

describe("HidingSpots.spots", function()
	it("finds some, no more than asked for, the same list each call", function()
		local spots = HidingSpots.spots()
		if #spots < 6 or #spots > config.count then
			error(`{#spots} spots`)
		end
		expect(HidingSpots.spots()).toBe(spots)
		expect(table.isfrozen(spots)).toBe(true)
	end)

	it("lets a camper walk out to each, from every stop, past every trunk and rock with room to spare", function()
		local seen: { [string]: boolean } = {}
		for _, id in Routes.STOP_IDS do
			local from = Routes.stop(id)
			for _, spot in HidingSpots.spots() do
				local route = MissingRules.walkOut(from.x, from.z, spot)
				for k = 2, #route do
					local a, b = route[k - 1], route[k]
					local key = `{a.x},{a.z},{b.x},{b.z}`
					if not seen[key] then
						seen[key] = true
						for _, t in scatter do
							if Paths.pointToSegment(t.x, t.z, a, b) < t.solid + config.clear then
								error(`{id} -> {spot.x}, {spot.z} walks into the {t.kind} at {t.x}, {t.z}`)
							end
						end
					end
				end
			end
		end
	end)

	-- The one from the first stop is asked about on its own first, so the few spots picked can't show that the rest are.
	it("leaves every way off the trails to each place that qualifies clear", function()
		for _, spot in all do
			for _, leg in MissingRules.exits(spot) do
				for _, t in scatter do
					if Paths.pointToSegment(t.x, t.z, leg.a, leg.b) < t.solid + config.clear then
						error(`the way out to {spot.x}, {spot.z} meets the {t.kind} at {t.x}, {t.z}`)
					end
				end
			end
		end
	end)

	it("picks the same spots when it works them out again", function()
		local spots, again = HidingSpots.spots(), HidingSpots.spots(with({}))
		expect(#again).toBe(#spots)
		for i, p in spots do
			expect(again[i]).toEqual(p)
		end
	end)

	it("stands each past the fence's margin", function()
		for _, p in all do
			expect(Boundary.inside(p.x, p.z)).toBe(false)
			for i, a in Boundary.POLYGON do
				local b = Boundary.POLYGON[i % #Boundary.POLYGON + 1]
				expect(Paths.pointToSegment(p.x, p.z, a, b) > MissingRules.OUTSIDE_MARGIN).toBe(true)
			end
		end
	end)

	it("stands each in from the terrain's edge", function()
		expect(#allWideEdge > 0 and #allWideEdge < #all).toBe(true)
		for edge, spots in { [config.edge] = all, [EDGE] = allWideEdge } do
			for _, p in spots do
				expect(math.abs(p.x) <= Heightmap.X_HALF - edge).toBe(true)
				expect(p.z >= Heightmap.Z_MIN + edge and p.z <= Heightmap.Z_MAX - edge).toBe(true)
			end
		end
	end)

	it("stands each on dry ground, level enough 4 studs every way", function()
		for _, p in all do
			expect(Heightmap.water(p.x, p.z)).toBe(nil)
			local y = Heightmap.height(p.x, p.z)
			for k = 0, 7 do
				local x, z = p.x + 4 * math.cos(k * math.pi / 4), p.z + 4 * math.sin(k * math.pi / 4)
				expect(Heightmap.water(x, z)).toBe(nil)
				local grade = math.abs(Heightmap.height(x, z) - y) / 4
				if grade > Scale.WALK_GRADE_MAX then
					error(`{p.x}, {p.z} has a {grade} grade`)
				end
			end
		end
	end)

	it("stands each off the road and the trails, and clear of every tree and rock", function()
		for _, p in all do
			for _, s in Paths.BUILT do
				expect(Paths.pointToSegment(p.x, p.z, s.a, s.b) > s.width / 2).toBe(true)
			end
			for _, t in scatter do
				if distance(p, t) < t.reach + config.clear then
					error(`{p.x}, {p.z} stands in the {t.kind} at {t.x}, {t.z}`)
				end
			end
		end
	end)

	it("keeps them apart, by the config's spacing", function()
		for _, spacing in { config.spacing, 2 * config.spacing } do
			local spots = HidingSpots.spots(with({ spacing = spacing }))
			for i, a in spots do
				for j = i + 1, #spots do
					expect(distance(a, spots[j]) >= spacing).toBe(true)
				end
			end
		end
	end)

	it("picks the place farthest from those already picked, until none is the config's spacing away", function()
		local spots = HidingSpots.spots()
		local nearest = table.create(#all, math.huge)
		for i, spot in spots do
			local own, farthest = math.huge, 0
			for j = 1, i - 1 do
				own = math.min(own, distance(spot, spots[j]))
			end
			for k, p in all do
				farthest = math.max(farthest, nearest[k])
				nearest[k] = math.min(nearest[k], distance(p, spot))
			end
			if own < farthest then
				error(`spot {i} is {own} from the others, another place {farthest}`)
			end
		end
		if #spots < config.count then
			expect(math.max(table.unpack(nearest)) < config.spacing).toBe(true)
		end
	end)

	it("never picks a place twice, even with no spacing", function()
		local spots = HidingSpots.spots(with({ spacing = 0, count = 10_000 }))
		expect(#spots).toBe(#all)
		local seen = {}
		for _, p in spots do
			local key = `{p.x},{p.z}`
			expect(seen[key]).toBe(nil)
			seen[key] = true
		end
	end)

	it("stops at the config's count", function()
		expect(#HidingSpots.spots(with({ count = 2 }))).toBe(2)
	end)

	it("returns an empty list when nothing qualifies", function()
		-- Nobody who can't climb at all gets off the centre's own pad.
		expect(#HidingSpots.spots(with({ grade = 0 }))).toBe(0)
	end)
end)

describe("HidingSpots.routes", function()
	it("walks past every trunk and rock with room to spare", function()
		expect(config.clear >= config.camperWidth / 2).toBe(true)
		for _, route in HidingSpots.routes() do
			for k = 2, #route do
				for _, t in scatter do
					if Paths.pointToSegment(t.x, t.z, route[k - 1], route[k]) < t.solid + config.clear then
						error(`{route[k].x}, {route[k].z} is in the {t.kind} at {t.x}, {t.z}`)
					end
				end
			end
		end
	end)

	it("gives frozen spots, routes and route points", function()
		for _, spot in HidingSpots.spots() do
			expect(table.isfrozen(spot)).toBe(true)
		end
		expect(table.isfrozen(HidingSpots.routes())).toBe(true)
		for _, route in HidingSpots.routes() do
			expect(table.isfrozen(route)).toBe(true)
			for _, point in route do
				expect(table.isfrozen(point)).toBe(true)
			end
		end
	end)

	it("walks from the camp centre to each spot over dry ground no steeper than a player walks", function()
		local spots, routes = HidingSpots.spots(), HidingSpots.routes()
		expect(#routes).toBe(#spots)
		for i, spot in spots do
			local route = routes[i]
			expect(distance(route[1], centre) <= Heightmap.GRID).toBe(true)
			expect(distance(route[#route], spot)).toBe(0)
			for k = 2, #route do
				local a, b = route[k - 1], route[k]
				local n = math.ceil(distance(a, b) / 0.5)
				local before = builtGround(a.x, a.z)
				for s = 1, n do
					local x, z = a.x + (b.x - a.x) * s / n, a.z + (b.z - a.z) * s / n
					if Heightmap.water(x, z) ~= nil then
						error(`wet at {x}, {z}`)
					end
					local y = builtGround(x, z)
					local grade = math.abs(y - before) / (distance(a, b) / n)
					if grade > Scale.WALK_GRADE_MAX + 1e-6 then
						error(`a {grade} grade at {x}, {z}`)
					end
					before = y
				end
			end
		end
	end)
end)

-- Whether the straight line from the player's eyes to (x, y, z) runs into the ground or into a tree: a cone the
-- config's share of its height and width, standing at its foot.
local function lineBlocked(x: number, y: number, z: number): boolean
	local eye = builtGround(centre.x, centre.z) + config.eyeHeight
	local dx, dy, dz = x - centre.x, y - eye, z - centre.z
	local length = math.sqrt(dx * dx + dz * dz)
	local n = math.ceil(length)
	for k = 1, n - 1 do
		local t = k / n
		if builtGround(centre.x + dx * t, centre.z + dz * t) > eye + dy * t then
			return true
		end
	end
	for _, tree in scatter do
		local away = ((tree.x - centre.x) * dx + (tree.z - centre.z) * dz) / length
		if tree.kind == "tree" and away > 0 and away < length then
			local base = tree.y
			local height, radius = config.treeHeight * tree.height, config.treeWidth * tree.reach
			for s = -radius, radius, 0.1 do
				local t = math.clamp((away + s) / length, 0, 1)
				local up = eye + dy * t - base
				local out = distance({ x = centre.x + dx * t, z = centre.z + dz * t }, tree)
				if up > 0 and out < radius * (1 - up / height) then
					return true
				end
			end
		end
	end
	return false
end

-- Fails when the player sees any of these points of a camper standing at `p`: shares of the camper's height, and of
-- half its width to either side.
local function expectOutOfSight(p: Point, heights: { number }, sides: { number })
	local ground = builtGround(p.x, p.z)
	local away = distance(p, centre)
	local sideX, sideZ = -(p.z - centre.z) / away, (p.x - centre.x) / away
	for _, height in heights do
		for _, side in sides do
			local up, off = height * config.camperHeight, side * config.camperWidth / 2
			if not lineBlocked(p.x + sideX * off, ground + up, p.z + sideZ * off) then
				error(`{p.x}, {p.z} shows {up} up, {off} to the side`)
			end
		end
	end
end

describe("HidingSpots.hidden", function()
	it("keeps the whole camper at every spot out of sight, measured again over the built ground", function()
		for _, p in HidingSpots.spots() do
			expectOutOfSight(p, { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1 }, { -1, -0.5, 0, 0.5, 1 })
		end
	end)

	-- Among so many places some are hidden only just, so measuring over any other ground shows. The points are the
	-- ones the module looks at; between them a sliver may show at a place that isn't picked.
	it("hides head, middle and feet at every place that qualifies", function()
		for _, p in all do
			expectOutOfSight(p, { 0.1, 0.5, 1 }, { -1, 0, 1 })
		end
	end)

	it("lets the ground alone hide some of them, but not from a player high above", function()
		local byGround = 0
		for _, p in HidingSpots.spots() do
			if HidingSpots.hidden(config, p, {}) then
				byGround += 1
			end
			expect(HidingSpots.hidden(with({ eyeHeight = 5_000 }), p, {})).toBe(false)
		end
		expect(byGround > 0).toBe(true)
	end)

	-- The camp centre is a flat pad, so on it only a tree can hide a camper.
	local function on(along: number, side: number): Point
		return { x = centre.x + along, z = centre.z + side }
	end
	local ground = Heightmap.height(centre.x, centre.z)
	-- A tree this high and wide, `side` studs off the line to the camper.
	local function tree(
		along: number,
		side: number,
		height: number,
		width: number,
		kind: Scatter.Kind?
	): { Scatter.Point }
		local p = on(along, side)
		return {
			{
				x = p.x,
				z = p.z,
				y = ground,
				kind = kind or "tree" :: Scatter.Kind,
				mesh = 1,
				scale = 1,
				yaw = 0,
				height = height,
				reach = width / 2,
				solid = 1,
			},
		}
	end
	local whole = with({ treeHeight = 1, treeWidth = 1 })
	local camper = on(24, 0)

	it("sees a camper on open level ground", function()
		expect(HidingSpots.hidden(whole, camper, {})).toBe(false)
	end)

	it("hides a camper behind a tree big enough to cover them", function()
		expect(HidingSpots.hidden(whole, camper, tree(12, 0, 30, 12))).toBe(true)
		-- As tall but thin as a pole, or as wide but knee high.
		expect(HidingSpots.hidden(whole, camper, tree(12, 0, 30, 0.5))).toBe(false)
		expect(HidingSpots.hidden(whole, camper, tree(12, 0, 2, 12))).toBe(false)
	end)

	it("counts only the config's share of a tree's height and width as cover", function()
		expect(HidingSpots.hidden(with({ treeHeight = 1, treeWidth = 0.05 }), camper, tree(12, 0, 30, 12))).toBe(false)
		expect(HidingSpots.hidden(with({ treeHeight = 0.05, treeWidth = 1 }), camper, tree(12, 0, 30, 12))).toBe(false)
	end)

	it("only counts a tree between the player and the camper, and no rocks", function()
		expect(HidingSpots.hidden(whole, camper, tree(12, 9, 30, 12))).toBe(false)
		expect(HidingSpots.hidden(whole, camper, tree(32, 0, 30, 12))).toBe(false)
		expect(HidingSpots.hidden(whole, camper, tree(-12, 0, 30, 12))).toBe(false)
		expect(HidingSpots.hidden(whole, camper, tree(12, 0, 30, 12, "rock"))).toBe(false)
	end)

	it("needs all of the camper covered, not only the middle", function()
		expect(HidingSpots.hidden(whole, camper, tree(12, 0, 30, 4))).toBe(true)
		local wide = with({ treeHeight = 1, treeWidth = 1, camperWidth = 10 })
		expect(HidingSpots.hidden(wide, camper, tree(12, 0, 30, 4))).toBe(false)
	end)

	it("counts the scattered trees Scenery places when given none", function()
		-- Places close behind a scattered tree that the ground alone doesn't hide.
		local byTree = 0
		for _, tree in scatter do
			local away = distance(tree, centre)
			for behind = 1, 24 do
				local t = 1 + behind / away
				local p = { x = centre.x + (tree.x - centre.x) * t, z = centre.z + (tree.z - centre.z) * t }
				if HidingSpots.hidden(config, p, scatter) and not HidingSpots.hidden(config, p, {}) then
					byTree += 1
					expect(HidingSpots.hidden(config, p)).toBe(true)
				end
			end
		end
		expect(byTree > 0).toBe(true)
	end)
end)

-- hidden leaves out the trees too far from the line of sight to cover any of the camper.
describe("HidingSpots.hidden's shortcut", function()
	it("changes nothing: the same places are hidden as when every tree is looked at", function()
		local slow = plain("HidingSpots", "ROUNDING", "math.huge")
		local wide = with({ camperWidth = 10, treeWidth = 1 })
		local hidden = 0
		for x = -250, 250, 10 do
			for z = -350, 350, 10 do
				local p = { x = x + z % 7, z = z + x % 9 }
				for _, c in { config, wide } do
					local quick = HidingSpots.hidden(c, p)
					hidden += if quick then 1 else 0
					if quick ~= slow.hidden(c, p) then
						error(`{p.x}, {p.z} is {if quick then "" else "not "}hidden`)
					end
				end
			end
		end
		expect(hidden > 100).toBe(true)
	end)
end)

-- Before asking for every leg out to a spot, it looks at the last leg from the first stop.
describe("HidingSpots' quick look at a spot", function()
	it("looks at a leg that is one of the legs out to it", function()
		local stop = Routes.stop(Routes.STOP_IDS[1])
		for i = 1, #all, 10 do
			local route = MissingRules.walkOut(stop.x, stop.z, all[i])
			local a, b = route[#route - 1], route[#route]
			local found = false
			for _, leg in MissingRules.exits(all[i]) do
				found = found or (distance(leg.a, a) == 0 and distance(leg.b, b) == 0)
			end
			expect(found).toBe(true)
		end
	end)
end)

-- Pinned so that a change meant only to be faster can't move a hiding spot. When one
-- is meant to (new terrain, trails, art or rules), check the world and put the number the failure prints here.
local SPOTS = 1693992777

describe("HidingSpots' fingerprint", function()
	it("has every spot where it was, in the same order", function()
		expect(fingerprint(HidingSpots.spots())).toBe(SPOTS)
	end)
end)
