--!strict
-- Nothing here names a terrain coordinate, so the spec holds when the hills change. The walk and the sight lines are
-- measured again from Heightmap alone, with none of the module's helpers.
local Harness = require("./harness")
local Boundary = require("../src/shared/Boundary")
local Heightmap = require("../src/shared/Heightmap")
local HidingSpots = require("../src/shared/HidingSpots")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")

type Point = Sites.Point

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = HidingSpots.DEFAULT
local centre = HidingSpots.CENTRE
local scatter = Scatter.points(Heightmap.SEED, Scatter.COUNT)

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
local function builtGround(x: number, z: number): number
	local size = Heightmap.GRID
	local function middle(value: number, from: number): number
		return from + (math.floor((value - from) / size - 0.5) + 0.5) * size
	end
	local x0, z0 = middle(x, -Heightmap.X_HALF), middle(z, Heightmap.Z_MIN)
	local fx, fz = (x - x0) / size, (z - z0) / size
	return (1 - fx) * (1 - fz) * Heightmap.height(x0, z0)
		+ fx * (1 - fz) * Heightmap.height(x0 + size, z0)
		+ (1 - fx) * fz * Heightmap.height(x0, z0 + size)
		+ fx * fz * Heightmap.height(x0 + size, z0 + size)
end

-- Every place that qualifies, not only the few picked, so a rule can't pass by luck; and again with a wider
-- edge, which rules some of them out.
local EDGE = 100
local all = HidingSpots.spots(with({ spacing = 1, count = 10_000 }))
local allWideEdge = HidingSpots.spots(with({ spacing = 1, count = 10_000, edge = EDGE }))

describe("HidingSpots.spots", function()
	it("finds some, no more than asked for, the same list each call", function()
		local spots = HidingSpots.spots()
		-- Main's terrain and the mountain terrain of PR #23 both give at least this many.
		if #spots < 5 or #spots > config.count then
			error(`{#spots} spots`)
		end
		expect(HidingSpots.spots()).toBe(spots)
		expect(table.isfrozen(spots)).toBe(true)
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
				expect(distance(p, t) >= config.clear).toBe(true)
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

	it("stops at the config's count", function()
		expect(#HidingSpots.spots(with({ count = 2 }))).toBe(2)
	end)

	it("returns an empty list when nothing qualifies", function()
		-- Nobody who can't climb at all gets off the centre's own pad.
		expect(#HidingSpots.spots(with({ grade = 0 }))).toBe(0)
	end)
end)

describe("HidingSpots.routes", function()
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

-- Whether the straight line from the player's eyes to (x, y, z) runs into the ground or into a tree: a cone of the
-- config's size standing on the ground.
local function lineBlocked(x: number, y: number, z: number): boolean
	local eye = Heightmap.height(centre.x, centre.z) + config.eyeHeight
	local dx, dy, dz = x - centre.x, y - eye, z - centre.z
	local length = math.sqrt(dx * dx + dz * dz)
	local n = math.ceil(length)
	for k = 1, n - 1 do
		local t = k / n
		if Heightmap.height(centre.x + dx * t, centre.z + dz * t) > eye + dy * t then
			return true
		end
	end
	for _, tree in scatter do
		local away = ((tree.x - centre.x) * dx + (tree.z - centre.z) * dz) / length
		if tree.kind == "tree" and away > 0 and away < length then
			local base = Heightmap.height(tree.x, tree.z)
			local height, radius = config.treeHeight * tree.scale, config.treeWidth / 2 * tree.scale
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

describe("HidingSpots.hidden", function()
	it("keeps the whole camper at every spot out of sight, measured again from the heightmap", function()
		for _, p in HidingSpots.spots() do
			local ground = Heightmap.height(p.x, p.z)
			local away = distance(p, centre)
			local sideX, sideZ = -(p.z - centre.z) / away, (p.x - centre.x) / away
			for up = 0.5, config.camperHeight, 0.5 do
				for side = -1, 1, 0.5 do
					local off = side * config.camperWidth / 2
					if not lineBlocked(p.x + sideX * off, ground + up, p.z + sideZ * off) then
						error(`{p.x}, {p.z} shows {up} up, {off} to the side`)
					end
				end
			end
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
	local function tree(along: number, side: number, kind: ("tree" | "rock")?): { Scatter.Point }
		local p = on(along, side)
		return { { x = p.x, z = p.z, kind = kind or "tree", scale = 1, yaw = 0 } }
	end
	local camper = on(24, 0)

	it("sees a camper on open level ground", function()
		expect(HidingSpots.hidden(config, camper, {})).toBe(false)
	end)

	it("hides a camper behind a tree big enough to cover them", function()
		local big = with({ treeHeight = 30, treeWidth = 12 })
		expect(HidingSpots.hidden(big, camper, tree(12, 0))).toBe(true)
		-- As tall but thin as a pole, or as wide but knee high.
		expect(HidingSpots.hidden(with({ treeHeight = 30, treeWidth = 0.5 }), camper, tree(12, 0))).toBe(false)
		expect(HidingSpots.hidden(with({ treeHeight = 2, treeWidth = 12 }), camper, tree(12, 0))).toBe(false)
	end)

	it("only counts a tree between the player and the camper, and no rocks", function()
		local big = with({ treeHeight = 30, treeWidth = 12 })
		expect(HidingSpots.hidden(big, camper, tree(12, 9))).toBe(false)
		expect(HidingSpots.hidden(big, camper, tree(32, 0))).toBe(false)
		expect(HidingSpots.hidden(big, camper, tree(-12, 0))).toBe(false)
		expect(HidingSpots.hidden(big, camper, tree(12, 0, "rock"))).toBe(false)
	end)

	it("needs all of the camper covered, not only the middle", function()
		local big: { [string]: number } = { treeHeight = 30, treeWidth = 4 }
		expect(HidingSpots.hidden(with(big), camper, tree(12, 0))).toBe(true)
		big.camperWidth = 10
		expect(HidingSpots.hidden(with(big), camper, tree(12, 0))).toBe(false)
	end)

	it("counts the scattered trees Scenery places when given none", function()
		for _, p in HidingSpots.spots() do
			expect(HidingSpots.hidden(config, p)).toBe(true)
			expect(HidingSpots.hidden(config, p, scatter)).toBe(true)
		end
	end)
end)
