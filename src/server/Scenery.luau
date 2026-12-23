--!strict
-- Stands the valley's trees and rocks (Scatter.placed: the scatter over the whole valley and the pines round its rim)
-- in Workspace.Scenery. Each is one of WorldArt.NATURE's meshes, made once with CreateMeshPartAsync and cloned; when
-- one fails to load, a published WorldArt.TREES / ROCKS asset stands in, scaled to stay inside the same box, and when
-- that fails too nothing stands there. Of a tree only the trunk is solid, an unseen post the size WorldArt.TRUNK says,
-- whichever mesh it carries; rocks are solid as drawn.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Art = require(script.Parent:WaitForChild("Art") :: ModuleScript)
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Scatter = require(Shared:WaitForChild("Scatter") :: ModuleScript)
local WorldArt = require(Shared:WaitForChild("WorldArt") :: ModuleScript)

local Scenery = {}

local LEAN = 3 -- degrees a tree tips at most, each way

-- Made meshes by id; false marks one that failed to load.
local templates: { [number]: MeshPart | false } = {}

-- Nothing walks into it, clicks it or bumps it: the trunk does that.
local function hollow(part: BasePart)
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
end

-- The mesh at its own size, made on first use (yields). Nil when it failed.
local function template(art: WorldArt.MeshArt, kind: Scatter.Kind): MeshPart?
	local cached = templates[art.meshId]
	if cached ~= nil then
		return cached or nil
	end
	local ok, result = pcall(function(): MeshPart
		return InsertService:CreateMeshPartAsync(
			`rbxassetid://{art.meshId}`,
			if kind == "rock" then Enum.CollisionFidelity.Hull else Enum.CollisionFidelity.Box,
			Enum.RenderFidelity.Automatic
		)
	end)
	if not ok then
		warn(`[World] scenery mesh {art.meshId} did not load, standing an older one in: {result}`)
		templates[art.meshId] = false
		return nil
	end
	result.Anchored = true
	result.TextureID = `rbxassetid://{art.textureId}`
	if kind == "tree" then
		hollow(result)
	end
	templates[art.meshId] = result
	return result
end

-- The point's mesh with its bottom centre at `base`, or nil when it failed to load.
local function drawn(point: Scatter.Point, base: CFrame): Instance?
	local art = (if point.kind == "tree" then WorldArt.NATURE.trees else WorldArt.NATURE.rocks)[point.mesh]
	local made = template(art, point.kind)
	if made == nil then
		return nil
	end
	local part = made:Clone()
	part.Size = Vector3.new(art.size.x, art.size.y, art.size.z) * art.scale * point.scale
	part.CFrame = base * CFrame.new(0, part.Size.Y / 2, 0)
	return part
end

-- The published asset that stands in for it, no taller or wider than the point's own mesh.
local function standIn(point: Scatter.Point, base: CFrame): Instance?
	local ids: { number } = if point.kind == "tree" then WorldArt.TREES else WorldArt.ROCKS
	local asset = if #ids > 0 then Art.template(ids[(point.mesh - 1) % #ids + 1]) else nil
	if asset == nil then
		return nil
	end
	local size = asset.size
	local wide = if point.kind == "tree" then math.max(size.X, size.Z) else math.sqrt(size.X ^ 2 + size.Z ^ 2)
	local model = asset.model:Clone()
	model:ScaleTo(math.min(point.height / size.Y, 2 * point.reach / wide))
	model:PivotTo(base)
	if point.kind == "tree" then
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				hollow(descendant)
			end
		end
	end
	return model
end

local function trunk(point: Scatter.Point, base: CFrame): Part
	local height = point.height * WorldArt.TRUNK.height
	local part = Instance.new("Part")
	part.Name = "Trunk"
	part.Shape = Enum.PartType.Cylinder
	-- A cylinder lies along its X.
	part.Size = Vector3.new(height, 2 * point.solid, 2 * point.solid)
	part.CFrame = base * CFrame.new(0, height / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
	part.Anchored = true
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	return part
end

-- Stands every tree and rock that has a mesh and returns the Scenery folder. Yields while meshes load, so callers run
-- it in its own thread.
function Scenery.scatter(): Folder
	local started = os.clock()
	local old = Workspace:FindFirstChild("Scenery")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Scenery"

	local trees, rocks = 0, 0
	for index, point in Scatter.placed() do
		local base = CFrame.new(point.x, point.y, point.z) * CFrame.Angles(0, point.yaw, 0)
		if point.kind == "tree" then
			local span = 2 * LEAN + 1
			base *= CFrame.Angles(math.rad((index * 37) % span - LEAN), 0, math.rad((index * 53) % span - LEAN))
		end
		local stood = drawn(point, base) or standIn(point, base)
		if stood then
			stood.Name = if point.kind == "tree" then "Tree" else "Rock"
			if point.kind == "tree" then
				trunk(point, base).Parent = stood
				trees += 1
			else
				rocks += 1
			end
			stood.Parent = folder
		end
	end

	folder.Parent = Workspace
	print(string.format("[World] scenery stood %d trees and %d rocks in %.2f s", trees, rocks, os.clock() - started))
	return folder
end

return Scenery
