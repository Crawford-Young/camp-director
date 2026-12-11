--!strict
-- Deterministic tree and rock scatter: rejection-sampled over the terrain, kept dry, off every flat and path.

local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Sites = require("./Sites")

export type Point = { x: number, z: number, kind: "tree" | "rock", scale: number, yaw: number }

local Scatter = {}

local EDGE_MARGIN = 10
local FLAT_CLEARANCE = 6
local PATH_CLEARANCE = 4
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
	for _, s in Paths.SEGMENTS do
		if Paths.pointToSegment(x, z, s.a, s.b) <= s.width / 2 + PATH_CLEARANCE then
			return false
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
			table.insert(points, {
				x = x,
				z = z,
				kind = if h > ROCK_LINE or roll < LOW_ROCK_CHANCE then "rock" else "tree",
				scale = 0.8 + scale * 0.6,
				yaw = yaw * 2 * math.pi,
			})
		end
	end
	return points
end

return table.freeze(Scatter)
