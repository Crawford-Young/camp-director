--!strict
-- Builds the mountain bowl on Workspace.Terrain from Shared.Heightmap at server start: one smooth column
-- per 4-stud voxel (the height band's material on top, rock below) and water up to WATER_LEVEL. Written
-- in chunks with Terrain:WriteVoxelChannels (resolution 4, grid-aligned regions under 4,194,304 voxels).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)

local TerrainBuilder = {}

local VOXEL = 4 -- WriteVoxelChannels' only resolution, and the Heightmap grid
local CHUNK = 30 -- columns per chunk side: 150 columns across the world make 5 x 5 chunks
local FLOOR = -8 -- bottom of every column in studs, two voxels under the lake bed
local TOPSOIL = 12 -- studs of band material at the top of a column; rock below

assert(Heightmap.GRID == VOXEL, "Heightmap.GRID must match the terrain voxel size")
assert(Heightmap.HALF_EXTENT % VOXEL == 0, "Heightmap.HALF_EXTENT must sit on the voxel grid")

local bands: { [string]: Enum.Material } = {}
local function band(height: number): Enum.Material
	local name = Heightmap.material(height)
	local material = bands[name]
	if not material then
		material = (Enum.Material :: any)[name] :: Enum.Material
		bands[name] = material
	end
	return material
end

-- Writes the columns [i0 + 1, i0 + nx] x [k0 + 1, k0 + nz], from FLOOR up to the chunk's highest point.
local function writeChunk(terrain: Terrain, heights: { { number } }, i0: number, k0: number, nx: number, nz: number)
	local top = Heightmap.WATER_LEVEL
	for i = i0 + 1, i0 + nx do
		for k = k0 + 1, k0 + nz do
			top = math.max(top, heights[i][k])
		end
	end
	local ny = math.ceil((top - FLOOR) / VOXEL)

	-- Channel arrays are indexed [x][y][z], matching the region's size in voxels.
	local solidMaterial, solidOccupancy, liquidOccupancy = table.create(nx), table.create(nx), table.create(nx)
	for i = 1, nx do
		local column = heights[i0 + i]
		local materialX, solidX, liquidX = table.create(ny), table.create(ny), table.create(ny)
		for j = 1, ny do
			local bottom = FLOOR + (j - 1) * VOXEL
			local water = math.clamp((Heightmap.WATER_LEVEL - bottom) / VOXEL, 0, 1)
			local materialY, solidY, liquidY = table.create(nz), table.create(nz), table.create(nz)
			for k = 1, nz do
				local height = column[k0 + k]
				local solid = math.clamp((height - bottom) / VOXEL, 0, 1)
				solidY[k] = solid
				-- Liquid must be 0 where a voxel is fully solid; a water-only voxel is Air with liquid.
				liquidY[k] = if solid < 1 then water else 0
				materialY[k] = if solid == 0
					then Enum.Material.Air
					elseif bottom + VOXEL > height - TOPSOIL then band(height)
					else Enum.Material.Rock
			end
			materialX[j], solidX[j], liquidX[j] = materialY, solidY, liquidY
		end
		solidMaterial[i], solidOccupancy[i], liquidOccupancy[i] = materialX, solidX, liquidX
	end

	local corner = Vector3.new(-Heightmap.HALF_EXTENT + i0 * VOXEL, FLOOR, -Heightmap.HALF_EXTENT + k0 * VOXEL)
	terrain:WriteVoxelChannels(Region3.new(corner, corner + Vector3.new(nx, ny, nz) * VOXEL), VOXEL, {
		SolidMaterial = solidMaterial,
		SolidOccupancy = solidOccupancy,
		LiquidOccupancy = liquidOccupancy,
	})
end

-- Clears the terrain and builds the whole world over x, z in [-HALF_EXTENT, HALF_EXTENT]. Yields
-- briefly between chunk rows.
function TerrainBuilder.build()
	local started = os.clock()
	local terrain = Workspace.Terrain
	terrain:Clear()

	local half = Heightmap.HALF_EXTENT
	local columns = (2 * half) // VOXEL
	-- Ground height at each column's centre, [x][z].
	local heights: { { number } } = table.create(columns)
	for i = 1, columns do
		local x = -half + (i - 0.5) * VOXEL
		local row = table.create(columns)
		for k = 1, columns do
			row[k] = Heightmap.height(x, -half + (k - 0.5) * VOXEL)
		end
		heights[i] = row
	end

	for i0 = 0, columns - 1, CHUNK do
		for k0 = 0, columns - 1, CHUNK do
			writeChunk(terrain, heights, i0, k0, math.min(CHUNK, columns - i0), math.min(CHUNK, columns - k0))
		end
		task.wait()
	end

	print(string.format("[World] terrain built in %.2f s", os.clock() - started))
end

return TerrainBuilder
