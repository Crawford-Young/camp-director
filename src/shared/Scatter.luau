--!strict
-- Deterministic tree and rock scatter, the pines round the valley's rim and the boulders lining the river:
-- rejection-sampled over the terrain, kept dry, off every flat and path, clear of everything built (site pads,
-- waterfront parts, props, door stubs and the entrance) and off the landmarks and the ways out to them.

local Boundary = require("./Boundary")
local Decor = require("./Decor")
local Entrance = require("./Entrance")
local Heightmap = require("./Heightmap")
local MissingRules = require("./MissingRules")
local Paths = require("./Paths")
local Props = require("./Props")
local Scale = require("./Scale")
local Sites = require("./Sites")
local Waterfront = require("./Waterfront")
local WorldArt = require("./WorldArt")

export type Kind = "tree" | "rock"
export type Point = {
	x: number,
	z: number,
	y: number, -- its foot, under the ground all round what is solid of it
	kind: Kind,
	mesh: number, -- which of WorldArt.NATURE's trees or rocks
	scale: number, -- times the mesh's own scale
	yaw: number,
	height: number,
	reach: number, -- its branches or its rock, out from the middle
	solid: number, -- its trunk (WorldArt.TRUNK) or its rock, out from the middle
}

local Scatter = {}

Scatter.COUNT = 300 -- the trees and rocks over the whole valley
Scatter.RIM_COUNT = 360 -- the pines outside the fence

local EDGE_MARGIN = 10
local FLAT_CLEARANCE = 6
local PATH_CLEARANCE = 4
local BUILT_CLEARANCE = 4 -- off every site pad, waterfront part and prop
local FENCE_CLEARANCE = 1
local CAMPER_ROOM = 2 -- either side of someone walking to a landmark, about 4 wide with arms
local TRUNKS_APART = 1
local PASSAGE = 6 -- studs of open ground round a trunk or rock that stands where players walk
local OUT_OF_JUMP = 8 -- a player jumps 7.2
local SINK = 0.6 -- a foot goes this much further under its lowest ground, so a lean leaves no gap
local ROCK_LINE = 85 -- only rocks grow above this
local ROCK_TOP = 130 -- and nothing above this: the peaks stay clean
local RIM_BOTTOM, RIM_TOP = 18, 128 -- the rim's pines, off the valley floor and under the snow
local LOW_ROCK_CHANCE = 0.12
local ATTEMPTS_PER_POINT = 20

-- Park-Miller LCG; returns a closure yielding floats in [0, 1).
local function stream(seed: number): () -> number
	local state = (math.floor(math.abs(seed)) * 2654435761 + 12345) % 2147483647
	if state == 0 then
		state = 1
	end
	return function()
		state = (state * 48271) % 2147483647
		return (state - 1) / 2147483646
	end
end

-- Everything built, as centre and half sizes: every site's pad, every waterfront part, every prop and the entrance.
type Rect = { x: number, z: number, hx: number, hz: number }
local built: { Rect } = {}
for _, site in Sites.all() do
	local hx, hz = Sites.halves(site)
	table.insert(built, { x = site.x, z = site.z, hx = hx, hz = hz })
end
for _, q in Waterfront.PARTS do
	table.insert(built, { x = q.cx, z = q.cz, hx = q.sx / 2, hz = q.sz / 2 })
end
for _, p in Props.all() do
	local hx, hz = Props.halves(p)
	table.insert(built, { x = p.x, z = p.z, hx = hx, hz = hz })
end
for _, r in Entrance.footprints() do
	table.insert(built, r)
end

-- Whether something reaching `reach` studs round (x, z) stands dry and clear of everything.
local function clear(x: number, z: number, flats: { Sites.Site }, reach: number): boolean
	if Heightmap.water(x, z) ~= nil then
		return false
	end
	for _, s in flats do
		local hx, hz = Sites.halves(s)
		if math.abs(x - s.x) < hx + FLAT_CLEARANCE + reach and math.abs(z - s.z) < hz + FLAT_CLEARANCE + reach then
			return false
		end
	end
	for _, b in built do
		if
			math.abs(x - b.x) < b.hx + BUILT_CLEARANCE + reach
			and math.abs(z - b.z) < b.hz + BUILT_CLEARANCE + reach
		then
			return false
		end
	end
	for _, list in { Paths.SEGMENTS, Paths.BUILT } do
		for _, s in list do
			if Paths.pointToSegment(x, z, s.a, s.b) <= s.width / 2 + PATH_CLEARANCE + reach then
				return false
			end
		end
	end
	return true
