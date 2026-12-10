--!strict
-- Deterministic tree and rock scatter for the mountain: rejection-sampled, avoids water, bench and sites.

local Heightmap = require("./Heightmap")
local Sites = require("./Sites")

export type Point = { x: number, z: number, kind: "tree" | "rock", scale: number, yaw: number }

local Scatter = {}

local SITE_CLEARANCE = 20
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

function Scatter.points(seed: number, count: number): { Point }
	local points: { Point } = {}
	local next = stream(seed)
	local sites = Sites.all()
	local limit = Heightmap.HALF_EXTENT - 10
	local minRadius = Heightmap.BENCH_RADIUS + 5
	local attempts = count * ATTEMPTS_PER_POINT
	for _ = 1, attempts do
		if #points >= count then
			break
		end
		local x = (next() * 2 - 1) * limit
		local z = (next() * 2 - 1) * limit
		local roll, scale, yaw = next(), next(), next()
		local h = Heightmap.height(x, z, Heightmap.SEED)
		local ok = h > Heightmap.WATER_LEVEL + 3 and math.sqrt(x * x + z * z) >= minRadius
		if ok then
			for _, s in sites do
				if math.sqrt((x - s.x) ^ 2 + (z - s.z) ^ 2) < SITE_CLEARANCE then
					ok = false
					break
				end
			end
		end
		if ok then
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
