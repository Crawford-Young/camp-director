--!strict
-- Rules for campers going missing, counselor supervision and rescue. Pure; callers pass values in.

local Boundary = require("./Boundary")
local Fights = require("./Fights")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Routes = require("./Routes")
local Sites = require("./Sites")

type Point = Sites.Point

export type Reason = "unhappy" | "wandered"

local MissingRules = {}

MissingRules.RESCUE_RANGE = 12
MissingRules.RETURN_FLOOR = 60
-- Where a rescued camper walks back to: the green's east side, between the flagpole and the camp office.
MissingRules.RESCUE_TO = table.freeze({ x = Sites.SPAWN.x - 8, z = Sites.SPAWN.z + 8 }) :: Point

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

-- Exit routes ----------------------------------------------------------------------------------------------------------

local SCAN = 4 -- studs between route grid cells
local LEG = 60 -- longest leg of an exit route
local SAMPLE = 0.5 -- studs between dry-ground samples along a leg
local SHORE_CLEAR = 1 -- a leg keeps this far off the water but at its ends

local function dry(x: number, z: number): boolean
	return Heightmap.water(x, z) == nil
end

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

-- The part of a walk out from (x, z) on the trails (Routes.path) towards the hideout: as long as they stay in camp.
local function trailOut(x: number, z: number, hideout: Point): { Point }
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
	return route
end

-- A walk out of camp for a camper at (x, z): along the trails (Routes.path) towards the hideout for as long as they
-- stay in camp, then off them by exitFor. Starts at (x, z), ends at the hideout.
function MissingRules.walkOut(x: number, z: number, hideout: Point): { Point }
	local route = trailOut(x, z, hideout)
	local leave = route[#route]
	for _, p in MissingRules.exitFor(leave.x, leave.z, hideout) do
		table.insert(route, p)
	end
	return route
end

export type Leg = { a: Point, b: Point }

-- Every leg off the trails that walkOut takes to the hideout from the camper stops (Routes.STOP_IDS), each once. Most
-- stops leave the trails at the same point, so this asks exitFor, which is slow, far less often than walkOut would.
function MissingRules.exits(hideout: Point): { Leg }
	local legs: { Leg } = {}
	local left: { [string]: boolean }, listed: { [string]: boolean } = {}, {}
	for _, id in Routes.STOP_IDS do
		local stop = Routes.stop(id)
		local trail = trailOut(stop.x, stop.z, hideout)
		local from = trail[#trail]
		if not left[`{from.x},{from.z}`] then
			left[`{from.x},{from.z}`] = true
			for _, to in MissingRules.exitFor(from.x, from.z, hideout) do
				local key = `{from.x},{from.z},{to.x},{to.z}`
				if not listed[key] then
					listed[key] = true
					table.insert(legs, { a = from, b = to })
				end
				from = to
			end
		end
	end
	return legs
end

export type Stage = "inside" | "outside"

-- Where a camper walking out stands: "inside" until it is outside (isOutside), when it counts as missing.
function MissingRules.stage(x: number, z: number): Stage
	return if MissingRules.isOutside(x, z) then "outside" else "inside"
end

-- Restlessness ---------------------------------------------------------------------------------------------------------

-- What sends a camper off, in place of a dice roll (camp-director#14): a value of its own from 0 to 1 that fills while
-- no counselor watches it, the faster the lower its mood (Fights.step), and empties under a watch. Full, the camper
-- slips away. The same camp state always sends the same campers off, and nothing shows it: like the walk out, it is the
-- server's alone (#7).
MissingRules.LEAVES_HAPPY = 240 -- seconds for it to fill at the highest mood
MissingRules.LEAVES_SAD = 45 -- and at the lowest; in between, the rate goes by a straight line
MissingRules.IN_BED = 0.75 -- of that rate for a camper asleep
MissingRules.CALMS = 30 -- seconds for a full one to empty under a watch

-- The restlessness after `dt` seconds. A rescued camper starts again from 0, so it stays LEAVES_SAD seconds at least.
function MissingRules.restless(restless: number, dt: number, mood: number, supervised: boolean, asleep: boolean): number
	assert(dt >= 0 and dt < math.huge, `dt must be >= 0 and finite, got {dt}`)
	local rate
	if supervised then
		rate = -1 / MissingRules.CALMS
	else
		local happy, sad = 1 / MissingRules.LEAVES_HAPPY, 1 / MissingRules.LEAVES_SAD
		rate = (sad + (happy - sad) * mood / Fights.MAX) * (if asleep then MissingRules.IN_BED else 1)
	end
	return math.clamp(restless + rate * dt, 0, 1)
end

function MissingRules.leaves(restless: number): boolean
	return restless >= 1
end

-- Why a restless camper of `mood` left, told once it is missing: "unhappy" from where the list calls it grumpy down.
function MissingRules.reason(mood: number): Reason
	return if mood < Fights.GRUMPY_BELOW then "unhappy" else "wandered"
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