end

-- A boulder on the river's bank: its middle, its foot's height, the circle it covers, its size and turn.
export type Boulder = {
	x: number,
	z: number,
	y: number,
	radius: number,
	size: { x: number, y: number, z: number },
	yaw: number,
}

local BOULDER_SEED = 7
local BOULDER_STEP = 10 -- studs down the river between tries, on both banks
local BOULDER_SCALE, BOULDER_VARIES = 1.3, 0.7
local BOULDER_OUT = { 5, 7, 9, 11, 13 } -- studs past the river's bed, nearest first
local BOULDER_SINK = 0.3 -- its foot goes this far under the lowest ground it covers
local OVER_WATER, OVER_GROUND = 1, 1 -- how far its top must show

-- The height a boulder's foot stands at on the ground as drawn, or nil where it would reach into the water or the slope
-- would swallow it. `rim` measures its edge too, which the grid falls short of: it matters on a river bank.
local function footing(x: number, z: number, radius: number, tall: number, rim: boolean?): number?
	local lowest, highest, wettest = math.huge, -math.huge, -math.huge
	local reach = radius + Heightmap.GRID
	for k = 1, if rim then 48 else 0 do
		local a = k * math.pi / 24
		local px, pz = x + radius * math.cos(a), z + radius * math.sin(a)
		if Heightmap.water(px, pz) then
			return nil
		end
		local ground = Heightmap.drawn(px, pz)
		lowest, highest = math.min(lowest, ground), math.max(highest, ground)
	end
	for dx = -reach, reach do
		for dz = -reach, reach do
			local away = math.sqrt(dx * dx + dz * dz)
			if away <= radius then
				if Heightmap.water(x + dx, z + dz) then
					return nil
				end
				local ground = Heightmap.drawn(x + dx, z + dz)
				lowest, highest = math.min(lowest, ground), math.max(highest, ground)
			end
			if away <= reach then
				wettest = math.max(wettest, Heightmap.water(x + dx, z + dz) or -math.huge)
			end
		end
	end
	local foot = lowest - BOULDER_SINK
	local top = foot + tall
	return if top >= wettest + OVER_WATER and top >= highest + OVER_GROUND then foot else nil
end

-- Whether something reaching `reach` round (x, z) gets into a waterfall.
local function overFall(x: number, z: number, reach: number): boolean
	for _, f in Heightmap.FALLS do
		for n = 0, 8 do
			local fx, _, fz = Heightmap.fallPoint(f, n / 8)
			if math.sqrt((x - fx) ^ 2 + (z - fz) ^ 2) <= f.width / 2 + reach then
				return true
			end
		end
	end
	return false
end

local boulders: { Boulder } = {}

local function fits(x: number, z: number, radius: number): boolean
	for _, b in boulders do
		if math.sqrt((x - b.x) ^ 2 + (z - b.z) ^ 2) <= radius + b.radius then
			return false
		end
	end
	return not overFall(x, z, radius)
end

