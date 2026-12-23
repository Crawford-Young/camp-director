--!strict
-- Where a missing camper hides (camp-director#7): spots in the hills outside the fence that a player can walk to from
-- the camp centre and a camper from every stop (MissingRules.walkOut), and that the ground or a tree hides from a player
-- standing there. Pure; worked out from Heightmap and Scatter once, on first use. Every tree and rock Scenery stands is
-- in the way; of those only the trees count as cover, and no building does.

local Heightmap = require("./Heightmap")
local MissingRules = require("./MissingRules")
local Paths = require("./Paths")
local Routes = require("./Routes")
local Scale = require("./Scale")
local Scatter = require("./Scatter")
local Sites = require("./Sites")

type Point = Sites.Point

export type Config = {
	eyeHeight: number, -- the player's eyes above the ground at the camp centre
	camperHeight: number, -- a little over the tallest camper (0.82 of a 5.5 player, Looks)
	camperWidth: number, -- shoulder to shoulder
	treeHeight: number, -- how much of a tree's height counts as cover: a cone standing at its foot
	treeWidth: number, -- how much of its width that cone has across its base
	grade: number, -- the steepest rise per run on the walk there, and round the spot
	edge: number, -- studs in from the terrain's edges
	clear: number, -- studs of room: from a spot to any branch or rock, from a walk there to any trunk or rock
	spacing: number, -- studs between two spots
	count: number, -- the most spots to pick
}

local HidingSpots = {}

-- A tree's cover is less than its mesh, whose edge has gaps and which leans: too small only means fewer spots, too big
-- would call a camper in plain view hidden.
HidingSpots.DEFAULT = table.freeze({
	eyeHeight = 5,
	camperHeight = 5,
	camperWidth = 3,
	treeHeight = 0.9,
	treeWidth = 0.8,
	grade = Scale.WALK_GRADE_MAX,
	edge = 40,
	clear = 1.5, -- half a camper; a player's body is narrower, 2 wide
	spacing = 60,
	count = 10,
}) :: Config

-- The campfire ring: the site nearest the middle of the fence, where the whole camp gathers.
HidingSpots.CENTRE = Sites.ACTIVITIES.campfire
local CENTRE = HidingSpots.CENTRE

-- The ground as TerrainBuilder builds it: one column per GRID studs, as high as the heightmap at the column's middle,
-- and straight between them. Kept, because the heightmap is slow and every sight line reads it hundreds of times.
local GRID = Heightmap.GRID
local NX, NZ = 2 * Heightmap.X_HALF // GRID, (Heightmap.Z_MAX - Heightmap.Z_MIN) // GRID
local X0, Z0 = GRID / 2 - Heightmap.X_HALF, GRID / 2 + Heightmap.Z_MIN

local function columnPoint(column: number): (number, number)
	return X0 + (column % NX) * GRID, Z0 + (column // NX) * GRID
end

local heights: { [number]: number } = {}
local function columnHeight(column: number): number
	local known = heights[column]
	if known == nil then
		known = Heightmap.height(columnPoint(column))
		heights[column] = known
	end
	return known
end

local function groundAt(x: number, z: number): number
	local gx, gz = math.clamp((x - X0) / GRID, 0, NX - 1), math.clamp((z - Z0) / GRID, 0, NZ - 1)
	local ix, iz = math.min(math.floor(gx), NX - 2), math.min(math.floor(gz), NZ - 2)
	local fx, fz, column = gx - ix, gz - iz, iz * NX + ix
	local near = columnHeight(column) * (1 - fx) + columnHeight(column + 1) * fx
	local far = columnHeight(column + NX) * (1 - fx) + columnHeight(column + NX + 1) * fx
	return near * (1 - fz) + far * fz
end

local ROUNDING = 1e-6 -- on a distance test that only saves work, so that rounding never decides it
local SIGHT_STEP = GRID / 2 -- studs between ground samples along a sight line

-- Whether the ground or one of `trees` (no rocks) stands on the line from the player's eyes to the point `y` high over
-- (x, z).
local function blocked(config: Config, x: number, y: number, z: number, trees: { Scatter.Point }): boolean
	local eye = groundAt(CENTRE.x, CENTRE.z) + config.eyeHeight
	local dx, dy, dz = x - CENTRE.x, y - eye, z - CENTRE.z
	local length = math.sqrt(dx * dx + dz * dz)
	for along = SIGHT_STEP, length - SIGHT_STEP, SIGHT_STEP do
		local t = along / length
		if groundAt(CENTRE.x + dx * t, CENTRE.z + dz * t) > eye + dy * t then
			return true
		end
	end
	for _, tree in trees do
		local tx, tz = tree.x - CENTRE.x, tree.z - CENTRE.z
		local t = (tx * dx + tz * dz) / (length * length)
		local aside = math.abs(tx * dz - tz * dx) / length
		local radius = config.treeWidth * tree.reach
		if t > 0 and t < 1 and aside < radius then
			local up = eye + dy * t - tree.y
			if up > 0 and aside < radius * (1 - up / (config.treeHeight * tree.height)) then
				return true
			end
		end
	end
	return false
end

-- Whether a camper at `spot` is wholly out of sight of a player standing at the camp centre. `trees` are the ones that
-- can cover them (rocks in the list are ignored), by default those Scenery places.
function HidingSpots.hidden(config: Config, spot: Point, trees: { Scatter.Point }?): boolean
	local dx, dz = spot.x - CENTRE.x, spot.z - CENTRE.z
	local length = math.sqrt(dx * dx + dz * dz)
	if length == 0 then
		return false
	end
	-- Every line below ends within half a camper of the spot, so a tree farther than that from the line to the spot
	-- itself stands on none of them.
	local cover: { Scatter.Point } = {}
	for _, tree in trees or Scatter.placed() do
		local near = config.treeWidth * tree.reach + config.camperWidth / 2 + ROUNDING
		if tree.kind == "tree" and Paths.pointToSegment(tree.x, tree.z, CENTRE, spot) < near then
			table.insert(cover, tree)
		end
	end
	local ground = groundAt(spot.x, spot.z)
	-- Head, middle and feet, each at both shoulders and between them: head first, as it shows most often.
	for _, up in { 1, 0.5, 0.1 } do
		for side = -0.5, 0.5, 0.5 do
			local off = side * config.camperWidth / length
			if not blocked(config, spot.x - dz * off, ground + up * config.camperHeight, spot.z + dx * off, cover) then
				return false
			end
		end
	end
	return true
end

local function dry(x: number, z: number): boolean
	return Heightmap.water(x, z) == nil
end

-- The trunks and rocks near enough each column to be in the way of a step from it.
local function solids(config: Config): { [number]: { Scatter.Point } }
	local out: { [number]: { Scatter.Point } } = {}
	for _, p in Scatter.placed() do
		local near = p.solid + config.clear + GRID
		for ix = math.max(math.ceil((p.x - near - X0) / GRID), 0), math.min((p.x + near - X0) // GRID, NX - 1) do
			for iz = math.max(math.ceil((p.z - near - Z0) / GRID), 0), math.min((p.z + near - Z0) // GRID, NZ - 1) do
				local list = out[iz * NX + ix] or {}
				table.insert(list, p)
				out[iz * NX + ix] = list
			end
		end
	end
	return out
end

-- Every column a player can walk to from the camp centre, each with the column before it on the way, and the columns
-- in the order reached. Steps go along the grid, where the ground between two columns is one straight slope.
local function walk(config: Config): ({ [number]: number }, { number })
	local start = (CENTRE.z - Heightmap.Z_MIN) // GRID * NX + (CENTRE.x + Heightmap.X_HALF) // GRID
	local from: { [number]: number } = { [start] = start }
	local reached = { start }
	local solid = solids(config)
	local function try(column: number, dx: number, dz: number)
		local ix, iz = column % NX + dx, column // NX + dz
		local to = iz * NX + ix
		if ix < 0 or ix >= NX or iz < 0 or iz >= NZ or from[to] ~= nil then
			return
		end
		if math.abs(columnHeight(to) - columnHeight(column)) > config.grade * GRID then
			return
		end
		local x, z = columnPoint(column)
		local a, b = { x = x, z = z }, { x = x + dx * GRID, z = z + dz * GRID }
		for _, p in solid[column] or {} do
			if Paths.pointToSegment(p.x, p.z, a, b) < p.solid + config.clear then
				return
			end
		end
		for k = 1, GRID do
			if not dry(x + dx * k, z + dz * k) then
				return
			end
		end
		from[to] = column
		table.insert(reached, to)
	end
	-- `reached` grows while it is read: a queue, so each route is a shortest one.
	local i = 1
	while i <= #reached do
		local column = reached[i]
		try(column, 1, 0)
		try(column, -1, 0)
		try(column, 0, 1)
		try(column, 0, -1)
		i += 1
	end
	return from, reached
end

-- Dry and level enough a stride (4 studs) every way, off the road and the trails, and out of the trees and rocks.
local function standable(config: Config, x: number, z: number): boolean
	if Paths.surface(x, z) ~= nil then
		return false
	end
	for _, p in Scatter.placed() do
		if (p.x - x) ^ 2 + (p.z - z) ^ 2 < (p.reach + config.clear) ^ 2 then
			return false
		end
	end
	local y = Heightmap.height(x, z)
	for k = 0, 7 do
		local px, pz = x + 4 * math.cos(k * math.pi / 4), z + 4 * math.sin(k * math.pi / 4)
		if not dry(px, pz) or math.abs(Heightmap.height(px, pz) - y) / 4 > config.grade then
			return false
		end
	end
	return true
end

-- Whether campers can walk out to `spot` from every stop with `clear` round them. The trails are clear already, so only
-- the legs off them are looked at.
local function reachable(config: Config, spot: Point): boolean
	local function open(a: Point, b: Point): boolean
		for _, p in Scatter.placed() do
			if Paths.pointToSegment(p.x, p.z, a, b) < p.solid + config.clear then
				return false
			end
		end
		return true
	end
	-- The last leg from one stop first: it is one of the legs below, mostly the one in the way, and quick to work out.
	local stop = Routes.stop(Routes.STOP_IDS[1])
	local route = MissingRules.walkOut(stop.x, stop.z, spot)
	if not open(route[#route - 1], route[#route]) then
		return false
	end
	for _, leg in MissingRules.exits(spot) do
		if not open(leg.a, leg.b) then
			return false
		end
	end
	return true
end

-- Up to `count` of the candidates, each the one farthest from those before it, until none is `spacing` away. One that
-- campers can't reach is passed over; that is asked only of a candidate about to be picked, since it is slow.
local function spread(config: Config, candidates: { number }): { number }
	local picked: { number } = {}
	local nearest = table.create(#candidates, math.huge)
	while #picked < config.count do
		local best: number?, bestDistance = nil, config.spacing
		for i, d in nearest do
			if d >= bestDistance and (best == nil or d > bestDistance) then
				best, bestDistance = i, d
			end
		end
		if best == nil then
			break
		end
		-- Never looked at again, whatever the spacing.
		nearest[best] = -math.huge
		local x, z = columnPoint(candidates[best])
		if not reachable(config, { x = x, z = z }) then
			continue
		end
		table.insert(picked, candidates[best])
		for i, column in candidates do
			local cx, cz = columnPoint(column)
			nearest[i] = math.min(nearest[i], math.sqrt((cx - x) ^ 2 + (cz - z) ^ 2))
		end
	end
	return picked
end

type Found = { spots: { Point }, routes: { { Point } } }

local function find(config: Config): Found
	local from, reached = walk(config)
	local xLimit = Heightmap.X_HALF - config.edge
	local zMin, zMax = Heightmap.Z_MIN + config.edge, Heightmap.Z_MAX - config.edge
	local candidates: { number } = {}
	for _, column in reached do
		local x, z = columnPoint(column)
		if
			math.abs(x) <= xLimit
			and z >= zMin
			and z <= zMax
			and MissingRules.isOutside(x, z)
			and standable(config, x, z) -- before the sight lines, which are the slow part
			and HidingSpots.hidden(config, { x = x, z = z })
		then
			table.insert(candidates, column)
		end
	end

	local spots: { Point }, routes: { { Point } } = {}, {}
	for _, column in spread(config, candidates) do
		local route: { Point } = {}
		local at = column
		while true do
			local x, z = columnPoint(at)
			table.insert(route, 1, table.freeze({ x = x, z = z }))
			if from[at] == at then
				break
			end
			at = from[at]
		end
		table.insert(spots, route[#route])
		table.insert(routes, table.freeze(route))
	end
	return table.freeze({ spots = table.freeze(spots), routes = table.freeze(routes) })
end

local cachedFound: Found? = nil
local function found(config: Config?): Found
	if config ~= nil and config ~= HidingSpots.DEFAULT then
		return find(config)
	end
	local result = cachedFound or find(HidingSpots.DEFAULT)
	cachedFound = result
	return result
end

-- The hiding spots, spread as far apart as they go: at most `count`, fewer (even none) when fewer qualify. Kept after
-- the first call for the default config, worked out each time for any other.
function HidingSpots.spots(config: Config?): { Point }
	return found(config).spots
end

-- The walk that shows each spot can be reached, in the order of spots(): a point every GRID studs, from the camp
-- centre's column to the spot.
function HidingSpots.routes(config: Config?): { { Point } }
	return found(config).routes
end

return table.freeze(HidingSpots)
