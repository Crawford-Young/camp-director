--!strict
-- Builds the valley on Workspace.Terrain from Shared.Heightmap at server start: one smooth column per 4-stud
-- voxel over x in [-X_HALF, X_HALF], z in [Z_MIN, Z_MAX] (the height band's material on top, rock below), with
-- the water Heightmap.column gives (the lake, the river's pools and the creek) filling each column's air up to its
-- surface. The walkable network and bare cliffs are painted into the topsoil (Heightmap.columns), in
-- Heightmap.PALETTE's colours. Written in chunks with Terrain:WriteVoxelChannels (resolution 4, grid-aligned regions
-- under 4,194,304 voxels). Invisible walls along the map's edge (Heightmap.edgeWalls) stop anyone walking off it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)

local TerrainBuilder = {}

local VOXEL = 4 -- WriteVoxelChannels' only resolution, and the Heightmap grid
-- The engine draws solid ground half a voxel above the height its occupancy fills to (measured in Studio: a column
-- filled to y stands at y + 2; water stands where it is filled to), so solid is written this much lower.
local SOLID_RISE = VOXEL / 2
local LEVEL_UNDER = 0.25 -- how far under a floor `level` leaves the ground, so none of it shows through
local EPS = 1e-6
local CHUNK = 30 -- columns per chunk side: 130 x 180 columns make 5 x 6 chunks
local FLOOR = -8 -- bottom of every column in studs, three voxels under the lake bed
local TOPSOIL = 12 -- studs of band material at the top of a column; rock below

assert(Heightmap.GRID == VOXEL, "Heightmap.GRID must match the terrain voxel size")
for _, edge in { Heightmap.X_HALF, Heightmap.Z_MIN, Heightmap.Z_MAX } do
	assert(edge % VOXEL == 0, "the Heightmap's world edges must sit on the voxel grid")
end

-- What was cut away, and for which building, stair or court: `refill` puts the ground back once that is gone.
type Cut = { owner: Instance, cframe: CFrame, size: Vector3 }
local cuts: { Cut } = {}
local written: Heightmap.Columns? = nil -- the valley as `build` wrote it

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
-- topsoils[i][k] its top TOPSOIL studs' material name.
local function writeChunk(
	terrain: Terrain,
	heights: { { number } },
	waters: { { number | false } },
	topsoils: { { string } },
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
					elseif bottom + VOXEL > height - TOPSOIL then material(topsoilColumn[k0 + k])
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

local function buildEdge()
	local old = Workspace:FindFirstChild("WorldEdge")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "WorldEdge"
	for _, w in Heightmap.edgeWalls() do
		local part = Instance.new("Part")
		part.Name = "EdgeWall"
		part.Anchored = true
		part.Transparency = 1
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Size = Vector3.new(w.sx, w.sy, w.sz)
		part.Position = Vector3.new(w.x, w.y, w.z)
		part.Parent = folder
	end
	folder.Parent = Workspace
end

-- Clears the terrain and builds the whole valley. Yields briefly between chunk rows.
function TerrainBuilder.build()
	local started = os.clock()
	local terrain = Workspace.Terrain
	terrain:Clear()
	table.clear(cuts)
	for name, colour in Heightmap.PALETTE do
		terrain:SetMaterialColor(material(name), Color3.fromRGB(colour[1], colour[2], colour[3]))
	end
	terrain.WaterColor = Color3.fromRGB(36, 132, 168)
	terrain.WaterTransparency = 0.32
	terrain.WaterWaveSize = 0.06
	terrain.WaterWaveSpeed = 7
	terrain.WaterReflectance = 0.55
	buildEdge()

	local columns = Heightmap.columns()
	written = columns
	local heights, waters, topsoils = columns.heights, columns.waters, columns.topsoils
	local columnsX, columnsZ = #heights, #heights[1]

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

-- Empties the terrain inside an oriented block (headroom over a stairs flight the ground would bury), for as long as
-- `owner` stands in the world.
function TerrainBuilder.clear(owner: Instance, cframe: CFrame, size: Vector3)
	table.insert(cuts, { owner = owner, cframe = cframe, size = size })
	Workspace.Terrain:FillBlock(cframe, size, Enum.Material.Air)
end

-- The columns a cut can have touched, and one more all round: i0, i1, k0, k1, writeChunk's columns i0 + 1 to i1.
local function reach(cut: Cut): (number, number, number, number)
	local at, size = cut.cframe, cut.size
	local x, y, z = at.XVector * size.X, at.YVector * size.Y, at.ZVector * size.Z
	local hx = (math.abs(x.X) + math.abs(y.X) + math.abs(z.X)) / 2
	local hz = (math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z)) / 2
	local west, north = at.Position.X + Heightmap.X_HALF, at.Position.Z - Heightmap.Z_MIN
	return math.floor((west - hx) / VOXEL) - 1,
		math.ceil((west + hx) / VOXEL) + 1,
		math.floor((north - hz) / VOXEL) - 1,
		math.ceil((north + hz) / VOXEL) + 1
end

-- Whether (x, z) is over a cut's reach.
local function over(cut: Cut, x: number, z: number): boolean
	local i0, i1, k0, k1 = reach(cut)
	local i, k = (x + Heightmap.X_HALF) / VOXEL, (z - Heightmap.Z_MIN) / VOXEL
	return i >= i0 and i <= i1 and k >= k0 and k <= k1
end

-- Puts back the ground cut for whatever no longer stands in the world, and cuts it again for what still does. Returns
-- whether the ground may have come back over a point.
function TerrainBuilder.refill(): (number, number) -> boolean
	local columns = assert(written, "the terrain isn't built")
	local kept: { Cut }, lost: { Cut } = {}, {}
	local gone: { [Instance]: { number } } = {} -- one patch each
	for _, cut in cuts do
		if cut.owner:IsDescendantOf(Workspace) then
			table.insert(kept, cut)
		else
			table.insert(lost, cut)
			local i0, i1, k0, k1 = reach(cut)
			local patch = gone[cut.owner] or { i0, i1, k0, k1 }
			gone[cut.owner] = {
				math.max(0, math.min(patch[1], i0)),
				math.min(#columns.heights, math.max(patch[2], i1)),
				math.max(0, math.min(patch[3], k0)),
				math.min(#columns.heights[1], math.max(patch[4], k1)),
			}
		end
	end
	cuts = kept
	local terrain = Workspace.Terrain
	for _, p in gone do
		local nx, nz = p[2] - p[1], p[4] - p[3]
		writeChunk(terrain, columns.heights, columns.waters, columns.topsoils, p[1], p[3], nx, nz)
	end
	for _, cut in kept do
		local i0, i1, k0, k1 = reach(cut)
		for _, p in gone do
			if i0 < p[2] and i1 > p[1] and k0 < p[4] and k1 > p[3] then
				terrain:FillBlock(cut.cframe, cut.size, Enum.Material.Air)
				break
			end
		end
	end
	return function(x, z)
		for _, cut in kept do
			if over(cut, x, z) then
				return false
			end
		end
		for _, cut in lost do
			if over(cut, x, z) then
				return true
			end
		end
		return false
	end
end

-- Cuts the ground over the level rectangle `sx` by `sz` about (cx, cz) to a hair under `top`, where it stands higher:
-- whole columns, every one the ground over it is drawn between, `height` studs up, for as long as `owner` stands.
function TerrainBuilder.level(
	owner: Instance,
	cx: number,
	cz: number,
	sx: number,
	sz: number,
	top: number,
	height: number
)
	local half = VOXEL / 2
	local function first(low: number): number
		return VOXEL * math.floor((low - half) / VOXEL) + half
	end
	local bottom = top - SOLID_RISE - LEVEL_UNDER
	for x = first(cx - sx / 2), cx + sx / 2 + VOXEL - EPS, VOXEL do
		for z = first(cz - sz / 2), cz + sz / 2 + VOXEL - EPS, VOXEL do
			if Heightmap.height(x, z) > top then
				local size = Vector3.new(VOXEL, height, VOXEL)
				TerrainBuilder.clear(owner, CFrame.new(x, bottom + height / 2, z), size)
			end
		end
	end
end

return TerrainBuilder
