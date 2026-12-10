--!strict
-- Builds the map from plain parts: grass, a road, six camp plots with fences, trees and buy pads.
-- Positions are in each plot's local space: the camp is the square |x|, |z| <= CAMP_HALF, its
-- gate faces local -Z towards the road, and the woods (where missing campers end up) ring it.

local Workspace = game:GetService("Workspace")

local PlotBuilder = {}

PlotBuilder.PLOT_HALF = 60
PlotBuilder.CAMP_HALF = 40
PlotBuilder.GATE = Vector3.new(0, 0, -36)
PlotBuilder.PLAYER_SPAWN = Vector3.new(0, 4, -50)

PlotBuilder.CABIN_SLOTS = {} :: { Vector3 }
for row = 0, 1 do
	for column = 0, 5 do
		table.insert(PlotBuilder.CABIN_SLOTS, Vector3.new(-30 + column * 12, 0, 32 - row * 11))
	end
end

PlotBuilder.ACTIVITY_SPOTS = {
	messHall = Vector3.new(-26, 0, -12),
	hammocks = Vector3.new(26, 0, -12),
	campfire = Vector3.new(0, 0, 0),
	craftHut = Vector3.new(-26, 0, 8),
	snackShack = Vector3.new(26, 0, 8),
	stargazing = Vector3.new(0, 0, -22),
} :: { [string]: Vector3 }

PlotBuilder.PADS = {
	cabin = Vector3.new(-15, 0, -46),
	counselor = Vector3.new(-5, 0, -46),
	rebirth = Vector3.new(15, 0, -46),
} :: { [string]: Vector3 }

local GRASS = Color3.fromRGB(106, 168, 79)
local CAMP_GROUND = Color3.fromRGB(196, 168, 112)
local WOOD = Color3.fromRGB(120, 81, 45)
local LEAVES = Color3.fromRGB(46, 110, 52)

-- Six plots in two rows of three either side of the road (world z = 0), gates facing it.
local PLOT_ORIGINS: { CFrame } = {}
for row = 0, 1 do
	for column = -1, 1 do
		local z = if row == 0 then 100 else -100
		local turn = if row == 0 then 0 else math.pi
		table.insert(PLOT_ORIGINS, CFrame.new(column * 170, 0, z) * CFrame.Angles(0, turn, 0))
	end
end

function PlotBuilder.origin(index: number): CFrame
	return PLOT_ORIGINS[index]
end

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

function PlotBuilder.part(props: PartProps, parent: Instance): Part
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

function PlotBuilder.label(text: string, parent: BasePart, offset: number, size: number?): TextLabel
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

local function tree(cframe: CFrame, parent: Instance)
	PlotBuilder.part({
		size = Vector3.new(1.6, 8, 1.6),
		cframe = cframe * CFrame.new(0, 4, 0),
		color = WOOD,
		material = Enum.Material.Wood,
		name = "Trunk",
	}, parent)
	PlotBuilder.part({
		size = Vector3.new(9, 9, 9),
		cframe = cframe * CFrame.new(0, 10, 0),
		color = LEAVES,
		material = Enum.Material.Grass,
		shape = Enum.PartType.Ball,
		name = "Leaves",
	}, parent)
end

local function buildPlot(index: number, parent: Instance): Model
	local origin = PLOT_ORIGINS[index]
	local plot = Instance.new("Model")
	plot.Name = `Plot{index}`

	PlotBuilder.part({
		size = Vector3.new(PlotBuilder.CAMP_HALF * 2, 1, PlotBuilder.CAMP_HALF * 2),
		cframe = origin * CFrame.new(0, 0.05, 0),
		color = CAMP_GROUND,
		material = Enum.Material.Ground,
		name = "CampGround",
	}, plot)

	-- Fence posts mark the boundary; the gate gap stays open.
	local half = PlotBuilder.CAMP_HALF
	for i = -half, half, 8 do
		for _, spot in
			{ Vector3.new(i, 0, half), Vector3.new(-half, 0, i), Vector3.new(half, 0, i), Vector3.new(i, 0, -half) }
		do
			if not (spot.Z == -half and math.abs(spot.X) < 8) then
				PlotBuilder.part({
					size = Vector3.new(0.8, 3, 0.8),
					cframe = origin * CFrame.new(spot + Vector3.new(0, 1.5, 0)),
					color = WOOD,
					material = Enum.Material.Wood,
					collide = false,
					name = "FencePost",
				}, plot)
			end
		end
	end

	-- The woods: a deterministic ring of trees between the fence and the plot edge.
	local rng = Random.new(index * 7919)
	local woods = Instance.new("Folder")
	woods.Name = "Woods"
	woods.Parent = plot
	for _ = 1, 26 do
		local x = rng:NextNumber(-PlotBuilder.PLOT_HALF + 4, PlotBuilder.PLOT_HALF - 4)
		local z = rng:NextNumber(-PlotBuilder.PLOT_HALF + 4, PlotBuilder.PLOT_HALF - 4)
		local nearestEdge = math.max(math.abs(x), math.abs(z))
		local inGateLane = z < 0 and math.abs(x) < 22
		if nearestEdge > half + 5 and not inGateLane then
			tree(origin * CFrame.new(x, 0, z), woods)
		end
	end

	local sign = PlotBuilder.part({
		size = Vector3.new(12, 3, 0.6),
		cframe = origin * CFrame.new(0, 9, -half),
		color = WOOD,
		material = Enum.Material.Wood,
		name = "Sign",
	}, plot)
	PlotBuilder.label("Free camp", sign, 0, 50).Name = "OwnerLabel"
	for _, x in { -6, 6 } do
		PlotBuilder.part({
			size = Vector3.new(0.8, 9, 0.8),
			cframe = origin * CFrame.new(x, 4.5, -half),
			color = WOOD,
			material = Enum.Material.Wood,
			name = "SignPost",
		}, plot)
	end

	for _, name in { "Dynamic", "Campers" } do
		local folder = Instance.new("Folder")
		folder.Name = name
		folder.Parent = plot
	end

	plot.Parent = parent
	return plot
end

-- Builds the world once and returns the plot models by index.
function PlotBuilder.build(count: number): { Model }
	-- A place made from Studio's Baseplate template keeps its Baseplate (level with our grass, so
	-- the two flicker) and its SpawnLocation (on top of ours). This map replaces both.
	for _, child in Workspace:GetChildren() do
		if (child.Name == "Baseplate" and child:IsA("BasePart")) or child:IsA("SpawnLocation") then
			child:Destroy()
		end
	end
	PlotBuilder.part({
		size = Vector3.new(1200, 2, 1200),
		cframe = CFrame.new(0, -1, 0),
		color = GRASS,
		material = Enum.Material.Grass,
		name = "Grass",
	}, Workspace)
	PlotBuilder.part({
		size = Vector3.new(600, 0.2, 30),
		cframe = CFrame.new(0, 0.1, 0),
		color = Color3.fromRGB(90, 90, 90),
		material = Enum.Material.Asphalt,
		name = "Road",
	}, Workspace)

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "CampSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = CFrame.new(0, 0.5, 0)
	spawn.Neutral = true
	spawn.Parent = Workspace

	local camps = Instance.new("Folder")
	camps.Name = "Camps"
	camps.Parent = Workspace
	local plots = {}
	for index = 1, count do
		plots[index] = buildPlot(index, camps)
	end
	return plots
end

return PlotBuilder
