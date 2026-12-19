--!strict
-- Scatters the valley's trees and rocks into Workspace.Scenery: Scatter.points over the whole Heightmap world
-- (x within X_HALF, z from Z_MIN to Z_MAX, kept dry and off every pad and path), one mesh per point from
-- WorldArt.TREES / WorldArt.ROCKS, cycled by index; empty tables place nothing.
-- The ids are what Studio's generate_mesh returns, assumed to be published assets the experience's
-- creator owns, loaded with InsertService:LoadAsset (yields, may fail, and only loads assets the creator
-- owns or Roblox owns). Each id loads once; a failed load warns once and that id is skipped.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Scatter = require(Shared:WaitForChild("Scatter") :: ModuleScript)
local WorldArt = require(Shared:WaitForChild("WorldArt") :: ModuleScript)

local Scenery = {}

Scenery.COUNT = Scatter.COUNT
local SINK = 0.6 -- studs each mesh sits into the ground (times its scale), so slopes leave no gap

-- Loaded templates by id; false marks an id that failed to load.
local templates: { [number]: Model | false } = {}
local meshTemplates: { [number]: MeshPart | false } = {}

-- Cached CreateMeshPartAsync template for WorldArt.NATURE single-MeshPart trees and boulders.
local function meshTemplate(spec: WorldArt.NatureArt): MeshPart?
	local cached = meshTemplates[spec.meshId]
	if cached ~= nil then
		return cached or nil
	end
	local ok, result = pcall(function(): MeshPart
		local mp = InsertService:CreateMeshPartAsync(
			`rbxassetid://{spec.meshId}`,
			Enum.CollisionFidelity.Box,
			Enum.RenderFidelity.Automatic
		)
		mp.Anchored = true
		mp.CanCollide = true
		mp.TextureID = `rbxassetid://{spec.textureId}`
		mp.Size = Vector3.new(spec.size.x, spec.size.y, spec.size.z) * spec.scale
		return mp
	end)
	if not ok then
		warn(`[World] nature mesh {spec.meshId} did not load, skipping it: {result}`)
		meshTemplates[spec.meshId] = false
		return nil
	end
	meshTemplates[spec.meshId] = result
	return result
end

-- The asset as an anchored Model whose pivot is the bottom centre of its bounding box.
local function template(id: number): Model?
	local cached = templates[id]
	if cached ~= nil then
		return cached or nil
	end
	local ok, result = pcall(function(): Model
		local model = InsertService:LoadAsset(id) :: Model
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
			end
		end
		local box, size = model:GetBoundingBox()
		model.WorldPivot = CFrame.new(box.Position - Vector3.new(0, size.Y / 2, 0))
		return model
	end)
	if not ok then
		warn(`[World] scenery asset {id} did not load, skipping it: {result}`)
		templates[id] = false
		return nil
	end
	templates[id] = result
	return result
end

-- Places every scatter point that has a mesh and returns the Scenery folder. Yields while assets load,
-- so callers run it in its own thread.
function Scenery.scatter(): Folder
	local started = os.clock()
	local old = Workspace:FindFirstChild("Scenery")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Scenery"

	local natureTrees = WorldArt.NATURE and WorldArt.NATURE.trees or {}
	local natureRocks = WorldArt.NATURE and WorldArt.NATURE.rocks or {}

	local placed = 0
	local allPoints = Scatter.points(Heightmap.SEED, Scenery.COUNT)
	for _, p in Scatter.forestRim(Heightmap.SEED + 7, 360) do
		table.insert(allPoints, p)
	end
	for index, point in allPoints do
		local list = if point.kind == "tree" then natureTrees else natureRocks
		local mp = if #list > 0 then meshTemplate(list[(index - 1) % #list + 1]) else nil
		if mp then
			local clone = mp:Clone()
			clone.Name = if point.kind == "tree" then "Tree" else "Rock"
			local size = mp.Size * point.scale
			clone.Size = size
			local ground = Heightmap.height(point.x, point.z) - SINK * point.scale + size.Y / 2
			local lean = if point.kind == "tree"
				then CFrame.Angles(math.rad(((index * 37) % 7) - 3), 0, math.rad(((index * 53) % 7) - 3))
				else CFrame.identity
			clone.CFrame = CFrame.new(point.x, ground, point.z) * CFrame.Angles(0, point.yaw, 0) * lean
			clone.Parent = folder
			placed += 1
		else
			local ids: { number } = if point.kind == "tree" then WorldArt.TREES else WorldArt.ROCKS
			local mesh = if #ids > 0 then template(ids[(index - 1) % #ids + 1]) else nil
			if mesh then
				local clone = mesh:Clone()
				clone.Name = if point.kind == "tree" then "Tree" else "Rock"
				clone:ScaleTo(point.scale)
				local ground = Heightmap.height(point.x, point.z) - SINK * point.scale
				clone:PivotTo(CFrame.new(point.x, ground, point.z) * CFrame.Angles(0, point.yaw, 0))
				clone.Parent = folder
				placed += 1
			end
		end
	end

	folder.Parent = Workspace
	print(string.format("[World] scenery placed %d in %.2f s", placed, os.clock() - started))
	return folder
end

return Scenery
