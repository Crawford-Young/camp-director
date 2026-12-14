--!strict
-- Rules for campers going missing, counselor supervision and rescue. Pure; callers pass values in.

local Boundary = require("./Boundary")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Routes = require("./Routes")
local Scale = require("./Scale")
local Sites = require("./Sites")

type Point = Sites.Point

export type Reason = "unhappy" | "wandered"

local MissingRules = {}

MissingRules.WANDER_CHANCE_PER_SECOND = 1 / 120
MissingRules.RESCUE_RANGE = 12
MissingRules.RETURN_FLOOR = 60

-- Campers the counselors can supervise at once.
function MissingRules.slots(counselors: number, perCounselor: number): number
	assert(
		counselors >= 0 and counselors < math.huge and counselors == math.floor(counselors),
		`counselors must be a whole number >= 0, got {counselors}`
	)
	return counselors * perCounselor
end

-- The first `slots` ids of `order` (arrival order) are supervised.
function MissingRules.supervised(order: { string }, slots: number): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for i, id in order do
		if i > slots then
			break
		end
		out[id] = true
	end
	return out
end

-- Studs past the fence a camper may stand before counting as outside (the gate stands 11 out).
MissingRules.OUTSIDE_MARGIN = 6

-- Distance from (x, z) to the nearest fence edge.
local function fenceDistance(x: number, z: number): number
	local poly = Boundary.POLYGON
	local best = math.huge
	for i, a in poly do
		best = math.min(best, Paths.pointToSegment(x, z, a, poly[i % #poly + 1]))
	end
	return best
end

-- Outside the camp's boundary polygon by more than OUTSIDE_MARGIN.
function MissingRules.isOutside(x: number, z: number): boolean
	return not Boundary.inside(x, z) and fenceDistance(x, z) > MissingRules.OUTSIDE_MARGIN
end

-- Hideouts -------------------------------------------------------------------------------------------------------------

local HIDEOUT_MIN, HIDEOUT_MAX = 25, 90 -- studs outside the fence
local HIDEOUT_EDGE = 40 -- studs in from the terrain's edges
local HIDEOUT_SPACING = 60
local HIDEOUT_COUNT = 10
local SCAN = 4 -- studs between candidate spots, and between route grid cells
local LEG = 60 -- longest leg of an exit route
local SAMPLE = 0.5 -- studs between dry-ground samples along a leg
local SHORE_CLEAR = 1 -- a leg keeps this far off the water but at its ends

local function dry(x: number, z: number): boolean
	return Heightmap.water(x, z) == nil
end

-- Dry, and level enough within 4 studs for a player to walk.
local function standable(x: number, z: number): boolean
	if not dry(x, z) then
		return false
	end
	local y = Heightmap.height(x, z)
	for k = 0, 7 do
		local a = k * math.pi / 4
		local px, pz = x + math.cos(a) * 4, z + math.sin(a) * 4
		if not dry(px, pz) or math.abs(Heightmap.height(px, pz) - y) / 4 >= Scale.WALK_GRADE_MAX then
			return false
		end
	end
	return true
end

local cachedHideouts: { Point }? = nil

-- Where a wandered camper ends up: HIDEOUT_COUNT dry, walkable spots HIDEOUT_MIN to HIDEOUT_MAX outside the fence, at
-- least HIDEOUT_SPACING apart, spread round the camp by farthest-point picking. Built on first use and cached.
function MissingRules.hideouts(): { Point }
	if cachedHideouts then
		return cachedHideouts
	end
	local candidates: { Point } = {}
	local xLimit = Heightmap.X_HALF - HIDEOUT_EDGE
	for x = -xLimit, xLimit, SCAN do
		for z = Heightmap.Z_MIN + HIDEOUT_EDGE, Heightmap.Z_MAX - HIDEOUT_EDGE, SCAN do
			if not Boundary.inside(x, z) then
				local d = fenceDistance(x, z)
				if d >= HIDEOUT_MIN and d <= HIDEOUT_MAX and standable(x, z) then
					table.insert(candidates, { x = x, z = z })
				end
			end
		end
	end
	assert(#candidates > 0, "no hideout candidates")
	-- Each candidate's distance to the nearest spot picked so far; start from the first in scan order.
	local picked: { Point } = { candidates[1] }
	local nearest: { number } = {}
	for i, c in candidates do
		nearest[i] = math.sqrt((c.x - candidates[1].x) ^ 2 + (c.z - candidates[1].z) ^ 2)
	end
	while #picked < HIDEOUT_COUNT do
		local best, bestD = 0, -1
		for i, d in nearest do
			if d > bestD then
				best, bestD = i, d
			end
		end
		if bestD < HIDEOUT_SPACING then
			break
		end
		local p = candidates[best]
		table.insert(picked, p)
		for i, c in candidates do
			nearest[i] = math.min(nearest[i], math.sqrt((c.x - p.x) ^ 2 + (c.z - p.z) ^ 2))
		end
	end
	for i, p in picked do
		picked[i] = table.freeze(p)
	end
	cachedHideouts = table.freeze(picked)
	return picked
end

-- Exit routes ----------------------------------------------------------------------------------------------------------

-- Whether a -> b goes round the water: every sample along it dry, and away from its ends every sample SHORE_CLEAR
-- either side of it dry too, so a leg never cuts across a bit of shore narrower than the sample step.
local function clear(ax: number, az: number, bx: number, bz: number): boolean
	local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
	local n = math.max(1, math.ceil(len / SAMPLE))
	local px, pz = 0, 0
	if len > 0 then
		px, pz = -(bz - az) / len * SHORE_CLEAR, (bx - ax) / len * SHORE_CLEAR
	end
	for k = 0, n do
		local x, z = ax + (bx - ax) * k / n, az + (bz - az) * k / n
		if not dry(x, z) then
			return false
		end
		local along = len * k / n
		if along > SHORE_CLEAR and len - along > SHORE_CLEAR and not (dry(x + px, z + pz) and dry(x - px, z - pz)) then
			return false
		end
	end
	return true
end

local NX = (2 * Heightmap.X_HALF) // SCAN + 1
local NZ = (Heightmap.Z_MAX - Heightmap.Z_MIN) // SCAN + 1

local function cellPoint(cell: number): (number, number)
	local ix, iz = (cell - 1) % NX, (cell - 1) // NX
	return -Heightmap.X_HALF + ix * SCAN, Heightmap.Z_MIN + iz * SCAN
end

local function cellAt(ix: number, iz: number): number?
	if ix < 0 or ix >= NX or iz < 0 or iz >= NZ then
		return nil
	end
	return iz * NX + ix + 1
end

local dryCells: { [number]: boolean } = {}
local function dryCell(cell: number): boolean
	local known = dryCells[cell]
	if known == nil then
		known = dry(cellPoint(cell))
		dryCells[cell] = known
	end
	return known
end

local NEIGHBOURS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

-- Dijkstra over the dry grid from a hideout's cell: each reached cell's next cell towards the hideout.
local fields: { [string]: { [number]: number } } = {}
local function fieldTo(hideout: Point, goal: number): { [number]: number }
	local key = `{hideout.x},{hideout.z}`
	local cached = fields[key]
	if cached then
		return cached
	end
	local nextCell: { [number]: number } = { [goal] = goal }
	local dist: { [number]: number } = { [goal] = 0 }
	local heap: { { number } } = { { 0, goal } }
	local function push(d: number, cell: number)
		table.insert(heap, { d, cell })
		local i = #heap
		while i > 1 and heap[i // 2][1] > heap[i][1] do
			heap[i], heap[i // 2] = heap[i // 2], heap[i]
			i //= 2
		end
	end
	local function pop(): { number }
		local top = heap[1]
		heap[1] = heap[#heap]
		heap[#heap] = nil
		local i = 1
		while true do
			local l, r, s = 2 * i, 2 * i + 1, i
			if l <= #heap and heap[l][1] < heap[s][1] then
				s = l
			end
			if r <= #heap and heap[r][1] < heap[s][1] then
				s = r
			end
			if s == i then
				break
			end
			heap[i], heap[s] = heap[s], heap[i]
			i = s
		end
		return top
	end
	while #heap > 0 do
		local top = pop()
		local d, cell = top[1], top[2]
		if d <= dist[cell] then
			local ix, iz = (cell - 1) % NX, (cell - 1) // NX
			local x, z = cellPoint(cell)
			for _, o in NEIGHBOURS do
				local n = cellAt(ix + o[1], iz + o[2])
				if n and dryCell(n) then
					local nx, nz = cellPoint(n)
					local nd = d + math.sqrt(o[1] * o[1] + o[2] * o[2]) * SCAN
					if (dist[n] == nil or nd < dist[n]) and dry((x + nx) / 2, (z + nz) / 2) then
						dist[n], nextCell[n] = nd, cell
						push(nd, n)
					end
				end
			end
		end
	end
	fields[key] = nextCell
	return nextCell
end

-- The reached grid cell nearest (x, z) that a dry straight walk from it reaches.
local function entryCell(x: number, z: number, field: { [number]: number }): number?
	local ix, iz = math.round((x + Heightmap.X_HALF) / SCAN), math.round((z - Heightmap.Z_MIN) / SCAN)
	for ring = 0, 3 do
		local best, bestD = nil, math.huge
		for dx = -ring, ring do
			for dz = -ring, ring do
				local cell = cellAt(ix + dx, iz + dz)
				if cell and field[cell] then
					local cx, cz = cellPoint(cell)
					local d = (cx - x) ^ 2 + (cz - z) ^ 2
					if d < bestD and clear(x, z, cx, cz) then
						best, bestD = cell, d
					end
				end
			end
		end
		if best then
			return best
		end
	end
	return nil
end

-- Waypoints from a camper at (x, z) in camp to a hideout over dry ground, in legs of at most LEG: straight when the
-- line is dry, otherwise the shortest grid route with its corners pulled tight. The start is not included; the last
-- waypoint is the hideout.
function MissingRules.exitFor(x: number, z: number, hideout: Point): { Point }
	local corners: { Point } = { { x = x, z = z } }
	if not clear(x, z, hideout.x, hideout.z) then
		local gx = math.round((hideout.x + Heightmap.X_HALF) / SCAN)
		local gz = math.round((hideout.z - Heightmap.Z_MIN) / SCAN)
		local goal = assert(cellAt(gx, gz), "hideout off the terrain")
		local field = fieldTo(hideout, goal)
		local cell = entryCell(x, z, field)
		if cell then
			local chain: { Point } = { corners[1] }
			while true do
				local cx, cz = cellPoint(cell)
				table.insert(chain, { x = cx, z = cz })
				if cell == goal then
					break
				end
				cell = field[cell]
			end
			table.insert(chain, { x = hideout.x, z = hideout.z })
			-- String-pull: from each corner, jump to the farthest chain point a dry straight walk reaches.
			local i = 1
			while i < #chain do
				local j = #chain
				while j > i + 1 and not clear(chain[i].x, chain[i].z, chain[j].x, chain[j].z) do
					j -= 1
				end
				table.insert(corners, chain[j])
				i = j
			end
		end
	end
	if #corners == 1 then
		table.insert(corners, { x = hideout.x, z = hideout.z })
	end
	local route: { Point } = {}
	for k = 2, #corners do
		local a, b = corners[k - 1], corners[k]
		local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) / LEG))
		for s = 1, n do
			table.insert(route, if s == n then b else { x = a.x + (b.x - a.x) * s / n, z = a.z + (b.z - a.z) * s / n })
		end
	end
	return route
end

-- A walk out of camp for a camper at (x, z): along the trails (Routes.path) towards the hideout for as long as they
-- stay in camp, then off them by exitFor. Starts at (x, z), ends at the hideout.
function MissingRules.walkOut(x: number, z: number, hideout: Point): { Point }
	local trail = Routes.path(x, z, hideout.x, hideout.z)
	-- Routes.path ends with a straight hop to the target, and may follow the road out under the arch and back in:
	-- keep its waypoints up to the first one outside, and let exitFor take a dry way from there.
	local route: { Point } = { trail[1] }
	for i = 2, #trail - 1 do
		if MissingRules.isOutside(trail[i].x, trail[i].z) then
			break
		end
		table.insert(route, trail[i])
	end
	local leave = route[#route]
	for _, p in MissingRules.exitFor(leave.x, leave.z, hideout) do
		table.insert(route, p)
	end
	return route
end

export type Stage = "inside" | "outside"

-- Where a camper walking out stands: "inside" until it is outside (isOutside), when it counts as missing.
function MissingRules.stage(x: number, z: number): Stage
	return if MissingRules.isOutside(x, z) then "outside" else "inside"
end

-- Seconds a rescued camper cannot wander off by the random roll.
MissingRules.RESCUE_GRACE = 30

-- Whether an unsupervised camper wanders off this tick; `roll` is uniform in [0, 1).
-- `graceLeft` is the seconds of rescue grace remaining; while positive the camper stays put.
function MissingRules.wanders(
	supervised: boolean,
	dt: number,
	roll: number,
	chancePerSecond: number?,
	graceLeft: number?
): boolean
	if supervised or (graceLeft ~= nil and graceLeft > 0) then
		return false
	end
	local p = chancePerSecond or MissingRules.WANDER_CHANCE_PER_SECOND
	return roll < 1 - (1 - p) ^ dt
end

-- Why a camper counts as missing, if at all. A supervised depleted camper is topped up by the caller.
function MissingRules.check(camper: { depleted: boolean, x: number, z: number, supervised: boolean }): Reason?
	if MissingRules.isOutside(camper.x, camper.z) then
		return "wandered"
	end
	if camper.depleted and not camper.supervised then
		return "unhappy"
	end
	return nil
end

function MissingRules.canRescue(distance: number, range: number?): boolean
	return distance <= (range or MissingRules.RESCUE_RANGE)
end

return table.freeze(MissingRules)
