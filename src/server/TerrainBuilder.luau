--!strict
-- Builds the valley on Workspace.Terrain from Shared.Heightmap at server start: one smooth column per 4-stud
-- voxel over x in [-X_HALF, X_HALF], z in [Z_MIN, Z_MAX] (the height band's material on top, rock below), with
-- water from Heightmap.water (the lake and the creek) filling each column's air up to its surface. The walkable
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
	-- Alpine mountain palette replacing Roblox's muddy defaults (rich pines/grass, earthy dirt, crisp granite, clear turquoise water).
	terrain:SetMaterialColor(Enum.Material.Grass, Color3.fromRGB(92, 148, 66))
	terrain:SetMaterialColor(Enum.Material.LeafyGrass, Color3.fromRGB(68, 114, 52))
	terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(142, 108, 72))
	terrain:SetMaterialColor(Enum.Material.Sand, Color3.fromRGB(216, 194, 150))
	terrain:SetMaterialColor(Enum.Material.Rock, Color3.fromRGB(118, 116, 112))
	terrain:SetMaterialColor(Enum.Material.Slate, Color3.fromRGB(88, 92, 98))
	terrain:SetMaterialColor(Enum.Material.Cobblestone, Color3.fromRGB(138, 130, 116))
	terrain:SetMaterialColor(Enum.Material.Asphalt, Color3.fromRGB(68, 72, 78))
	terrain:SetMaterialColor(Enum.Material.Snow, Color3.fromRGB(234, 240, 248))
	terrain.WaterColor = Color3.fromRGB(36, 132, 168)
	terrain.WaterTransparency = 0.32
	terrain.WaterWaveSize = 0.06
	terrain.WaterWaveSpeed = 7
	terrain.WaterReflectance = 0.55

	local columnsX = (2 * Heightmap.X_HALF) // VOXEL
	local columnsZ = (Heightmap.Z_MAX - Heightmap.Z_MIN) // VOXEL
	-- The painted network, by Paths.columnKey over these same columns.
	local painted =
		Paths.raster({ size = VOXEL, xHalf = Heightmap.X_HALF, zMin = Heightmap.Z_MIN, zMax = Heightmap.Z_MAX })
	-- Ground height, water surface and topsoil at each column's centre, [x][z]: a wet column keeps its band.
	local heights: { { number } } = table.create(columnsX)
	local waters: { { number | false } } = table.create(columnsX)
	local topsoils: { { Enum.Material } } = table.create(columnsX)
	local isPainted: { { boolean } } = table.create(columnsX)
	for i = 1, columnsX do
		local x = -Heightmap.X_HALF + (i - 0.5) * VOXEL
		local heightRow, waterRow, topsoilRow = table.create(columnsZ), table.create(columnsZ), table.create(columnsZ)
		local paintedRow = table.create(columnsZ)
		for k = 1, columnsZ do
			local z = Heightmap.Z_MIN + (k - 0.5) * VOXEL
			local height, water = Heightmap.height(x, z), Heightmap.water(x, z)
			local kind = if water then nil else painted[Paths.columnKey(i, k)]
			local bank = if kind then nil else Heightmap.inflowBank(x, z)
			heightRow[k] = height
			-- Flat pools get real Terrain water; short steep cascade drops stay dry rock under CampBuilder's Beams.
			waterRow[k] = if water and not Heightmap.isCascade(x, z) then water else false
			topsoilRow[k] =
				material(if kind then Paths.MATERIAL[kind] elseif bank then bank else Heightmap.material(height))
			paintedRow[k] = kind ~= nil
		end
		heights[i], waters[i], topsoils[i], isPainted[i] = heightRow, waterRow, topsoilRow, paintedRow
	end

	-- Paint steep mountain cliffs as exposed alpine granite instead of stretched green grass.
	for i = 2, columnsX - 1 do
		for k = 2, columnsZ - 1 do
			if not isPainted[i][k] then
				local h = heights[i][k]
				if h <= 135 then
					local sx = math.abs(heights[i + 1][k] - heights[i - 1][k]) / (2 * VOXEL)
					local sz = math.abs(heights[i][k + 1] - heights[i][k - 1]) / (2 * VOXEL)
					if math.max(sx, sz) > 0.72 then
						topsoils[i][k] = if h > 80 then Enum.Material.Slate else Enum.Material.Rock
					end
				end
			end
		end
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
