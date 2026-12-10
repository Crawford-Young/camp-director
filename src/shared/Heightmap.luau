--!strict
-- The camp's height function: flat bench at the centre, a bowl rising to a rim, a lake towards -Z.
-- Pure and seeded (own value noise, no math.noise), so Lune tests the same terrain Studio builds.

local Heightmap = {}

Heightmap.SEED = 9
Heightmap.BENCH_HEIGHT = 20
Heightmap.BENCH_RADIUS = 70
Heightmap.WATER_LEVEL = 14
Heightmap.LAKE_BED = 3
Heightmap.LAKE_X = 40
Heightmap.LAKE_Z = -175
Heightmap.HALF_EXTENT = 300
Heightmap.GRID = 4

local LAKE_FADE = 115 -- distance from the lake centre where the lake stops shaping the ground
local LAKE_FLAT = 60 -- distance from the lake centre inside which the bed is exactly LAKE_BED

-- Integer hash of a seed and lattice cell to a value in [-1, 1].
local function lattice(ix: number, iz: number, seed: number): number
	local h = (ix * 374761393 + iz * 668265263 + seed * 1274126177) % 4294967296
	h = (bit32.bxor(h, bit32.rshift(h, 13)) * 1103515245) % 4294967296
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h / 2147483647.5 - 1
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

-- Smooth value noise in [-1, 1]; deterministic per seed.
function Heightmap.noise(x: number, z: number, seed: number): number
	local ix, iz = math.floor(x), math.floor(z)
	local fx, fz = smooth(x - ix), smooth(z - iz)
	local a = lattice(ix, iz, seed)
	local b = lattice(ix + 1, iz, seed)
	local c = lattice(ix, iz + 1, seed)
	local d = lattice(ix + 1, iz + 1, seed)
	local top = a + (b - a) * fx
	local bottom = c + (d - c) * fx
	return top + (bottom - top) * fz
end

function Heightmap.height(x: number, z: number, seed: number?): number
	local r = math.sqrt(x * x + z * z)
	local h = Heightmap.BENCH_HEIGHT
	if r > 100 then
		local t = (r - 100) / 200
		h += t * t * 150
	end
	h += Heightmap.noise(x / 80, z / 80, seed or Heightmap.SEED) * 14 * math.clamp(
		(r - Heightmap.BENCH_RADIUS) / 80,
		0,
		1
	)
	local d = math.sqrt((x - Heightmap.LAKE_X) ^ 2 + (z - Heightmap.LAKE_Z) ^ 2)
	local k = math.clamp((LAKE_FADE - d) / (LAKE_FADE - LAKE_FLAT), 0, 1)
	k = k * k * (3 - 2 * k)
	return h * (1 - k) + Heightmap.LAKE_BED * k
end

-- Enum.Material name for the ground at a given height.
function Heightmap.material(height: number): string
	if height > 135 then
		return "Snow"
	elseif height > 85 then
		return "Rock"
	elseif height > 45 then
		return "LeafyGrass"
	elseif height < 17 then
		return "Sand"
	end
	return "Grass"
end

return table.freeze(Heightmap)
