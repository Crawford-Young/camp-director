--!strict
-- Deterministic tree and rock scatter: rejection-sampled over the terrain, kept dry, off every flat and path, and
-- clear of everything built: site pads, waterfront parts, props and door stubs.

local Boundary = require("./Boundary")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Props = require("./Props")
local Sites = require("./Sites")
local Waterfront = require("./Waterfront")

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

-- Everything built, as centre and half sizes: every site's pad, every waterfront part and every prop.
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

local function clear(x: number, z: number, flats: { Sites.Site }): boolean
	if Heightmap.water(x, z) ~= nil then
		return false
	end
	for _, s in flats do
		local hx, hz = Sites.halves(s)
		if math.abs(x - s.x) < hx + FLAT_CLEARANCE and math.abs(z - s.z) < hz + FLAT_CLEARANCE then
			return false
		end
	end
	for _, b in built do
		if math.abs(x - b.x) < b.hx + BUILT_CLEARANCE and math.abs(z - b.z) < b.hz + BUILT_CLEARANCE then
			return false
		end
	end
	for _, list in { Paths.SEGMENTS, Paths.BUILT } do
		for _, s in list do
			if Paths.pointToSegment(x, z, s.a, s.b) <= s.width / 2 + PATH_CLEARANCE then
				return false
			end
		end
	end
	return true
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
		if clear(x, z, flats) then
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
		if not Boundary.inside(x, z) and clear(x, z, flats) then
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
