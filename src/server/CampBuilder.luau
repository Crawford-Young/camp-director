--!strict
-- Builds the world at server start: the mountain bowl (TerrainBuilder), the sky (Sky), the scattered
-- trees and rocks (Scenery) and the one camp's static parts. World coordinates in studs: the camp
-- centre is the origin on the flat bench and the lake lies towards -Z. Every position comes from
-- Shared.Sites and sits on the ground through CampBuilder.ground().

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)

local Scenery = require(script.Parent:WaitForChild("Scenery") :: ModuleScript)
local Sky = require(script.Parent:WaitForChild("Sky") :: ModuleScript)
local TerrainBuilder = require(script.Parent:WaitForChild("TerrainBuilder") :: ModuleScript)

local CampBuilder = {}

local WOOD = Color3.fromRGB(120, 81, 45)

export type PartProps = {
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?,
	collide: boolean?,
	name: string?,
	transparency: number?,
}

function CampBuilder.part(props: PartProps, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = props.size
	p.CFrame = props.cframe
	p.Color = props.color
	p.Material = props.material or Enum.Material.SmoothPlastic
	p.Shape = props.shape or Enum.PartType.Block
	p.CanCollide = if props.collide == nil then true else props.collide
	p.Transparency = props.transparency or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Name = props.name or "Part"
	p.Parent = parent
	return p
end

function CampBuilder.label(text: string, parent: BasePart, offset: number, size: number?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(220, size or 40)
	gui.StudsOffset = Vector3.new(0, offset, 0)
	gui.MaxDistance = 120
	gui.Parent = parent
	local textLabel = Instance.new("TextLabel")
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.BackgroundTransparency = 1
	textLabel.TextScaled = true
	textLabel.Font = Enum.Font.FredokaOne
	textLabel.TextColor3 = Color3.new(1, 1, 1)
	textLabel.TextStrokeTransparency = 0.4
	textLabel.Text = text
	textLabel.Parent = gui
	return textLabel
end

-- The point on the ground at a site, lifted by `lift` studs: the one way to place anything.
function CampBuilder.ground(site: { x: number, z: number }, lift: number?): Vector3
	return Vector3.new(site.x, Heightmap.height(site.x, site.z) + (lift or 0), site.z)
end

-- The lowest ground under a square footprint of half-width `half` centred on (x, z).
local function footing(x: number, z: number, half: number): number
	local low = Heightmap.height(x, z)
	for _, corner in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		low = math.min(low, Heightmap.height(x + corner[1] * half, z + corner[2] * half))
	end
	return low
end

-- A site's frame on the ground, turned so its -Z (front) faces the camp centre.
local function facingCentre(site: { x: number, z: number }): CFrame
	local at = CampBuilder.ground(site)
	return CFrame.lookAt(at, Vector3.new(0, at.Y, 0))
end

-- A wooden post standing from the ground under (x, z), sunk 1 stud, up to world height `top`.
local function post(x: number, z: number, top: number, facing: CFrame, name: string, parent: Instance)
	local bottom = footing(x, z, 0.5) - 1
	CampBuilder.part({
		size = Vector3.new(1, top - bottom, 1),
		cframe = facing.Rotation + Vector3.new(x, (top + bottom) / 2, z),
		color = WOOD,
		material = Enum.Material.Wood,
		name = name,
	}, parent)
end

-- Two posts and a crossbar at Sites.GATE, the opening facing the centre.
local function buildGate(parent: Instance)
	local gate = Instance.new("Model")
	gate.Name = "Gate"
	local frame = facingCentre(Sites.GATE)
	local top = frame.Position.Y + 10
	for _, side in { -7, 7 } do
		local at = frame * Vector3.new(side, 0, 0)
		post(at.X, at.Z, top, frame, "GatePost", gate)
	end
	CampBuilder.part({
		size = Vector3.new(16, 1.2, 1.2),
		cframe = frame + Vector3.new(0, 10 + 0.6, 0),
		color = WOOD,
		material = Enum.Material.Wood,
		name = "Crossbar",
	}, gate)
	gate.Parent = parent
end

-- The owner sign beside the gate: a board on two posts carrying the OwnerLabel.
local function buildSign(parent: Instance)
	local sign = Instance.new("Model")
	sign.Name = "Sign"
	local frame = facingCentre(Sites.GATE) * CFrame.new(12, 0, 0)
	local boardY = Heightmap.height(frame.Position.X, frame.Position.Z) + 5.5
	local board = CampBuilder.part({
		size = Vector3.new(8, 3, 0.6),
		cframe = frame.Rotation + Vector3.new(frame.Position.X, boardY, frame.Position.Z),
		color = WOOD,
		material = Enum.Material.Wood,
		name = "Board",
	}, sign)
	CampBuilder.label("Free camp", board, 0, 50).Name = "OwnerLabel"
	for _, side in { -3, 3 } do
		local at = frame * Vector3.new(side, 0, 0)
		post(at.X, at.Z, boardY - 1.5, frame, "SignPost", sign)
	end
	sign.Parent = parent
end

-- The player spawn at Sites.SPAWN, its bottom face on the lowest ground under it, facing the centre.
local function buildSpawn(parent: Instance)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "CampSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 1, 8)
	local frame = facingCentre(Sites.SPAWN)
	spawn.CFrame = frame.Rotation
		+ Vector3.new(frame.Position.X, footing(Sites.SPAWN.x, Sites.SPAWN.z, 4) + 0.5, frame.Position.Z)
	spawn.Neutral = true
	spawn.Parent = parent
end

-- Builds the whole world once and returns Workspace.Camp. Yields while the terrain is written; the
-- scenery keeps loading in its own thread afterwards.
function CampBuilder.build(): Model
	local started = os.clock()
	-- A place made from Studio's Baseplate template keeps its Baseplate and its SpawnLocation. The
	-- mountain replaces both.
	for _, child in Workspace:GetChildren() do
		if (child.Name == "Baseplate" and child:IsA("BasePart")) or child:IsA("SpawnLocation") then
			child:Destroy()
		end
	end

	TerrainBuilder.build()
	Sky.apply()
	task.spawn(Scenery.scatter)

	-- ModelStreamingMode stays Default: the server reads the camp, and the client only looks up its
	-- folders, which replicate whole; streaming its parts in by distance is what StreamingEnabled is for.
	local camp = Instance.new("Model")
	camp.Name = "Camp"
	for _, name in { "Campers", "Dynamic" } do
		local folder = Instance.new("Folder")
		folder.Name = name
		folder.Parent = camp
	end
	buildGate(camp)
	buildSign(camp)
	buildSpawn(camp)
	camp.Parent = Workspace

	print(string.format("[World] built in %.2f s", os.clock() - started))
	return camp
end

return CampBuilder
