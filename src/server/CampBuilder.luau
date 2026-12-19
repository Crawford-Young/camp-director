--!strict
-- Builds the world at server start: the valley (TerrainBuilder), the sky (Sky), the scattered trees and rocks
-- (Scenery) and the camp's static walk-in greybox at a person's scale. World coordinates in studs: +Z is the
-- valley mouth with the entrance arch, -Z the headwall and the summit; -X holds the athletics and the lake, +X
-- the cabin terraces. Every position comes from Shared.Sites and Shared.Paths, every height from
-- Shared.Heightmap (a site's pad is flat at its dataset y), every size from Shared.Scale and Shared.Greybox.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Boundary = require(Shared:WaitForChild("Boundary") :: ModuleScript)
local Decor = require(Shared:WaitForChild("Decor") :: ModuleScript)
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Entrance = require(Shared:WaitForChild("Entrance") :: ModuleScript)
local Furniture = require(Shared:WaitForChild("Furniture") :: ModuleScript)
local Greybox = require(Shared:WaitForChild("Greybox") :: ModuleScript)
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Lots = require(Shared:WaitForChild("Lots") :: ModuleScript)
local Paths = require(Shared:WaitForChild("Paths") :: ModuleScript)
local Props = require(Shared:WaitForChild("Props") :: ModuleScript)
local Scale = require(Shared:WaitForChild("Scale") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)
local Waterfront = require(Shared:WaitForChild("Waterfront") :: ModuleScript)
local WorldArt = require(Shared:WaitForChild("WorldArt") :: ModuleScript)

local Art = require(script.Parent:WaitForChild("Art") :: ModuleScript)
local Furnishings = require(script.Parent:WaitForChild("Furnishings") :: ModuleScript)
local Scenery = require(script.Parent:WaitForChild("Scenery") :: ModuleScript)
local Sky = require(script.Parent:WaitForChild("Sky") :: ModuleScript)
local TerrainBuilder = require(script.Parent:WaitForChild("TerrainBuilder") :: ModuleScript)

local CampBuilder = {}

type Box = { name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number }
type Point = { x: number, z: number }
type Site = {
	id: string,
	name: string,
	kind: string,
	x: number,
	z: number,
	y: number,
	w: number,
	d: number,
	yaw: number?,
}
type Segment = { kind: string, a: Point, b: Point, width: number }
type Building = { width: number, depth: number, ceiling: number, door: string?, open: boolean? }

local WOOD = Color3.fromRGB(120, 81, 45)
local CEDAR = Color3.fromRGB(148, 98, 56)
local LOG_END = Color3.fromRGB(184, 140, 92)
local PLANK = Color3.fromRGB(168, 124, 80)
local FLOOR = Color3.fromRGB(150, 98, 56) -- a warm oak floor
local WALL = Color3.fromRGB(124, 84, 52) -- warm brown log walls and gables
local CORNER = Color3.fromRGB(84, 56, 34) -- the darker corner posts
local CEILING = Color3.fromRGB(232, 214, 186) -- a pale ceiling that throws the lights back down
local LAMP = Color3.fromRGB(255, 214, 160)
local FLOOR_CUT = 3 -- studs of terrain cut away below a shell floor's top
local ROOF = Color3.fromRGB(58, 94, 62) -- forest-green shingles
local STONE = Color3.fromRGB(128, 128, 122)
local STONE_CAP = Color3.fromRGB(186, 184, 176)
local IRON = Color3.fromRGB(48, 50, 54)
local PAINT = Color3.fromRGB(240, 240, 232)
local GRAVEL = Color3.fromRGB(150, 140, 124)
local DROP_OFF_PAD = Color3.fromRGB(78, 82, 88)
local AMBER = Color3.fromRGB(238, 192, 72)
local SIGN_CREAM = Color3.fromRGB(252, 242, 220)
local SIGN_STROKE = Color3.fromRGB(48, 28, 12)
local TOY = Color3.fromRGB(245, 200, 60)
local FIRE = Color3.fromRGB(255, 140, 60)

local DECK_LIFT = 0.3 -- a deck's top above the ground it starts from: a step any character takes
local RAIL_HEIGHT = 3.5
local FENCE_SPAN = 20
local FENCE_HEIGHT = 3
local CARVE_HEIGHT = 12 -- terrain headroom cleared above every stairs tread and landing

-- An empty lot: its pad outlined by a line LOT_LINE.X wide and .Y thick just above the pad, and a sign post
-- SIGN_HEIGHT tall.
local LOT_LINE = Vector2.new(0.5, 0.1)
local LOT_LINE_LIFT = 0.1
local SIGN_HEIGHT = 5

-- A lamp post's lantern light this far under the top of its 12-tall mesh, and how far it reaches.
local LANTERN_DROP = 1.5
local LANTERN_RANGE = 28
local LANTERN_BRIGHTNESS = 1.5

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

-- A billboard over `parent`, `offset` studs up, `size` pixels tall and 220 wide; given a `width`, that wide and its
-- text wrapped (several lines). It shows within `maxDistance` studs.
function CampBuilder.label(
	text: string,
	parent: BasePart,
	offset: number,
	size: number?,
	width: number?,
	maxDistance: number?
): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(width or 220, size or 40)
	gui.StudsOffset = Vector3.new(0, offset, 0)
	gui.MaxDistance = maxDistance or 85
	gui.Parent = parent
	local textLabel = Instance.new("TextLabel")
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.BackgroundTransparency = 1
	textLabel.TextScaled = true
	textLabel.TextWrapped = width ~= nil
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

-- Helpers ---------------------------------------------------------------------------------------------------------

local function block(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	collide: boolean?
): Part
	return CampBuilder.part({
		size = size,
		cframe = cframe,
		color = color,
		material = material,
		collide = collide,
		name = name,
	}, parent)
end

-- A cylinder lying along `cframe`'s X axis (turn the frame to stand it up or point it).
local function cylinder(parent: Instance, name: string, length: number, diameter: number, cframe: CFrame, color: Color3)
	CampBuilder.part({
		size = Vector3.new(length, diameter, diameter),
		cframe = cframe,
		color = color,
		shape = Enum.PartType.Cylinder,
		collide = false,
		name = name,
	}, parent)
end

local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- turns a cylinder's X axis to vertical

-- Lowest and highest ground under an axis-aligned footprint of half extents hx, hz centred on (x, z).
local function groundUnder(x: number, z: number, hx: number, hz: number): (number, number)
	local low, high = math.huge, -math.huge
	for _, u in { -1, 0, 1 } do
		for _, v in { -1, 0, 1 } do
			local h = Heightmap.height(x + u * hx, z + v * hz)
			low, high = math.min(low, h), math.max(high, h)
		end
	end
	return low, high
end

-- A square post from a stud under the ground at (x, z) up to world height `top`.
local function post(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	top: number,
	thickness: number,
	color: Color3,
	collide: boolean?
): Part
	local bottom = Heightmap.height(x, z) - 1
	return block(
		parent,
		name,
		Vector3.new(thickness, top - bottom, thickness),
		CFrame.new(x, (top + bottom) / 2, z),
		color,
		Enum.Material.Wood,
		collide
	)
end

-- A flat slab whose top is `lift` above the ground at (x, z); thin markings and courts are walked through.
local function slab(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	sx: number,
	sz: number,
	lift: number,
	color: Color3,
	material: Enum.Material
): Part
	local top = Heightmap.height(x, z) + lift
	return block(parent, name, Vector3.new(sx, 0.2, sz), CFrame.new(x, top - 0.1, z), color, material, false)
end

-- A thin bar between two points, its centreline on them.
local function bar(
	parent: Instance,
	name: string,
	from: Vector3,
	to: Vector3,
	sx: number,
	sy: number,
	color: Color3,
	material: Enum.Material,
	collide: boolean?
): Part
	return block(
		parent,
		name,
		Vector3.new(sx, sy, (to - from).Magnitude),
		CFrame.lookAt((from + to) / 2, to),
		color,
		material,
		collide
	)
end

local function paint(name: string): (Color3, Enum.Material)
	if name == "Floor" then
		return FLOOR, Enum.Material.WoodPlanks
	elseif name == "Ceiling" then
		return CEILING, Enum.Material.WoodPlanks
	elseif string.sub(name, 1, 4) == "Wall" or name == "Lintel" or string.sub(name, 1, 5) == "Gable" then
		return WALL, Enum.Material.Wood
	elseif string.find(name, "Roof", 1, true) then
		return ROOF, Enum.Material.RoofShingles
	elseif string.sub(name, 1, 6) == "Corner" then
		return CORNER, Enum.Material.Wood
	elseif string.sub(name, 1, 5) == "Skirt" or name == "Chimney" then
		return STONE, Enum.Material.Cobblestone
	elseif string.sub(name, 1, 4) == "Post" or string.sub(name, 1, 9) == "PorchPost" then
		return WOOD, Enum.Material.Wood
	end
	return PLANK, Enum.Material.WoodPlanks
end

-- Greybox boxes as parts in `origin`'s frame, by name.
local function place(parent: Instance, boxes: { Box }, origin: CFrame): { [string]: Part }
	local parts: { [string]: Part } = {}
	for _, b in boxes do
		local color, material = paint(b.name)
		parts[b.name] =
			block(parent, b.name, Vector3.new(b.sx, b.sy, b.sz), origin * CFrame.new(b.cx, b.cy, b.cz), color, material)
	end
	return parts
end

-- Greybox solids (turned, tilted, some wedges) as parts in `origin`'s frame.
local function placeSolids(parent: Instance, solids: { Greybox.Solid }, origin: CFrame)
	for _, s in solids do
		local color, material = paint(s.name)
		local size = Vector3.new(s.sx, s.sy, s.sz)
		local cframe = origin * CFrame.new(s.cx, s.cy, s.cz) * CFrame.Angles(0, s.yaw, 0) * CFrame.Angles(s.tilt, 0, 0)
		if s.wedge then
			local p = Instance.new("WedgePart")
			p.Anchored = true
			p.Size = size
			p.CFrame = cframe
			p.Color = color
			p.Material = material
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			p.Name = s.name
			p.Parent = parent
		else
			block(parent, s.name, size, cframe, color, material)
		end
	end
end

-- A walk-in building (or an open pavilion) centred on (x, z), its door (local -Z) turned by `yaw`, its floor top
-- on the highest ground under it and a foundation filling down to the lowest, so no slope leaves a gap. Its furniture
-- (Shared.Furniture, in the building's frame) stands on the floor and collides, its meshes and seats by Furnishings.
-- A walk-in one is dressed as a log building (Greybox.exterior, `extras` its chimney and porch).
local function building(
	parent: Instance,
	label: string?,
	spec: Building,
	x: number,
	z: number,
	yaw: number,
	furniture: { Furniture.Piece }?,
	extras: { chimney: boolean?, porch: boolean?, foundationMaterial: Enum.Material? }?
)
	local wall = Scale.WALL
	local footW = if spec.open then spec.width else spec.width + 2 * wall
	local footD = if spec.open then spec.depth else spec.depth + 2 * wall
	local turned = math.abs(math.sin(yaw)) > 0.7
	local low, high = groundUnder(x, z, (if turned then footD else footW) / 2, (if turned then footW else footD) / 2)
	local origin = CFrame.new(x, high, z) * CFrame.Angles(0, yaw, 0)
	local boxes: { Box } = if spec.open
		then Greybox.pavilion(spec.width, spec.depth, spec.ceiling)
		else Greybox.building(spec.width, spec.depth, spec.ceiling, spec.door, furniture)
	-- No ground pokes up through the floor or into the room.
	-- Terrain voxels are 4 studs: start the cut FLOOR_CUT under the floor top or grass shows through the planks.
	TerrainBuilder.clear(
		origin * CFrame.new(0, (spec.ceiling - FLOOR_CUT) / 2, 0),
		Vector3.new(spec.width, spec.ceiling + FLOOR_CUT, spec.depth)
	)
	local parts = place(parent, boxes, origin)
	local labelOver = 4
	if not spec.open then
		local outside, ridge = Greybox.exterior(spec.width, spec.depth, spec.ceiling, spec.door, extras)
		placeSolids(parent, outside, origin)
		-- The flat Roof deck is the attic floor under the gables: its edge shows between the log walls and gables.
		parts.Roof.Color, parts.Roof.Material = WALL, Enum.Material.Wood
		labelOver += ridge - parts.Roof.Position.Y + origin.Position.Y
		-- Warm ceiling lights so the furniture reads at any time of day.
		for _, l in Greybox.lights(spec.width, spec.depth, spec.ceiling) do
			local attachment = Instance.new("Attachment")
			attachment.Name = "Lamp"
			attachment.Position = parts.Ceiling.CFrame:PointToObjectSpace(origin * Vector3.new(l.x, l.y, l.z))
			attachment.Parent = parts.Ceiling
			local light = Instance.new("PointLight")
			light.Range = Greybox.LIGHT_RANGE
			light.Brightness = 0.35
			light.Color = LAMP
			light.Shadows = false
			light.Parent = attachment
		end
	end
	Furnishings.place(parent, origin, furniture or {})
	if high - low > 0.05 then
		-- From a stud under the lowest ground up to the floor's underside.
		local bottom, top = low - 1, high - wall
		block(
			parent,
			"Foundation",
			Vector3.new(footW, top - bottom, footD),
			origin.Rotation + Vector3.new(x, (top + bottom) / 2, z),
			STONE,
			(extras and extras.foundationMaterial) or Enum.Material.Slate
		)
	end
	if label ~= nil then
		CampBuilder.label(label, parts.Roof, labelOver)
	end
end

-- A Decor prop's WorldArt.PROPS mesh standing on the ground at its spot, turned by its yaw, in `parent` once it has
-- loaded (Art): it replaces `parent`'s child of the same name, the prop's placeholder, if there is one.
local function standProp(parent: Instance, e: Decor.Entry)
	local art = WorldArt.PROPS[e.kind]
	local name = string.upper(string.sub(e.kind, 1, 1)) .. string.sub(e.kind, 2)
	local at = CFrame.new(CampBuilder.ground(e)) * CFrame.Angles(0, e.yaw, 0)
	Art.stand(parent, name, art.id, art.scale, at, parent:FindFirstChild(name))
end

-- Sites -----------------------------------------------------------------------------------------------------------

local function entranceStyle(role: Entrance.Role): (Color3, Enum.Material)
	if role == "stone" then
		return STONE, Enum.Material.Cobblestone
	elseif role == "stoneCap" then
		return STONE_CAP, Enum.Material.Concrete
	elseif role == "log" then
		return CEDAR, Enum.Material.Wood
	elseif role == "logEnd" then
		return LOG_END, Enum.Material.Wood
	elseif role == "roof" then
		return ROOF, Enum.Material.RoofShingles
	elseif role == "trim" then
		return CORNER, Enum.Material.Wood
	elseif role == "wall" then
		return WALL, Enum.Material.Wood
	elseif role == "wood" then
		return WOOD, Enum.Material.Wood
	elseif role == "rock" then
		return STONE, Enum.Material.Rock
	elseif role == "mulch" then
		return Color3.fromRGB(112, 84, 58), Enum.Material.Ground
	elseif role == "shrub" then
		return Color3.fromRGB(64, 112, 56), Enum.Material.Grass
	elseif role == "pad" then
		return DROP_OFF_PAD, Enum.Material.Concrete
	elseif role == "paint" then
		return PAINT, Enum.Material.SmoothPlastic
	elseif role == "amber" then
		return AMBER, Enum.Material.SmoothPlastic
	end
	return IRON, Enum.Material.Metal
end

local function placeEntrancePiece(parent: Instance, p: Entrance.Piece, origin: CFrame): Part
	local color, material = entranceStyle(p.role)
	if p.kind == "cylinder" and p.from and p.to and p.diameter then
		local a = Vector3.new(p.from.x, p.from.y, p.from.z)
		local b = Vector3.new(p.to.x, p.to.y, p.to.z)
		local len = (b - a).Magnitude
		-- Roblox cylinder length runs along local X; align +X from a to b.
		local cf = origin * CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.pi / 2, 0)
		return CampBuilder.part({
			size = Vector3.new(len, p.diameter, p.diameter),
			cframe = cf,
			color = color,
			material = material,
			shape = Enum.PartType.Cylinder,
			name = p.name,
		}, parent)
	end
	local cf = origin * CFrame.new(p.cx, p.cy, p.cz) * CFrame.Angles(p.rx or 0, p.ry or 0, p.rz or 0)
	if p.kind == "wedge" then
		local w = Instance.new("WedgePart")
		w.Anchored = true
		w.Size = Vector3.new(p.sx, p.sy, p.sz)
		w.CFrame = cf
		w.Color = color
		w.Material = material
		w.TopSurface = Enum.SurfaceType.Smooth
		w.BottomSurface = Enum.SurfaceType.Smooth
		w.Name = p.name
		w.Parent = parent
		return w :: any
	end
	if p.kind == "box" and p.from and p.to then -- a rail, which slopes along its own length
		local a, b = Vector3.new(p.from.x, p.from.y, p.from.z), Vector3.new(p.to.x, p.to.y, p.to.z)
		return bar(parent, p.name, origin * a, origin * b, p.sx, p.sy, color, material, p.collide)
	end
	return CampBuilder.part({
		size = Vector3.new(p.sx, p.sy, p.sz),
		cframe = cf,
		color = color,
		material = material,
		shape = if p.kind == "cylinder"
			then Enum.PartType.Cylinder
			elseif p.kind == "ball" then Enum.PartType.Ball
			else nil,
		collide = p.collide,
		name = p.name,
	}, parent)
end

-- Places pieces that are already in world coordinates.
local function placeAll(parent: Instance, pieces: { Entrance.Piece })
	for _, p in pieces do
		placeEntrancePiece(parent, p, CFrame.identity)
	end
end

local function surfaceLabel(
	parent: BasePart,
	guiName: string,
	labelName: string,
	text: string,
	face: Enum.NormalId,
	pixelsPerStud: number,
	maxDistance: number,
	padX: number,
	padY: number
): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = guiName
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0.25
	gui.MaxDistance = maxDistance
	gui.Parent = parent

	local textLabel = Instance.new("TextLabel")
	textLabel.Name = labelName
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Enum.Font.FredokaOne
	textLabel.TextScaled = true
	textLabel.TextColor3 = SIGN_CREAM
	textLabel.TextStrokeColor3 = SIGN_STROKE
	textLabel.TextStrokeTransparency = 0.1
	textLabel.Text = text
	textLabel.Parent = gui

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(padX, 0)
	padding.PaddingRight = UDim.new(padX, 0)
	padding.PaddingTop = UDim.new(padY, 0)
	padding.PaddingBottom = UDim.new(padY, 0)
	padding.Parent = textLabel

	return textLabel
end

-- Diegetic wooden plaque with dark trim and crisp carved text facing `face`.
local function woodPlaque(
	parent: Instance,
	name: string,
	text: string,
	size: Vector3,
	cframe: CFrame,
	face: Enum.NormalId
): Part
	block(parent, `{name}Trim`, size + Vector3.new(0.35, 0.25, -0.06), cframe, CORNER, Enum.Material.Wood, false)
	local board = block(parent, name, size, cframe, CEDAR, Enum.Material.Wood, false)
	surfaceLabel(board, `{name}Gui`, "Text", text, face, 45, 160, 0.06, 0.10)
	return board
end

-- Warm iron-and-glass lantern hung from a bracket at `origin`.
local function pierLantern(
	parent: Instance,
	name: string,
	mount: Vector3,
	outDir: Vector3,
	brightness: number,
	range: number
)
	local tip = mount + outDir * 0.9
	bar(parent, `{name}Arm`, mount, tip, 0.18, 0.18, IRON, Enum.Material.Metal, false)
	block(
		parent,
		`{name}Cap`,
		Vector3.new(0.95, 0.2, 0.95),
		CFrame.new(tip + Vector3.new(0, -0.25, 0)),
		IRON,
		Enum.Material.Metal,
		false
	)
	local bulb = CampBuilder.part({
		size = Vector3.new(0.65, 0.85, 0.65),
		cframe = CFrame.new(tip + Vector3.new(0, -0.75, 0)),
		color = LAMP,
		material = Enum.Material.Neon,
		collide = false,
		name = name,
	}, parent)
	block(
		parent,
		`{name}Base`,
		Vector3.new(0.85, 0.16, 0.85),
		CFrame.new(tip + Vector3.new(0, -1.25, 0)),
		IRON,
		Enum.Material.Metal,
		false
	)
	local light = Instance.new("PointLight")
	light.Color = LAMP
	light.Brightness = brightness
	light.Range = range
	light.Shadows = false
	light.Parent = bulb
end

-- River-stone-and-timber entrance arch, matching gatehouse booth, west wing fence, and drop-off island.
local function entranceArch(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local origin = CFrame.new(site.x, y, site.z)
	for _, p in Entrance.archParts() do
		placeEntrancePiece(parent, p, origin)
	end
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "West" else "East"
		local mount = origin * Vector3.new(side * Entrance.PIER_X, 11.0, 1.15)
		pierLantern(parent, `{tag}PierLantern`, mount, Vector3.new(0, 0, 1), 1.2, 26)
	end

	local booth: Building = Scale.BUILDINGS.gatehouse
	local boothX = Entrance.GATEHOUSE_X
	-- No porch and no floating billboard: diegetic wood plaques label the gatehouse cleanly on both faces.
	building(parent, nil, booth, boothX, site.z, math.pi / 2, nil, {
		porch = false,
		foundationMaterial = Enum.Material.Cobblestone,
	})
	local _, floorY =
		groundUnder(boothX, site.z, (booth.depth + 2 * Scale.WALL) / 2, (booth.width + 2 * Scale.WALL) / 2)
	local southWallZ = site.z + booth.width / 2 + Scale.WALL
	-- Check-in counter ledge + angled brackets under the +Z window facing arriving cars.
	block(
		parent,
		"GatehouseCounter",
		Vector3.new(5.2, 0.35, 1.5),
		CFrame.new(boothX, floorY + 4.0 - 0.175, southWallZ + 0.75),
		PLANK,
		Enum.Material.WoodPlanks
	)
	for _, dx in { -1.9, 1.9 } do
		bar(
			parent,
			"CounterBracket",
			Vector3.new(boothX + dx, floorY + 2.8, southWallZ),
			Vector3.new(boothX + dx, floorY + 3.7, southWallZ + 1.2),
			0.35,
			0.35,
			WOOD,
			Enum.Material.Wood
		)
	end
	-- Diegetic plaques above the +Z County Road window and the -X doorway.
	woodPlaque(
		parent,
		"GatehouseSignFront",
		"Gatehouse",
		Vector3.new(5.8, 1.3, 0.25),
		CFrame.new(boothX, floorY + 9.4, southWallZ + 0.15),
		Enum.NormalId.Back
	)
	local doorWallX = boothX - (booth.depth / 2 + Scale.WALL)
	woodPlaque(
		parent,
		"GatehouseSignDoor",
		"Gatehouse",
		Vector3.new(5.8, 1.3, 0.25),
		CFrame.new(doorWallX - 0.15, floorY + 10.4, site.z) * CFrame.Angles(0, -math.pi / 2, 0),
		Enum.NormalId.Back
	)
	-- Grounded timber threshold step outside the -X doorway when ground sits below the floor slab.
	local stepX = doorWallX - 1.2
	local stepGround = Heightmap.height(stepX, site.z)
	if stepGround < floorY - 0.35 then
		local stepTop = floorY - 0.45
		local stepBottom = stepGround - 1.0
		block(
			parent,
			"GatehouseStep",
			Vector3.new(2.2, stepTop - stepBottom, 6.2),
			CFrame.new(stepX, (stepTop + stepBottom) / 2, site.z),
			PLANK,
			Enum.Material.WoodPlanks
		)
	end

	placeAll(parent, Entrance.westWingParts())
	local island = Instance.new("Model")
	island.Name = "DropOffIsland"
	placeAll(island, Entrance.islandParts())
	island.Parent = parent
end

-- The carved owner signboard suspended between the arch crossbeams. CampService finds Camp.Sign's OwnerLabel.
local function buildSign(parent: Instance)
	local sign = Instance.new("Model")
	sign.Name = "Sign"
	local origin = CFrame.new(Sites.GATE.x, Heightmap.height(Sites.GATE.x, Sites.GATE.z), Sites.GATE.z)
	local board: Part? = nil
	for _, p in Entrance.signParts() do
		local placed = placeEntrancePiece(sign, p, origin)
		if p.name == "Board" then
			board = placed
		end
	end
	local signBoard = board :: Part
	local ownerLabel =
		surfaceLabel(signBoard, "FrontSignGui", "OwnerLabel", "Free camp", Enum.NormalId.Back, 35, 260, 0.04, 0.08)
	local backLabel = surfaceLabel(
		signBoard,
		"BackSignGui",
		"BackOwnerLabel",
		ownerLabel.Text,
		Enum.NormalId.Front,
		35,
		260,
		0.04,
		0.08
	)
	ownerLabel:GetPropertyChangedSignal("Text"):Connect(function()
		backLabel.Text = ownerLabel.Text
	end)
	sign.Parent = parent
end

local function parkingBay(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local top = y + Entrance.BAY_PROUD
	local bottom = y - 1.65
	local bay = block(
		parent,
		"ParkingBay",
		Vector3.new(site.w, top - bottom, site.d),
		CFrame.new(site.x, (top + bottom) / 2, site.z),
		GRAVEL,
		Enum.Material.Pebble
	)
	placeAll(parent, Entrance.stallParts())
	placeAll(parent, Entrance.curbParts())
	placeAll(parent, Entrance.bayFenceParts())
	local signPost, boards = Entrance.baySignParts()
	placeEntrancePiece(parent, signPost, CFrame.identity)
	for _, b in boards do
		woodPlaque(
			parent,
			b.name,
			"Parking",
			Vector3.new(b.sx, b.sy, b.sz),
			CFrame.new(b.cx, b.cy, b.cz) * CFrame.Angles(0, b.ry or 0, 0),
			Enum.NormalId.Back
		)
	end
	CampBuilder.label("Parking", bay, 5, nil, nil, 46)
end

-- A plank footbridge from `from` to `to` (both at their deck top), railed both sides; returns the deck.
local function footbridge(parent: Instance, from: Vector3, to: Vector3, width: number)
	local length = (to - from).Magnitude + 1
	local frame = CFrame.lookAt((from + to) / 2, to)
	local deck = block(
		parent,
		"Footbridge",
		Vector3.new(width, 1, length),
		frame * CFrame.new(0, -0.5, 0),
		PLANK,
		Enum.Material.WoodPlanks
	)
	for _, side in { -1, 1 } do
		block(
			parent,
			"Rail",
			Vector3.new(0.5, RAIL_HEIGHT, length),
			frame * CFrame.new(side * (width / 2 + 0.25), RAIL_HEIGHT / 2, 0),
			WOOD,
			Enum.Material.Wood
		)
	end
	return deck
end

-- A bridge site's footbridge along x across its span (w), site.d wide, each end on the bank above the water.
local function bridgeDeck(site: Site, parent: Instance)
	local surface = Heightmap.water(site.x, site.z) or Heightmap.height(site.x, site.z)
	local function bank(x: number): Vector3
		return Vector3.new(x, math.max(Heightmap.height(x, site.z), surface + 0.5) + DECK_LIFT, site.z)
	end
	local deck = footbridge(parent, bank(site.x - site.w / 2), bank(site.x + site.w / 2), site.d)
	CampBuilder.label(site.name, deck, 5)
end

-- The flagpole and its flag on the green's west side, clear of main street (x = 0) and the spawn (east); the bell post
-- and the trail maps are Decor props (beside the mess hall, at the drop-off and the terrace trail).
local function flagpoleGreen(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local x = Sites.FLAGPOLE.x
	local pole = post(parent, "Flagpole", x, site.z, y + 30, 0.6, PAINT)
	block(
		parent,
		"Flag",
		Vector3.new(0.2, 4, 6),
		CFrame.new(x, y + 27.5, site.z + 3.3),
		Color3.fromRGB(190, 50, 45),
		Enum.Material.Fabric,
		false
	)
	CampBuilder.label(site.name, pole, 18)
end

-- Low log seats around an open middle with the fire pit, gaps between them to walk in.
local function campfireRing(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local centre = CFrame.new(site.x, y, site.z)
	for _, p in Props.at(site.id) do
		local cf = CFrame.new(p.x, y + 0.6, p.z) * CFrame.Angles(0, p.yaw, 0)
		block(parent, p.name, Vector3.new(p.sx, 1.2, p.sz), cf, WOOD, Enum.Material.Wood)
	end
	-- The pit and embers stand until the campfire mesh (Decor, stood by CampBuilder.site) replaces them.
	local fire = Instance.new("Model")
	fire.Name = "Campfire"
	cylinder(fire, "FirePit", 0.6, 5, centre * CFrame.new(0, 0.3, 0) * UPRIGHT, STONE)
	block(
		fire,
		"Embers",
		Vector3.new(2, 0.4, 2),
		centre * CFrame.new(0, 0.5, 0),
		Color3.fromRGB(255, 120, 40),
		Enum.Material.Neon,
		false
	)
	fire.Parent = parent
	-- A steady warm light over the fire, which carries the ring's name.
	local glow = CampBuilder.part({
		size = Vector3.one,
		cframe = centre * CFrame.new(0, 3, 0),
		color = FIRE,
		collide = false,
		transparency = 1,
		name = "FireGlow",
	}, parent)
	local light = Instance.new("PointLight")
	light.Color = FIRE
	light.Range = 40
	light.Brightness = 2.6
	light.Shadows = false
	light.Parent = glow
	CampBuilder.label(site.name, glow, 3)
end

-- The pitch at size along x, a halfway line and a low goal at each end.
local function soccerPitch(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local pitch =
		slab(parent, "Pitch", site.x, site.z, site.w, site.d, 0.12, Color3.fromRGB(80, 160, 70), Enum.Material.Grass)
	slab(parent, "HalfwayLine", site.x, site.z, 0.6, site.d, 0.14, PAINT, Enum.Material.SmoothPlastic)
	for _, side in { -1, 1 } do
		local gx = site.x + side * (site.w / 2 - 3)
		for _, gz in { -11, 11 } do
			post(parent, "GoalPost", gx, site.z + gz, y + 7.5, 0.5, PAINT)
		end
		block(
			parent,
			"Crossbar",
			Vector3.new(0.5, 0.5, 22.5),
			CFrame.new(gx, y + 7.25, site.z),
			PAINT,
			Enum.Material.Metal
		)
	end
	CampBuilder.label(site.name, pitch, 6)
end

-- The court at size along z with a low net across the middle.
local function tennisCourt(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local court = slab(
		parent,
		"Court",
		site.x,
		site.z,
		site.w,
		site.d,
		0.12,
		Color3.fromRGB(60, 120, 110),
		Enum.Material.Concrete
	)
	block(
		parent,
		"Net",
		Vector3.new(site.w - 4, 3, 0.3),
		CFrame.new(site.x, y + 1.5, site.z),
		Color3.fromRGB(40, 40, 40),
		Enum.Material.Fabric
	)
	CampBuilder.label(site.name, court, 6)
end

-- The open pavilion (Scale's 54 x 84) with a hoop at each end.
local function basketballPavilion(site: Site, parent: Instance)
	building(parent, site.name, Scale.BUILDINGS.pavilion, site.x, site.z, 0)
	local y = Heightmap.height(site.x, site.z)
	for _, side in { -1, 1 } do
		local edge = site.z + side * (Scale.BUILDINGS.pavilion.depth / 2 - 3)
		post(parent, "HoopPole", site.x, edge, y + 13, 1, PAINT)
		block(
			parent,
			"Backboard",
			Vector3.new(6, 4, 0.3),
			CFrame.new(site.x, y + 11.5, edge - side * 0.8),
			PAINT,
			Enum.Material.SmoothPlastic
		)
		block(
			parent,
			"Rim",
			Vector3.new(1.5, 0.2, 1.5),
			CFrame.new(site.x, y + 10, edge - side * 1.8),
			Color3.fromRGB(230, 90, 30),
			Enum.Material.Metal,
			false
		)
	end
end

-- Arts & crafts: the pavilion's posts and roof on its own pad, its picnic tables under it.
local function artsCrafts(site: Site, parent: Instance)
	local spec: Building = { width = site.w, depth = site.d, ceiling = Scale.BUILDINGS.pavilion.ceiling, open = true }
	building(parent, site.name, spec, site.x, site.z, 0, Furniture.forSite(site.id))
end

local WATERFRONT_PAINT: { [string]: Color3 } = {
	Leg = WOOD,
	RackPost = WOOD,
	ChairLeg = WOOD,
	ChutePost = WOOD,
	LowDive = PAINT,
	Board = PAINT,
	Rail = PAINT,
	ChairSeat = PAINT,
	FloatLine = TOY,
	Blob = TOY,
	Canoe = Color3.fromRGB(200, 70, 50),
}
local SLIDE = Color3.fromRGB(60, 140, 200)

-- One waterfront site from Shared.Waterfront (its own pieces only, Waterfront.partsOf: each site is a lot, built once
-- bought): every box a part (ladders climbable trusses), and for the waterslide its chute, an 8-wide floor walled
-- on both sides, with a level square at each turn (Waterfront.CHUTE).
local function waterfront(site: Site, parent: Instance)
	local labelled: BasePart? = nil
	for _, q in Waterfront.partsOf(site.id) do
		if q.name == "Chute" then
			continue
		end
		local size, cframe = Vector3.new(q.sx, q.sy, q.sz), CFrame.new(q.cx, q.cy, q.cz)
		local part: BasePart
		if q.climb then
			local truss = Instance.new("TrussPart")
			truss.Anchored = true
			truss.Size = Vector3.new(2, 2 * math.max(1, math.round(q.sy / 2)), 2)
			truss.CFrame = cframe
			truss.Color = WOOD
			truss.Name = q.name
			truss.Parent = parent
			part = truss
		else
			local color = WATERFRONT_PAINT[q.name] or PLANK
			local material = if color == PLANK then Enum.Material.WoodPlanks else Enum.Material.SmoothPlastic
			part = block(parent, q.name, size, cframe, color, material, q.solid)
			if q.name == "Blob" then
				local art = WorldArt.WATERFRONT.waterBlob
				Art.mesh(
					parent,
					"BlobMesh",
					art.meshId,
					art.textureId,
					Vector3.new(q.sz, q.sy, q.sx),
					cframe * CFrame.Angles(0, math.pi / 2, 0),
					part
				)
			end
		end
		if q.deck and (labelled == nil or q.cy > labelled.Position.Y) then
			labelled = part
		end
	end
	if site.id == "waterslide" then
		for _, q in Waterfront.CHUTE.bars do
			local a, b = Vector3.new(q.a.x, q.a.y, q.a.z), Vector3.new(q.b.x, q.b.y, q.b.z)
			bar(parent, q.name, a, b, q.width, q.height, SLIDE, Enum.Material.SmoothPlastic, true)
		end
	end
	CampBuilder.label(site.name, labelled :: BasePart, 5)
end

-- A shooting line on the west side, targets facing it and an earth berm behind them on the east edge: shoots +X.
local function archery(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local line = slab(
		parent,
		"ShootingLine",
		site.x - site.w / 2 + 6,
		site.z,
		0.6,
		site.d - 4,
		0.14,
		PAINT,
		Enum.Material.SmoothPlastic
	)
	local targetX = site.x + site.w / 2 - 8
	for k = -1.5, 1.5 do
		local z = site.z + k * 12
		post(parent, "TargetStand", targetX + 0.6, z, y + 3, 0.5, WOOD)
		cylinder(parent, "Target", 0.5, 4, CFrame.new(targetX, y + 3, z), Color3.fromRGB(220, 60, 50))
	end
	block(
		parent,
		"Berm",
		Vector3.new(4, 9, site.d),
		CFrame.new(site.x + site.w / 2 - 2, y + 3.5, site.z),
		Color3.fromRGB(110, 86, 60),
		Enum.Material.Ground
	)
	CampBuilder.label(site.name, line, 6)
end

local function hammockGrove(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local marker: Part? = nil
	for _, p in Props.at(site.id) do
		marker = post(parent, p.name, p.x, p.z, y + 5, p.sx, WOOD)
	end
	for _, dz in { -7, 0, 7 } do
		block(
			parent,
			"Hammock",
			Vector3.new(9, 0.3, 2.5),
			CFrame.new(site.x, y + 2.5, site.z + dz),
			Color3.fromRGB(70, 130, 170),
			Enum.Material.Fabric,
			false
		)
	end
	CampBuilder.label(site.name, marker :: Part, 5)
end

-- Stump seats in a ring around an open middle.
local function guitarClearing(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	for _, p in Props.at(site.id) do
		CampBuilder.part({
			size = Vector3.new(1.5, p.sx, p.sz),
			cframe = CFrame.new(p.x, y + 0.75, p.z) * UPRIGHT,
			color = WOOD,
			material = Enum.Material.Wood,
			shape = Enum.PartType.Cylinder,
			name = "Stump",
		}, parent)
	end
	local centre = block(
		parent,
		"Marker",
		Vector3.new(1, 1, 1),
		CFrame.new(site.x, y + 1, site.z),
		WOOD,
		Enum.Material.Wood,
		false
	)
	centre.Transparency = 1
	CampBuilder.label(site.name, centre, 5)
end

-- The summit deck: planks over the pad, a rail on the headwall (-Z) and west sides, the stairs arriving from the
-- east, and a telescope.
local function stargazing(site: Site, parent: Instance)
	local top = Heightmap.height(site.x, site.z) + DECK_LIFT
	local deck = block(
		parent,
		"Deck",
		Vector3.new(site.w, 1, site.d),
		CFrame.new(site.x, top - 0.5, site.z),
		PLANK,
		Enum.Material.WoodPlanks
	)
	local railY = top + RAIL_HEIGHT / 2
	block(
		parent,
		"Rail",
		Vector3.new(site.w, RAIL_HEIGHT, 0.5),
		CFrame.new(site.x, railY, site.z - site.d / 2 + 0.25),
		WOOD,
		Enum.Material.Wood
	)
	block(
		parent,
		"Rail",
		Vector3.new(0.5, RAIL_HEIGHT, site.d),
		CFrame.new(site.x - site.w / 2 + 0.25, railY, site.z),
		WOOD,
		Enum.Material.Wood
	)
	block(
		parent,
		"TelescopeStand",
		Vector3.new(0.4, 3, 0.4),
		CFrame.new(site.x, top + 1.5, site.z - 8),
		STONE,
		Enum.Material.Metal
	)
	cylinder(
		parent,
		"Telescope",
		4,
		1,
		CFrame.new(site.x, top + 3.6, site.z - 8) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0, 0, math.rad(30)),
		STONE
	)
	CampBuilder.label(site.name, deck, 6)
end

-- Every non-building dataset site with something to stand on or look at, by id. The stair sites are Paths'
-- flights; the spawn and the buy pads are built by buildSpawn and CampService.
local OPEN_SITES: { [string]: (Site, Instance) -> () } = {
	entrance_arch = entranceArch,
	parking_bay = parkingBay,
	welcome_bridge = bridgeDeck,
	flagpole_green = flagpoleGreen,
	campfire_ring = campfireRing,
	soccer_pitch = soccerPitch,
	tennis_court = tennisCourt,
	basketball_pavilion = basketballPavilion,
	arts_crafts = artsCrafts,
	waterfront_dock = waterfront,
	high_dive = waterfront,
	water_blob = waterfront,
	waterslide = waterfront,
	archery = archery,
	hammocks = hammockGrove,
	guitar_clearing = guitarClearing,
	stargazing = stargazing,
}

local CHIMNEY_LEVEL = 3 -- the first lodge level with a chimney

local SITES: { [string]: Site } = {}
for _, site in Sites.all() do
	SITES[site.id] = site
end

-- Builds one site's shell, pavilion or props into a Model named by its id under `parent`, or nothing when the
-- site has none (the stairs, the spawn and the buy pads). The fixed camp at start, every purchase and every lodge
-- upgrade use it: a lodge is built for the `beds` of its level, which its sign names, with a chimney from
-- CHIMNEY_LEVEL up.
function CampBuilder.site(id: string, parent: Instance, beds: number?): Model?
	local site = SITES[id]
	local kind = Sites.shellKind(id)
	local open = OPEN_SITES[id]
	if not (kind or open) then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = id
	if kind then
		local name, extras = site.name, { chimney = kind == "messHall" }
		local level = if kind == "lodge" and beds then table.find(Economy.DEFAULT.lodgeBeds, beds) else nil
		if level then
			name = `{site.name}: level {level}, {beds} beds`
			extras.chimney = level >= CHIMNEY_LEVEL
		end
		local furniture = Furniture.forSite(id, beds)
		building(model, name, Scale.BUILDINGS[kind], site.x, site.z, site.yaw or 0, furniture, extras)
	end
	if open then
		open(site, model)
	end
	model.Parent = parent
	for _, e in Decor.at(id) do
		standProp(model, e)
	end
	return model
end

-- An unbought site: a low outline of its pad on the ground, walked through (none for a water lot, `lot.outline`), and
-- its for-sale sign (Decor) facing the trail, a post and board until the mesh replaces them, under its name and price.
-- A Model named by the lot's id under `parent`. A lot locked to a later season is never built (CampService).
function CampBuilder.lot(lot: Lots.Lot, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = lot.id
	local y = lot.y + LOT_LINE_LIFT
	-- A water lot's pad lies in the lake: no outline, only the sign on the shore.
	for _, side in if lot.outline then { -1, 1 } else {} do
		block(
			model,
			"LotLine",
			Vector3.new(2 * lot.hx, LOT_LINE.Y, LOT_LINE.X),
			CFrame.new(lot.x, y, lot.z + side * lot.hz),
			PAINT,
			Enum.Material.SmoothPlastic,
			false
		)
		block(
			model,
			"LotLine",
			Vector3.new(LOT_LINE.X, LOT_LINE.Y, 2 * lot.hz),
			CFrame.new(lot.x + side * lot.hx, y, lot.z),
			PAINT,
			Enum.Material.SmoothPlastic,
			false
		)
	end
	local sale = Decor.forLot(lot.id)
	local x, z = sale.x, sale.z
	local ground = Heightmap.height(x, z)
	local sign = Instance.new("Model")
	sign.Name = "ForSale"
	post(sign, "SignPost", x, z, ground + SIGN_HEIGHT, 0.5, WOOD)
	block(
		sign,
		"SignBoard",
		Vector3.new(4, 2.5, 0.3),
		CFrame.new(x, ground + SIGN_HEIGHT - 1.5, z) * CFrame.Angles(0, sale.yaw, 0),
		PAINT,
		Enum.Material.Wood,
		false
	)
	sign.Parent = model
	local anchor = CampBuilder.part({
		size = Vector3.one,
		cframe = CFrame.new(x, ground + SIGN_HEIGHT - 1.5, z),
		color = PAINT,
		collide = false,
		transparency = 1,
		name = "SignLabel",
	}, model)
	CampBuilder.label(lot.text, anchor, 3, 44)
	model.Parent = parent
	standProp(model, sale)
	return model
end

-- The fixed camp's sites; the purchasable ones are CampService's lots until bought.
local function buildSites(parent: Instance)
	for _, site in Sites.all() do
		if not Lots.isLot(site.id) then
			CampBuilder.site(site.id, parent)
		end
	end
end

-- Paths -----------------------------------------------------------------------------------------------------------

-- A stairs segment as a Greybox flight from its lower end's ground climbing to its upper end's: each step solid
-- down to the ground under it, a top landing carrying on to the upper end when the flight is shorter than the
-- segment, and the terrain cleared above it so no bank buries a tread.
local function flight(parent: Instance, s: Segment, index: number)
	local low, high = s.a, s.b
	local yLow, yHigh = Heightmap.height(s.a.x, s.a.z), Heightmap.height(s.b.x, s.b.z)
	if yHigh < yLow then
		low, high, yLow, yHigh = s.b, s.a, yHigh, yLow
	end
	local rise = yHigh - yLow
	local length = math.sqrt((high.x - low.x) ^ 2 + (high.z - low.z) ^ 2)
	-- Local frame: origin on the low end's ground, +Z (Greybox's climbing direction) towards the high end.
	local origin = CFrame.lookAt(Vector3.new(low.x, yLow, low.z), Vector3.new(high.x, yLow, high.z))
		* CFrame.Angles(0, math.pi, 0)
	local model = Instance.new("Model")
	model.Name = `Stairs{index}`

	local boxes, run = Greybox.stairs(rise, s.width)
	-- One tread or landing: solid from its top down to the ground under it, the terrain above it cleared.
	local function solid(name: string, cz: number, sz: number, top: number)
		local at = origin * Vector3.new(0, 0, cz)
		local bottom = math.min(yLow, Heightmap.height(at.X, at.Z)) - 1
		block(
			model,
			name,
			Vector3.new(s.width, top - bottom, sz),
			origin.Rotation + Vector3.new(at.X, (top + bottom) / 2, at.Z),
			PLANK,
			Enum.Material.WoodPlanks
		)
		TerrainBuilder.clear(
			origin.Rotation + Vector3.new(at.X, top + CARVE_HEIGHT / 2, at.Z),
			Vector3.new(s.width, CARVE_HEIGHT, sz)
		)
	end
	for _, b in boxes do
		solid(b.name, b.cz, b.sz, yLow + b.cy + b.sy / 2)
	end
	if run < length then
		solid("TopLanding", (run + length) / 2, length - run, yHigh)
	end
	model.Parent = parent
end

-- The plank landings where one flight ends and the next one climbs on at an angle (Greybox.junctions), closing the
-- gap at the outside of the bend.
local function junctionLandings(parent: Instance)
	local flights = {}
	for _, s in Paths.BUILT do
		if s.kind == "stairs" then
			table.insert(flights, s)
		end
	end
	for _, l in Greybox.junctions(flights, Heightmap.height) do
		local reach = math.max(l.width, l.depth) / 2
		local bottom = groundUnder(l.x, l.z, reach, reach) - 1
		local turn = CFrame.lookAt(Vector3.zero, Vector3.new(l.dx, 0, l.dz))
		block(
			parent,
			"JunctionLanding",
			Vector3.new(l.width, l.top - bottom, l.depth),
			turn + Vector3.new(l.x, (l.top + bottom) / 2, l.z),
			PLANK,
			Enum.Material.WoodPlanks
		)
		TerrainBuilder.clear(
			turn + Vector3.new(l.x, l.top + CARVE_HEIGHT / 2, l.z),
			Vector3.new(l.width, CARVE_HEIGHT, l.depth)
		)
	end
end

-- The built network's flights (Paths.BUILT's stairs legs): every other leg is painted into the terrain by
-- TerrainBuilder, and a wet run is carried by a bridge site's deck.
local function buildPaths(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Paths"
	for index, s in Paths.BUILT do
		if s.kind == "stairs" then
			flight(folder, s, index)
		end
	end
	junctionLandings(folder)
	folder.Parent = parent
end

-- The drop-off zone at the loop's -Z apex: sloped flush to terrain so arriving cars stop cleanly on it.
local function buildDropOff(parent: Instance)
	local pieces = Entrance.padParts()
	local zone = placeEntrancePiece(parent, pieces[1], CFrame.identity)
	for i = 2, #pieces do
		placeEntrancePiece(parent, pieces[i], CFrame.identity)
	end
	CampBuilder.label("Drop-off", zone, 4, nil, nil, 46)
end

-- The boundary fence: a low rail on posts along Boundary.POLYGON, walked through, open across paths and parking.
local function buildFence(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Fence"
	local function onPath(x: number, z: number): boolean
		for _, s in Paths.SEGMENTS do
			if Paths.pointToSegment(x, z, s.a, s.b) <= s.width / 2 + 2 then
				return true
			end
		end
		return false
	end
	local pb = Entrance.PARKING_BOUNDS
	local function inParking(x: number, z: number): boolean
		return x >= pb.xMin and x <= pb.xMax and z >= pb.zMin and z <= pb.zMax
	end
	local placedPost: { [string]: boolean } = {}
	local function fencePost(x: number, z: number)
		local key = `{math.round(x * 10)},{math.round(z * 10)}`
		if not placedPost[key] then
			placedPost[key] = true
			post(folder, "FencePost", x, z, Heightmap.height(x, z) + FENCE_HEIGHT, 0.6, WOOD, false)
		end
	end
	local poly = Boundary.POLYGON
	for i, a in poly do
		local b = poly[i % #poly + 1]
		local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) / FENCE_SPAN))
		local prevDrawn = false
		for k = 0, n - 1 do
			local x0, z0 = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
			local x1, z1 = a.x + (b.x - a.x) * (k + 1) / n, a.z + (b.z - a.z) * (k + 1) / n
			local mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
			if not onPath(mx, mz) and not inParking(mx, mz) then
				local y0, y1 = Heightmap.height(x0, z0), Heightmap.height(x1, z1)
				fencePost(x0, z0)
				bar(
					folder,
					"FenceRail",
					Vector3.new(x0, y0 + FENCE_HEIGHT - 0.5, z0),
					Vector3.new(x1, y1 + FENCE_HEIGHT - 0.5, z1),
					0.4,
					0.4,
					WOOD,
					Enum.Material.Wood,
					false
				)
				prevDrawn = true
			else
				if prevDrawn then
					fencePost(x0, z0)
				end
				prevDrawn = false
			end
		end
		if prevDrawn then
			fencePost(b.x, b.z)
		end
	end
	folder.Parent = parent
end

-- The world's own Decor props (lamp posts, trail maps), each lamp with a warm light at its lantern that
-- DayClock switches by its tag.
local function buildProps(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Props"
	for _, e in Decor.world() do
		standProp(folder, e)
		if e.kind == "lampPost" then
			local art = WorldArt.PROPS.lampPost
			local lantern = CampBuilder.part({
				size = Vector3.one,
				cframe = CFrame.new(CampBuilder.ground(e, art.size.y * art.scale - LANTERN_DROP)),
				color = LAMP,
				collide = false,
				transparency = 1,
				name = "Lantern",
			}, folder)
			local light = Instance.new("PointLight")
			light.Color = LAMP
			light.Range = LANTERN_RANGE
			light.Brightness = LANTERN_BRIGHTNESS
			light.Enabled = false
			CollectionService:AddTag(light, "TrailLamp")
			light.Parent = lantern
		end
	end
	folder.Parent = parent
end

-- The north headwall waterfall, plunge pool, and wide mossy-boulder-lined inflow river cascading into Kettle Lake.
-- Terrain sculpting builds the organic rocky cliff (strictly west of the Stargazing Deck at x = +3..+33); animated
-- curved Beams render the falling water curtain; real Roblox Terrain water fills the widened inflow channel; and
-- WorldArt.ROCKS[1] mossy granite boulders frame the banks and bends.
local function buildWaterfall(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Waterfall"

	local wf = Heightmap.WATERFALL
	local pool = Heightmap.PLUNGE_POOL
	local terrain = Workspace.Terrain
	local foamColor = Color3.fromRGB(244, 251, 255)
	local waterCore = Color3.fromRGB(78, 192, 232)
	local waterLight = Color3.fromRGB(205, 242, 255)

	-- Sculpt organic rocky headwall cliff into Terrain (strictly west of x = +1 so Stargazing Deck stays clear).
	local mounds = {
		{ -24, 64, -264, 13 }, -- left cliff flank
		{ -22, 72, -272, 12 }, -- left upper crest
		{ -6, 63, -264, 7 }, -- right cliff flank (max x = +1, clear of Stargazing Deck)
		{ -6, 70, -271, 7 }, -- right upper crest
		{ -14, 66, -274, 14 }, -- rear backing lower
		{ -14, 73, -278, 12 }, -- rear backing upper
	}
	for _, m in mounds do
		terrain:FillBall(Vector3.new(m[1], m[2], m[3]), m[4], Enum.Material.Rock)
	end

	-- Invisible attachment anchors for the curved animated waterfall Beams.
	local topAnchor = CampBuilder.part({
		size = Vector3.one,
		cframe = CFrame.new(wf.x, wf.topY - 1.5, -261),
		color = waterCore,
		collide = false,
		transparency = 1,
		name = "WaterfallTop",
	}, folder)
	local botAnchor = CampBuilder.part({
		size = Vector3.one,
		cframe = CFrame.new(wf.x, wf.poolY - 0.3, -245),
		color = waterCore,
		collide = false,
		transparency = 1,
		name = "WaterfallBottom",
	}, folder)

	local attTop = Instance.new("Attachment")
	attTop.Orientation = Vector3.new(0, 0, 0)
	attTop.Parent = topAnchor
	local attBot = Instance.new("Attachment")
	attBot.Orientation = Vector3.new(0, 0, 0)
	attBot.Parent = botAnchor

	local function fallBeam(
		name: string,
		w0: number,
		w1: number,
		c0: Color3,
		c1: Color3,
		transp: number,
		speed: number,
		faceCamera: boolean
	)
		local beam = Instance.new("Beam")
		beam.Name = name
		beam.Attachment0 = attTop
		beam.Attachment1 = attBot
		beam.Texture = "rbxasset://textures/particles/smoke_main.dds"
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 1.6
		beam.TextureSpeed = speed
		beam.LightEmission = 0.12
		beam.LightInfluence = 0.85
		beam.Segments = 16
		beam.CurveSize0 = 5
		beam.CurveSize1 = -3
		beam.Width0 = w0
		beam.Width1 = w1
		beam.Color = ColorSequence.new(c0, c1)
		beam.Transparency = NumberSequence.new(transp)
		beam.FaceCamera = faceCamera
		beam.Parent = folder
	end

	fallBeam("FallCurtain", 12, 16, waterCore, waterLight, 0.18, 2.4, false)
	fallBeam("FallVolume", 10, 14, Color3.fromRGB(140, 224, 248), Color3.fromRGB(240, 252, 255), 0.32, 2.9, true)
	fallBeam("FallCoreFoam", 5, 9, foamColor, foamColor, 0.35, 3.5, true)

	local function mistAt(
		name: string,
		pos: Vector3,
		rate: number,
		s0: number,
		s1: number,
		t0: number,
		sp0: number,
		sp1: number
	)
		local anchor = CampBuilder.part({
			size = Vector3.new(8, 1.5, 5),
			cframe = CFrame.new(pos),
			color = foamColor,
			collide = false,
			transparency = 1,
			name = name,
		}, folder)
		local em = Instance.new("ParticleEmitter")
		em.Color = ColorSequence.new(foamColor)
		em.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, s0),
			NumberSequenceKeypoint.new(0.55, (s0 + s1) / 2),
			NumberSequenceKeypoint.new(1, s1),
		})
		em.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, t0),
			NumberSequenceKeypoint.new(0.6, math.min(1, t0 + 0.22)),
			NumberSequenceKeypoint.new(1, 1),
		})
		em.Lifetime = NumberRange.new(1.2, 2.1)
		em.Rate = rate
		em.Speed = NumberRange.new(sp0, sp1)
		em.EmissionDirection = Enum.NormalId.Top
		em.SpreadAngle = Vector2.new(35, 35)
		em.Acceleration = Vector3.new(0, 1.5, 2)
		em.Parent = anchor
	end

	-- Plunge pool billowing mist and subtle white-water spray at the steep inflow drops.
	mistAt("WaterfallMist", Vector3.new(wf.x, wf.poolY + 0.7, -246), 26, 4, 12, 0.5, 5, 11)
	mistAt("RapidSpray1", Vector3.new(-13.5, 42.5, -230), 12, 2, 5, 0.55, 2, 5)
	mistAt("RapidSpray2", Vector3.new(-15.5, 31.5, -218), 12, 2, 5, 0.55, 2, 5)
	mistAt("RapidSpray3", Vector3.new(-48, 21, -141), 12, 2, 5, 0.55, 2, 5)

	-- Mossy granite boulders (WorldArt.ROCKS[1]) framing the plunge pool, banks, and main bends.
	local rockId = WorldArt.ROCKS[1]
	if rockId then
		local seed = 42
		local function rand(): number
			seed = (seed * 1664525 + 1013904223) % 4294967296
			return seed / 4294967296
		end

		local function placeBoulder(x: number, z: number, scale: number, sink: number)
			if x > -2 and z < -250 then
				return -- keep Stargazing Deck completely clear
			end
			local y = Heightmap.height(x, z) - sink
			local at = CFrame.new(x, y, z) * CFrame.Angles(0, rand() * math.pi * 2, 0)
			Art.stand(folder, "RiverBoulder", rockId, scale, at)
		end

		-- Frame the waterfall rim / plunge pool edges.
		for _, pt in { { -24, -248, 1.8 }, { -22, -236, 1.4 }, { 0, -244, 1.4 }, { 2, -234, 1.2 } } do
			placeBoulder(pt[1], pt[2], pt[3], 1.2)
		end

		-- Frame both banks along the widened inflow river.
		local samples = Heightmap.inflowSamples(12)
		for i = 1, #samples - 1 do
			local a, b = samples[i], samples[i + 1]
			local dir = Vector3.new(b.x - a.x, 0, b.z - a.z)
			if dir.Magnitude > 0.1 then
				local right = dir.Unit:Cross(Vector3.yAxis)
				for _, side in { -1, 1 } do
					local dist = a.half + 2.5 + rand() * 3.0
					local bx = a.x + right.X * side * dist
					local bz = a.z + right.Z * side * dist
					placeBoulder(bx, bz, 1.1 + rand() * 0.9, 1.0)
				end
			end
		end

		-- A few mossy stepping boulders partway into the wide channel at bends.
		for _, m in { { -16, -206, 1.05 }, { -32, -162, 0.95 }, { -46, -142, 1.15 } } do
			placeBoulder(m[1], m[2], m[3], 0.9)
		end
	end

	-- Keep pool referenced for clarity (plunge water is filled by TerrainBuilder).
	local _ = pool
	folder.Parent = parent
end

-- Backcountry landmarks outside the fence: a stone cairn and its name.
local function buildLandmarks(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Landmarks"
	for _, landmark in Sites.LANDMARKS do
		local cairn =
			post(folder, landmark.id, landmark.x, landmark.z, Heightmap.height(landmark.x, landmark.z) + 6, 2, STONE)
		cairn.Material = Enum.Material.Slate
		CampBuilder.label(landmark.label, cairn, 5)
	end
	folder.Parent = parent
end

-- The player spawn at Sites.SPAWN on the flagpole green, facing -Z up main street into the camp.
local function buildSpawn(parent: Instance)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "CampSpawn"
	spawn.Anchored = true
	spawn.CanCollide = false
	spawn.Transparency = 1
	spawn.Size = Vector3.new(8, 1, 8)
	local _, high = groundUnder(Sites.SPAWN.x, Sites.SPAWN.z, 4, 4)
	spawn.CFrame = CFrame.new(Sites.SPAWN.x, high + 0.5, Sites.SPAWN.z)
	spawn.Neutral = true
	spawn.Parent = parent
end

-- Builds the whole world once and returns Workspace.Camp: Campers and Dynamic folders for CampService, the fixed
-- camp's Greybox folder, an empty Sites folder for CampService's lots and bought sites (CampBuilder.lot and
-- CampBuilder.site), the owner Sign and the CampSpawn. Yields while the terrain is written; the scenery keeps loading
-- in its own thread afterwards.
function CampBuilder.build(): Model
	local started = os.clock()
	-- A place made from Studio's Baseplate template keeps its Baseplate and its SpawnLocation. The valley
	-- replaces both.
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
	local greybox = Instance.new("Folder")
	greybox.Name = "Greybox"
	buildSites(greybox)
	buildPaths(greybox)
	buildDropOff(greybox)
	buildFence(greybox)
	buildProps(greybox)
	buildWaterfall(greybox)
	buildLandmarks(greybox)
	greybox.Parent = camp
	local lots = Instance.new("Folder")
	lots.Name = "Sites"
	lots.Parent = camp
	buildSign(camp)
	buildSpawn(camp)
	camp.Parent = Workspace

	local parts = 0
	for _, descendant in greybox:GetDescendants() do
		if descendant:IsA("BasePart") then
			parts += 1
		end
	end
	print(string.format("[World] built in %.2f s (%d greybox parts)", os.clock() - started, parts))
	return camp
end

return CampBuilder
