--!strict
-- Builds the valley on Workspace.Terrain from Shared.Heightmap at server start: one smooth column per 4-stud
-- voxel over x in [-X_HALF, X_HALF], z in [Z_MIN, Z_MAX] (the height band's material on top, rock below), with
-- the water Heightmap.column gives (the lake, the river's pools and the creek) filling each column's air up to its surface. The walkable
-- network is painted in: a dry column Paths.raster marks takes its kind's Paths.MATERIAL as topsoil. Written in
-- chunks with Terrain:WriteVoxelChannels (resolution 4, grid-aligned regions under 4,194,304 voxels).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Paths = require(Shared:WaitForChild("Paths") :: ModuleScript)

local TerrainBuilder = {}

local VOXEL = 4 -- WriteVoxelChannels' only resolution, and the Heightmap grid
-- The engine draws solid ground half a voxel above the height its occupancy fills to (measured in Studio: a column
-- filled to y stands at y + 2; water stands where it is filled to), so solid is written this much lower.
local SOLID_RISE = VOXEL / 2
local CHUNK = 30 -- columns per chunk side: 130 x 180 columns make 5 x 6 chunks
local FLOOR = -8 -- bottom of every column in studs, three voxels under the lake bed
local TOPSOIL = 12 -- studs of band material at the top of a column; rock below

assert(Heightmap.GRID == VOXEL, "Heightmap.GRID must match the terrain voxel size")
for _, edge in { Heightmap.X_HALF, Heightmap.Z_MIN, Heightmap.Z_MAX } do
	assert(edge % VOXEL == 0, "the Heightmap's world edges must sit on the voxel grid")
end

local materials: { [string]: Enum.Material } = {}
local function material(name: string): Enum.Material
	local found = materials[name]
	if not found then
		found = (Enum.Material :: any)[name] :: Enum.Material
		materials[name] = found
	end
	return found
end

-- Writes the columns [i0 + 1, i0 + nx] x [k0 + 1, k0 + nz], from FLOOR up to the chunk's highest ground or water.
-- heights[i][k] is the ground at a column's centre; waters[i][k] its water surface, or false when it is dry;
-- topsoils[i][k] its top TOPSOIL studs' material.
local function writeChunk(
	terrain: Terrain,
	heights: { { number } },
	waters: { { number | false } },
	topsoils: { { Enum.Material } },
	i0: number,
	k0: number,
	nx: number,
	nz: number
)
	local top = FLOOR + VOXEL
	for i = i0 + 1, i0 + nx do
		for k = k0 + 1, k0 + nz do
			top = math.max(top, heights[i][k], waters[i][k] or FLOOR)
		end
	end
	local ny = math.ceil((top - FLOOR) / VOXEL)

	-- Channel arrays are indexed [x][y][z], matching the region's size in voxels.
	local solidMaterial, solidOccupancy, liquidOccupancy = table.create(nx), table.create(nx), table.create(nx)
	for i = 1, nx do
		local heightColumn, waterColumn, topsoilColumn = heights[i0 + i], waters[i0 + i], topsoils[i0 + i]
		local materialX, solidX, liquidX = table.create(ny), table.create(ny), table.create(ny)
		for j = 1, ny do
			local bottom = FLOOR + (j - 1) * VOXEL
			local materialY, solidY, liquidY = table.create(nz), table.create(nz), table.create(nz)
			for k = 1, nz do
				local height = heightColumn[k0 + k]
				local surface = waterColumn[k0 + k]
				local solid = math.clamp((height - SOLID_RISE - bottom) / VOXEL, 0, 1)
				local water = if surface then math.clamp((surface - bottom) / VOXEL, 0, 1) else 0
				solidY[k] = solid
				-- Water only fills what the ground leaves: solid + liquid never exceeds a whole voxel.
				liquidY[k] = math.min(water, 1 - solid)
				materialY[k] = if solid == 0
					then Enum.Material.Air
					elseif bottom + VOXEL > height - TOPSOIL then topsoilColumn[k0 + k]
					else Enum.Material.Rock
			end
			materialX[j], solidX[j], liquidX[j] = materialY, solidY, liquidY
		end
		solidMaterial[i], solidOccupancy[i], liquidOccupancy[i] = materialX, solidX, liquidX
	end

	local corner = Vector3.new(-Heightmap.X_HALF + i0 * VOXEL, FLOOR, Heightmap.Z_MIN + k0 * VOXEL)
	terrain:WriteVoxelChannels(Region3.new(corner, corner + Vector3.new(nx, ny, nz) * VOXEL), VOXEL, {
		SolidMaterial = solidMaterial,
		SolidOccupancy = solidOccupancy,
		LiquidOccupancy = liquidOccupancy,
	})
end

-- Clears the terrain and builds the whole valley. Yields briefly between chunk rows.
function TerrainBuilder.build()
	local started = os.clock()
	local terrain = Workspace.Terrain
	terrain:Clear()
	-- Packed dirt: the engine's default Ground is too dark to tell a footpath from the grass beside it.
	terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(196, 160, 110))

	local columnsX = (2 * Heightmap.X_HALF) // VOXEL
	local columnsZ = (Heightmap.Z_MAX - Heightmap.Z_MIN) // VOXEL
	-- The painted network, by Paths.columnKey over these same columns.
	local painted =
		Paths.raster({ size = VOXEL, xHalf = Heightmap.X_HALF, zMin = Heightmap.Z_MIN, zMax = Heightmap.Z_MAX })
	-- Ground height, water surface and topsoil at each column's centre, [x][z]: a wet column keeps its band.
	local heights: { { number } } = table.create(columnsX)
	local waters: { { number | false } } = table.create(columnsX)
	local topsoils: { { Enum.Material } } = table.create(columnsX)
	for i = 1, columnsX do
		local x = -Heightmap.X_HALF + (i - 0.5) * VOXEL
		local heightRow, waterRow, topsoilRow = table.create(columnsZ), table.create(columnsZ), table.create(columnsZ)
		for k = 1, columnsZ do
			local z = Heightmap.Z_MIN + (k - 0.5) * VOXEL
			local column = Heightmap.column(x, z)
			local height, water = column.ground, column.water
			local kind = if water then nil else painted[Paths.columnKey(i, k)]
			heightRow[k] = height
			waterRow[k] = water or false
			topsoilRow[k] = material(
				if kind then Paths.MATERIAL[kind] elseif column.bank then column.bank else Heightmap.material(height)
			)
		end
		heights[i], waters[i], topsoils[i] = heightRow, waterRow, topsoilRow
	end

	for i0 = 0, columnsX - 1, CHUNK do
		for k0 = 0, columnsZ - 1, CHUNK do
			writeChunk(
				terrain,
				heights,
				waters,
				topsoils,
				i0,
				k0,
				math.min(CHUNK, columnsX - i0),
				math.min(CHUNK, columnsZ - k0)
			)
		end
		task.wait()
	end

	print(string.format("[World] terrain built in %.2f s", os.clock() - started))
end

-- Empties the terrain inside an oriented block (headroom over a stairs flight the ground would bury).
function TerrainBuilder.clear(cframe: CFrame, size: Vector3)
	Workspace.Terrain:FillBlock(cframe, size, Enum.Material.Air)
end

return TerrainBuilder
