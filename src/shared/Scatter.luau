--!strict
-- Deterministic tree and rock scatter: rejection-sampled over the terrain, kept dry, off every flat and path, and
-- clear of everything built: site pads, waterfront parts, props and door stubs. And the boulders lining the river.

local Boundary = require("./Boundary")
local Entrance = require("./Entrance")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Props = require("./Props")
local Sites = require("./Sites")
local Waterfront = require("./Waterfront")
local WorldArt = require("./WorldArt")

export type Point = { x: number, z: number, kind: "tree" | "rock", scale: number, yaw: number }

local Scatter = {}

Scatter.COUNT = 300 -- the trees and rocks Scenery places

local EDGE_MARGIN = 10
local FLAT_CLEARANCE = 6
local PATH_CLEARANCE = 4
local BUILT_CLEARANCE = 4 -- off every site pad, waterfront part and prop
local ROCK_LINE = 85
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
-- would swallow it.
local function footing(x: number, z: number, radius: number, tall: number): number?
	local lowest, highest, wettest = math.huge, -math.huge, -math.huge
	local reach = radius + Heightmap.GRID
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

local boulders: { Boulder } = {}

local function fits(x: number, z: number, radius: number): boolean
	for _, b in boulders do
		if math.sqrt((x - b.x) ^ 2 + (z - b.z) ^ 2) <= radius + b.radius then
			return false
		end
	end
	for _, f in Heightmap.FALLS do
		for n = 0, 8 do
			local fx, _, fz = Heightmap.fallPoint(f, n / 8)
			if math.sqrt((x - fx) ^ 2 + (z - fz) ^ 2) <= f.width / 2 + 1 then
				return false
			end
		end
	end
	return true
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
					local y = footing(x, z, radius, size.y)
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

function Scatter.points(seed: number, count: number): { Point }
	local points: { Point } = {}
	local next = stream(seed)
	local flats = Sites.flats()
	local xLimit = Heightmap.X_HALF - EDGE_MARGIN
	local zMin, zMax = Heightmap.Z_MIN + EDGE_MARGIN, Heightmap.Z_MAX - EDGE_MARGIN
	for _ = 1, count * ATTEMPTS_PER_POINT do
		if #points >= count then
			break
		end
		local x = (next() * 2 - 1) * xLimit
		local z = zMin + next() * (zMax - zMin)
		local roll, scale, yaw = next(), next(), next()
		if clear(x, z, flats, 0) then
			local h = Heightmap.height(x, z, Heightmap.SEED)
			if h <= 130 then
				table.insert(points, {
					x = x,
					z = z,
					kind = if h > ROCK_LINE or roll < LOW_ROCK_CHANCE then "rock" else "tree",
					scale = 0.8 + scale * 0.6,
					yaw = yaw * 2 * math.pi,
				})
			end
		end
	end
	return points
end

-- Lush alpine pine forest rim strictly outside the boundary fence below snow line, framing the valley ridges.
function Scatter.forestRim(seed: number, count: number): { Point }
	local points: { Point } = {}
	local next = stream(seed)
	local flats = Sites.flats()
	local xLimit = Heightmap.X_HALF - EDGE_MARGIN
	local zMin, zMax = Heightmap.Z_MIN + EDGE_MARGIN, Heightmap.Z_MAX - EDGE_MARGIN
	for _ = 1, count * ATTEMPTS_PER_POINT do
		if #points >= count then
			break
		end
		local x = (next() * 2 - 1) * xLimit
		local z = zMin + next() * (zMax - zMin)
		local scale, yaw = next(), next()
		if not Boundary.inside(x, z) and clear(x, z, flats, 0) then
			local h = Heightmap.height(x, z, Heightmap.SEED)
			if h > 18 and h < 128 then
				table.insert(points, {
					x = x,
					z = z,
					kind = "tree",
					scale = 0.9 + scale * 0.9,
					yaw = yaw * 2 * math.pi,
				})
			end
		end
	end
	return points
end

return table.freeze(Scatter)