do
	local next = stream(BOULDER_SEED)
	local flats = Sites.flats()
	local art = WorldArt.RIVER_BOULDER.size
	local samples = Heightmap.inflowSamples(BOULDER_STEP)
	for i = 1, #samples - 1 do
		local a, b = samples[i], samples[i + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local run = math.sqrt(dx * dx + dz * dz)
		for _, side in { -1, 1 } do
			local scale, yaw = BOULDER_SCALE + next() * BOULDER_VARIES, next() * 2 * math.pi
			local size = { x = art.x * scale, y = art.y * scale, z = art.z * scale }
			local radius = math.max(size.x, size.z) / 2
			for _, out in BOULDER_OUT do
				local off = side * (a.half + out) / run
				local x, z = a.x - dz * off, a.z + dx * off
				if clear(x, z, flats, radius) and fits(x, z, radius) then
					local y = footing(x, z, radius, size.y, true)
					if y then
						table.insert(boulders, { x = x, z = z, y = y, radius = radius, size = size, yaw = yaw })
						break
					end
				end
			end
		end
	end
	for _, b in boulders do
		table.insert(built, { x = b.x, z = b.z, hx = b.radius, hz = b.radius })
	end
end

function Scatter.riverBoulders(): { Boulder }
	return boulders
end

local flats = Sites.flats()

-- The lamps, signs, maps and bells, by the circle each covers. The boulders above don't look at them.
type Circle = { x: number, z: number, radius: number }
local decor: { Circle } = {}
for _, e in Decor.ALL do
	local art = WorldArt.PROPS[e.kind]
	table.insert(decor, { x = e.x, z = e.z, radius = math.max(art.size.x, art.size.z) / 2 * art.scale })
end

-- The landmarks, and the legs that lead to them off the trails. Not the hideouts: HidingSpots picks those from among
-- these trees. Worked out on first use.
type Kept = { spots: { Sites.Point }, legs: { MissingRules.Leg } }
local keptClear: Kept? = nil
local function kept(): Kept
	if keptClear then
		return keptClear
	end
	local result: Kept = { spots = {}, legs = {} }
	for _, l in Sites.LANDMARKS do
		local spot = { x = l.x, z = l.z }
		table.insert(result.spots, spot)
		for _, leg in MissingRules.exits(spot) do
			table.insert(result.legs, leg)
		end
	end
	keptClear = result
	return result
end

local function within(x: number, z: number, p: { x: number, z: number }, distance: number): boolean
	return (x - p.x) ^ 2 + (z - p.z) ^ 2 < distance * distance
end

local function walkable(x: number, z: number): boolean
	local east = Heightmap.height(x + 2, z) - Heightmap.height(x - 2, z)
	local south = Heightmap.height(x, z + 2) - Heightmap.height(x, z - 2)
	return Heightmap.water(x, z) == nil and math.max(math.abs(east), math.abs(south)) / 4 <= Scale.WALK_GRADE_MAX
end

-- Whether it would stand in a narrow way over ground a player can walk, with a slope or water close by: one trunk
-- there can cut a whole hillside off from camp. On the slopes themselves nobody walks, so there it may stand.
local function narrows(x: number, z: number, solid: number): boolean
	if not walkable(x, z) then
		return false
	end
	for k = 0, 7 do
		local a = k * math.pi / 4
		if not walkable(x + (solid + PASSAGE) * math.cos(a), z + (solid + PASSAGE) * math.sin(a)) then
			return true
		end
	end
	return false
end

-- Whether branches (or a rock) reaching `reach` round (x, z), solid out to `solid`, leave everything free: the branches
-- end at a path's edge and stay out of what is built, off the waterfalls and off the landmarks; what is solid
-- stands dry, off the fence, off every walk out to a landmark, out of the narrow ways and off `among`.
local function roomFor(x: number, z: number, reach: number, solid: number, among: { { Point } }): boolean
	if not clear(x, z, flats, math.max(reach - PATH_CLEARANCE, 0)) then
		return false
	end
	for _, d in decor do
		if within(x, z, d, d.radius + reach) then
			return false
		end
	end
	for _, list in among do
		for _, p in list do
			if within(x, z, p, p.solid + solid + TRUNKS_APART) then
				return false
			end
		end
	end
	for i, a in Boundary.POLYGON do
		if Paths.pointToSegment(x, z, a, Boundary.POLYGON[i % #Boundary.POLYGON + 1]) < solid + FENCE_CLEARANCE then
			return false
		end
	end
	for k = 0, 15 do
		local a = k * math.pi / 8
		if Heightmap.water(x + solid * math.cos(a), z + solid * math.sin(a)) ~= nil then
			return false
		end
	end
	if overFall(x, z, reach) then
		return false
	end
	for _, spot in kept().spots do
		if within(x, z, spot, reach + CAMPER_ROOM) then
			return false
		end
	end
	for _, leg in kept().legs do
		if Paths.pointToSegment(x, z, leg.a, leg.b) < solid + CAMPER_ROOM then
			return false
		end
	end
	return not narrows(x, z, solid)
end

-- The lowest ground under a trunk, or nil where the slope would leave its top within a jump of the uphill side.
local function rooting(x: number, z: number, radius: number, tall: number): number?
	local lowest = Heightmap.height(x, z)
	local highest = lowest
	for k = 0, 15 do
		local a = k * math.pi / 8
		local ground = Heightmap.height(x + radius * math.cos(a), z + radius * math.sin(a))
		lowest, highest = math.min(lowest, ground), math.max(highest, ground)
	end
	return if lowest - SINK + tall >= highest + OUT_OF_JUMP then lowest else nil
end

-- The tree or rock of this size at (x, z), or nil where it has no room.
local function grown(
	x: number,
	z: number,
	kind: Kind,
	mesh: number,
	scale: number,
	yaw: number,
	among: { { Point } }
): Point?
	local art = (if kind == "tree" then WorldArt.NATURE.trees else WorldArt.NATURE.rocks)[mesh]
	local k = art.scale * scale
	local wide = math.max(art.size.x, art.size.z) * k
	local height = art.size.y * k
	-- Trees are round; a rock fills its box out to the corners.
	local reach = if kind == "tree" then wide / 2 else math.sqrt(art.size.x ^ 2 + art.size.z ^ 2) / 2 * k
	local solid = if kind == "tree" then wide * WorldArt.TRUNK.radius else reach
	if not roomFor(x, z, reach, solid, among) then
		return nil
	end
	local foot = if kind == "tree"
		then rooting(x, z, solid, height * WorldArt.TRUNK.height)
		else footing(x, z, wide / 2, height - SINK)
	if foot == nil then
		return nil
	end
	return table.freeze({
		x = x,
		z = z,
		y = foot - SINK,
		kind = kind,
		mesh = mesh,
		scale = scale,
		yaw = yaw,
		height = height,
		reach = reach,
		solid = solid,
	})
end

-- The mesh for the next of `list`: a kind's meshes take turns.
local function turn(list: { Point }, kind: Kind): number
	return #list % #(if kind == "tree" then WorldArt.NATURE.trees else WorldArt.NATURE.rocks) + 1
end

function Scatter.points(seed: number, count: number): { Point }
	local points: { Point } = {}
	local next = stream(seed)
	local xLimit = Heightmap.X_HALF - EDGE_MARGIN
	local zMin, zMax = Heightmap.Z_MIN + EDGE_MARGIN, Heightmap.Z_MAX - EDGE_MARGIN
	for _ = 1, count * ATTEMPTS_PER_POINT do
		if #points >= count then
			break
		end
		local x = (next() * 2 - 1) * xLimit
		local z = zMin + next() * (zMax - zMin)
		local roll, scale, yaw = next(), next(), next()
		local h = Heightmap.height(x, z)
		if h <= ROCK_TOP then
			local kind: Kind = if h > ROCK_LINE or roll < LOW_ROCK_CHANCE then "rock" else "tree"
			local point = grown(x, z, kind, turn(points, kind), 0.8 + scale * 0.6, yaw * 2 * math.pi, { points })
			if point then
				table.insert(points, point)
			end
		end
	end
	return points
end

-- The pines outside the fence and below the snow that frame the valley, clear of `others`.
function Scatter.forestRim(seed: number, count: number, others: { Point }?): { Point }
	local points: { Point } = {}
	local among = { points, others or {} }
	local next = stream(seed)
	local xLimit = Heightmap.X_HALF - EDGE_MARGIN
	local zMin, zMax = Heightmap.Z_MIN + EDGE_MARGIN, Heightmap.Z_MAX - EDGE_MARGIN
	for _ = 1, count * ATTEMPTS_PER_POINT do
		if #points >= count then
			break
		end
		local x = (next() * 2 - 1) * xLimit
		local z = zMin + next() * (zMax - zMin)
		local scale, yaw = next(), next()
		if not Boundary.inside(x, z) then
			local h = Heightmap.height(x, z)
			if h > RIM_BOTTOM and h < RIM_TOP then
				local point = grown(x, z, "tree", turn(points, "tree"), 0.9 + scale * 0.9, yaw * 2 * math.pi, among)
				if point then
					table.insert(points, point)
				end
			end
		end
	end
	return points
end

local placed: { Point }? = nil

-- Every tree and rock Scenery stands: the scatter, then the rim. Kept.
function Scatter.placed(): { Point }
	local all = placed
	if all == nil then
		all = Scatter.points(Heightmap.SEED, Scatter.COUNT)
		for _, p in Scatter.forestRim(Heightmap.SEED + 7, Scatter.RIM_COUNT, all) do
			table.insert(all, p)
		end
		table.freeze(all)
		placed = all
	end
	return all
end

return table.freeze(Scatter)
