--!strict
-- Builds the world at server start: the valley (TerrainBuilder), the sky (Sky), the scattered trees and rocks
-- (Scenery) and the camp's static walk-in greybox at a person's scale. World coordinates in studs: +Z is the
-- valley mouth with the entrance arch, -Z the headwall and the summit; -X holds the athletics and the lake, +X
-- the cabin terraces. Every position comes from Shared.Sites and Shared.Paths, every height from
-- Shared.Heightmap (a site's pad is flat at its dataset y), every size from Shared.Scale and Shared.Greybox.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Boundary = require(Shared:WaitForChild("Boundary") :: ModuleScript)
local Greybox = require(Shared:WaitForChild("Greybox") :: ModuleScript)
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Lots = require(Shared:WaitForChild("Lots") :: ModuleScript)
local Paths = require(Shared:WaitForChild("Paths") :: ModuleScript)
local Props = require(Shared:WaitForChild("Props") :: ModuleScript)
local Scale = require(Shared:WaitForChild("Scale") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)

local Scenery = require(script.Parent:WaitForChild("Scenery") :: ModuleScript)
local Sky = require(script.Parent:WaitForChild("Sky") :: ModuleScript)
local TerrainBuilder = require(script.Parent:WaitForChild("TerrainBuilder") :: ModuleScript)

local CampBuilder = {}

type Box = { name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number }
type Point = { x: number, z: number }
type Site = {
	id: string,
	label: string,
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
local PLANK = Color3.fromRGB(168, 124, 80)
local FLOOR = Color3.fromRGB(140, 104, 70)
local ROOF = Color3.fromRGB(112, 56, 44)
local STONE = Color3.fromRGB(128, 128, 122)
local PAINT = Color3.fromRGB(240, 240, 232)
local GRAVEL = Color3.fromRGB(150, 140, 124)
local TOY = Color3.fromRGB(245, 200, 60)

-- Ground strips: thin, walked through (CanCollide false), each kind a hair higher so crossings don't flicker.
local STRIPS: { [string]: { color: Color3, material: Enum.Material, lift: number } } = {
	road = { color = Color3.fromRGB(72, 72, 76), material = Enum.Material.Asphalt, lift = 0.3 },
	drive = { color = GRAVEL, material = Enum.Material.Pebble, lift = 0.32 },
	street = { color = Color3.fromRGB(150, 112, 74), material = Enum.Material.Ground, lift = 0.34 },
	path = { color = Color3.fromRGB(162, 124, 84), material = Enum.Material.Ground, lift = 0.36 },
}
local STRIP_THICKNESS = 0.4
local PIECE = 12 -- longest straight piece of a ground strip, so it bends with the ground
local WET_STEP = 2 -- studs between water checks along a path; the creek channel is wider
local DECK_LIFT = 0.3 -- a deck's top above the ground it starts from: a step any character takes
local RAIL_HEIGHT = 3.5
local FENCE_SPAN = 20
local FENCE_HEIGHT = 3
local CARVE_HEIGHT = 12 -- terrain headroom cleared above every stairs tread and landing

-- The entrance arch spans the 24-stud county road with room for #12's cars: 28 wide and 17 tall clear.
local ARCH_CLEAR_WIDTH = 28
local ARCH_CLEAR_HEIGHT = 17
local ARCH_POST = 2

-- An empty lot: its pad outlined by a line LOT_LINE.X wide and .Y thick just above the pad, and a sign post
-- SIGN_HEIGHT tall.
local LOT_LINE = Vector2.new(0.5, 0.1)
local LOT_LINE_LIFT = 0.1
local SIGN_HEIGHT = 5
local HIGH_DIVE_TOP = Heightmap.LAKE_WATER_Y + 10 -- the high dive platform stands 10 over the lake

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
	elseif name == "Roof" then
		return ROOF, Enum.Material.Slate
	elseif string.sub(name, 1, 4) == "Post" then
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

-- A walk-in building (or an open pavilion) centred on (x, z), its door (local -Z) turned by `yaw`, its floor top
-- on the highest ground under it and a foundation filling down to the lowest, so no slope leaves a gap.
local function building(parent: Instance, label: string, spec: Building, x: number, z: number, yaw: number)
	local wall = Scale.WALL
	local footW = if spec.open then spec.width else spec.width + 2 * wall
	local footD = if spec.open then spec.depth else spec.depth + 2 * wall
	local turned = math.abs(math.sin(yaw)) > 0.7
	local low, high = groundUnder(x, z, (if turned then footD else footW) / 2, (if turned then footW else footD) / 2)
	local origin = CFrame.new(x, high, z) * CFrame.Angles(0, yaw, 0)
	local boxes: { Box } = if spec.open
		then Greybox.pavilion(spec.width, spec.depth, spec.ceiling)
		else Greybox.building(spec.width, spec.depth, spec.ceiling, spec.door)
	local parts = place(parent, boxes, origin)
	if high - low > 0.05 then
		-- From a stud under the lowest ground up to the floor's underside.
		local bottom, top = low - 1, high - wall
		block(
			parent,
			"Foundation",
			Vector3.new(footW, top - bottom, footD),
			origin.Rotation + Vector3.new(x, (top + bottom) / 2, z),
			STONE,
			Enum.Material.Slate
		)
	end
	CampBuilder.label(label, parts.Roof, 4)
end

-- Sites -----------------------------------------------------------------------------------------------------------

-- The arch over the county road and the gatehouse booth just east of it, its door facing the road.
local function entranceArch(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local beamBottom = y + ARCH_CLEAR_HEIGHT
	local postX = ARCH_CLEAR_WIDTH / 2 + ARCH_POST / 2
	for _, side in { -1, 1 } do
		post(parent, "ArchPost", site.x + side * postX, site.z, beamBottom + ARCH_POST, ARCH_POST, WOOD)
	end
	block(
		parent,
		"ArchBeam",
		Vector3.new(ARCH_CLEAR_WIDTH + 4 * ARCH_POST, ARCH_POST, ARCH_POST),
		CFrame.new(site.x, beamBottom + ARCH_POST / 2, site.z),
		WOOD,
		Enum.Material.Wood
	)
	local booth: Building = Scale.BUILDINGS.gatehouse
	local boothX = site.x + postX + ARCH_POST / 2 + 1 + booth.depth / 2 + Scale.WALL
	building(parent, "Gatehouse", booth, boothX, site.z, math.pi / 2)
end

-- The owner sign stands on the arch's beam, facing arriving cars. CampService finds Camp.Sign's OwnerLabel.
local function buildSign(parent: Instance)
	local sign = Instance.new("Model")
	sign.Name = "Sign"
	local beamTop = Heightmap.height(Sites.GATE.x, Sites.GATE.z) + ARCH_CLEAR_HEIGHT + ARCH_POST
	local board = block(
		sign,
		"Board",
		Vector3.new(22, 4, 0.6),
		CFrame.new(Sites.GATE.x, beamTop + 2, Sites.GATE.z),
		WOOD,
		Enum.Material.Wood
	)
	CampBuilder.label("Free camp", board, 0, 50).Name = "OwnerLabel"
	sign.Parent = parent
end

local function parkingBay(site: Site, parent: Instance)
	local bay = slab(parent, "ParkingBay", site.x, site.z, site.w, site.d, 0.3, GRAVEL, Enum.Material.Pebble)
	-- Three stalls deep along z, an aisle down the west side.
	for k = 0, 3 do
		local z = site.z - site.d / 2 + 0.5 + (site.d - 1) * k / 3
		slab(parent, "StallLine", site.x + 3, z, site.w - 6, 0.5, 0.32, PAINT, Enum.Material.SmoothPlastic)
	end
	CampBuilder.label("Parking", bay, 4)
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

-- The bridge sites over the creek: a path's wet run under one is carried by its deck, not an auto footbridge.
local BRIDGES: { Site } = {}
for _, site in Sites.all() do
	if site.kind == "bridge" then
		table.insert(BRIDGES, site)
	end
end

local function underBridge(x: number, z: number): boolean
	for _, b in BRIDGES do
		if math.abs(x - b.x) <= b.w / 2 and math.abs(z - b.z) <= b.d / 2 then
			return true
		end
	end
	return false
end

-- A bridge site's footbridge along x across its span (w), site.d wide, each end on the bank above the water.
local function bridgeDeck(site: Site, parent: Instance)
	local surface = Heightmap.water(site.x, site.z) or Heightmap.height(site.x, site.z)
	local function bank(x: number): Vector3
		return Vector3.new(x, math.max(Heightmap.height(x, site.z), surface + 0.5) + DECK_LIFT, site.z)
	end
	local deck = footbridge(parent, bank(site.x - site.w / 2), bank(site.x + site.w / 2), site.d)
	CampBuilder.label(site.label, deck, 5)
end

-- Pole, bell post and map board on the green's west side, clear of main street (x = 0) and the spawn (east).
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
	post(parent, "BellPost", x, site.z + 10, y + 8, 1, WOOD)
	CampBuilder.part({
		size = Vector3.new(1.6, 1.6, 1.6),
		cframe = CFrame.new(x + 1.2, y + 7, site.z + 10),
		color = TOY,
		material = Enum.Material.Metal,
		shape = Enum.PartType.Ball,
		collide = false,
		name = "Bell",
	}, parent)
	for _, side in { -1, 1 } do
		post(parent, "MapPost", x + side * 3.5, site.z - 10, y + 6, 0.5, WOOD)
	end
	local map = block(
		parent,
		"MapBoard",
		Vector3.new(8, 5, 0.4),
		CFrame.new(x, y + 4.5, site.z - 10),
		PLANK,
		Enum.Material.WoodPlanks
	)
	CampBuilder.label("Camp Map", map, 4, 30)
	CampBuilder.label(site.label, pole, 18)
end

-- Low log seats around an open middle with the fire pit, gaps between them to walk in.
local function campfireRing(site: Site, parent: Instance)
	local y = Heightmap.height(site.x, site.z)
	local centre = CFrame.new(site.x, y, site.z)
	for _, p in Props.at(site.id) do
		local cf = CFrame.new(p.x, y + 0.6, p.z) * CFrame.Angles(0, p.yaw, 0)
		block(parent, p.name, Vector3.new(p.sx, 1.2, p.sz), cf, WOOD, Enum.Material.Wood)
	end
	cylinder(parent, "FirePit", 0.6, 5, centre * CFrame.new(0, 0.3, 0) * UPRIGHT, STONE)
	local embers = block(
		parent,
		"Embers",
		Vector3.new(2, 0.4, 2),
		centre * CFrame.new(0, 0.5, 0),
		Color3.fromRGB(255, 120, 40),
		Enum.Material.Neon,
		false
	)
	CampBuilder.label(site.label, embers, 6)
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
	CampBuilder.label(site.label, pitch, 6)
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
	CampBuilder.label(site.label, court, 6)
end

-- The open pavilion (Scale's 54 x 84) with a hoop at each end.
local function basketballPavilion(site: Site, parent: Instance)
	building(parent, site.label, Scale.BUILDINGS.pavilion, site.x, site.z, 0)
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

-- Arts & crafts: the pavilion's posts and roof on its own pad.
local function artsCrafts(site: Site, parent: Instance)
	local spec: Building = { width = site.w, depth = site.d, ceiling = Scale.BUILDINGS.pavilion.ceiling, open = true }
	building(parent, site.label, spec, site.x, site.z, 0)
end

-- The H-dock: two arms along z at the dataset's deck height joined by a crossbar that reaches the shore at the
-- trail's end, pilings to the bed, a low dive off the outer arm and a float line closing the crib between the arms.
local function waterfrontDock(site: Site, parent: Instance)
	local top = site.y
	local deck = top - 0.5
	local south, north = site.z - site.d / 2, site.z + site.d / 2
	local outer, inner = site.x - 12, site.x + 2
	for _, x in { outer, inner } do
		block(parent, "Arm", Vector3.new(4, 1, site.d), CFrame.new(x, deck, site.z), PLANK, Enum.Material.WoodPlanks)
		for _, z in { south + 1, north - 1 } do
			post(parent, "Piling", x, z, top - 1, 1, WOOD)
		end
	end
	local crossbar = bar(
		parent,
		"Crossbar",
		Vector3.new(outer - 2, deck, site.z),
		Vector3.new(site.x + 11, deck, site.z),
		4,
		1,
		PLANK,
		Enum.Material.WoodPlanks,
		true
	)
	block(
		parent,
		"LowDive",
		Vector3.new(2, 0.4, 6),
		CFrame.new(outer, top + 0.1, south - 3),
		PAINT,
		Enum.Material.SmoothPlastic
	)
	bar(
		parent,
		"CribLine",
		Vector3.new(outer, Heightmap.LAKE_WATER_Y + 0.2, south),
		Vector3.new(inner, Heightmap.LAKE_WATER_Y + 0.2, south),
		0.4,
		0.4,
		TOY,
		Enum.Material.SmoothPlastic,
		false
	)
	CampBuilder.label(site.label, crossbar, 5)
end

-- A tower in the lake: legs to the bed, a platform 10 over the water with a board reaching +Z, and a Greybox
-- flight up its -Z side from a swim-up deck a stud over the water.
local function highDive(site: Site, parent: Instance)
	local base = Heightmap.LAKE_WATER_Y + 1
	for _, u in { -3.5, 3.5 } do
		for _, v in { -3.5, 3.5 } do
			post(parent, "Leg", site.x + u, site.z + v, HIGH_DIVE_TOP - 1, 1, WOOD)
		end
	end
	local platform = block(
		parent,
		"Platform",
		Vector3.new(8, 1, 8),
		CFrame.new(site.x, HIGH_DIVE_TOP - 0.5, site.z),
		PLANK,
		Enum.Material.WoodPlanks
	)
	block(
		parent,
		"Board",
		Vector3.new(2, 0.4, 8),
		CFrame.new(site.x, HIGH_DIVE_TOP - 0.2, site.z + 8),
		PAINT,
		Enum.Material.SmoothPlastic
	)
	local boxes, run = Greybox.stairs(HIGH_DIVE_TOP - base, 4)
	local foot = site.z - 4 - run
	place(parent, boxes, CFrame.new(site.x, base, foot))
	block(
		parent,
		"SwimDeck",
		Vector3.new(6, 1, 4),
		CFrame.new(site.x, base - 0.5, foot - 2),
		PLANK,
		Enum.Material.WoodPlanks
	)
	CampBuilder.label(site.label, platform, 5)
end

local function waterBlob(site: Site, parent: Instance)
	local at = CFrame.new(site.x, Heightmap.LAKE_WATER_Y + 1, site.z)
	cylinder(parent, "Blob", site.d, 5, at * CFrame.Angles(0, math.pi / 2, 0), TOY)
	local float = block(parent, "Marker", Vector3.new(1, 1, 1), at, TOY, Enum.Material.SmoothPlastic, false)
	float.Transparency = 1
	CampBuilder.label(site.label, float, 5)
end

-- A tower marker on the south end and a chute running north into the water.
local function waterslide(site: Site, parent: Instance)
	local towerZ = site.z - site.d / 2 + 4
	local top = site.y + 14
	local ground = Heightmap.height(site.x, towerZ)
	local tower = block(
		parent,
		"SlideTower",
		Vector3.new(6, top - ground + 1, 6),
		CFrame.new(site.x, (top + ground - 1) / 2, towerZ),
		Color3.fromRGB(60, 140, 200),
		Enum.Material.SmoothPlastic,
		false
	)
	bar(
		parent,
		"Chute",
		Vector3.new(site.x, top, towerZ + 3),
		Vector3.new(site.x, Heightmap.LAKE_WATER_Y + 0.5, site.z + site.d / 2),
		3,
		0.5,
		Color3.fromRGB(60, 140, 200),
		Enum.Material.SmoothPlastic,
		false
	)
	CampBuilder.label(site.label, tower, 4)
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
	CampBuilder.label(site.label, line, 6)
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
	CampBuilder.label(site.label, marker :: Part, 5)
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
	CampBuilder.label(site.label, centre, 5)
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
	CampBuilder.label(site.label, deck, 6)
end

-- Every non-building dataset site with something to stand on or look at, by id. The stair sites are Paths'
-- flights; the spawn and the buy pads are built by buildSpawn and CampService.
local OPEN_SITES: { [string]: (Site, Instance) -> () } = {
	entrance_arch = entranceArch,
	parking_bay = parkingBay,
	welcome_bridge = bridgeDeck,
	creek_bridge_upper = bridgeDeck,
	flagpole_green = flagpoleGreen,
	campfire_ring = campfireRing,
	soccer_pitch = soccerPitch,
	tennis_court = tennisCourt,
	basketball_pavilion = basketballPavilion,
	arts_crafts = artsCrafts,
	waterfront_dock = waterfrontDock,
	high_dive = highDive,
	water_blob = waterBlob,
	waterslide = waterslide,
	archery = archery,
	hammocks = hammockGrove,
	guitar_clearing = guitarClearing,
	stargazing = stargazing,
}

local SITES: { [string]: Site } = {}
for _, site in Sites.all() do
	SITES[site.id] = site
end

-- Builds one site's shell, pavilion or props into a Model named by its id under `parent`, or nothing when the
-- site has none (the stairs, the spawn and the buy pads). The fixed camp at start and every purchase use it.
function CampBuilder.site(id: string, parent: Instance): Model?
	local site = SITES[id]
	local kind = Sites.shellKind(id)
	local open = OPEN_SITES[id]
	if not (kind or open) then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = id
	if kind then
		building(model, site.label, Scale.BUILDINGS[kind], site.x, site.z, site.yaw or 0)
	end
	if open then
		open(site, model)
	end
	model.Parent = parent
	return model
end

-- An unbought site: a low outline of its pad on the ground, walked through, and a for-sale sign post beside the
-- trail. A Model named by the lot's id under `parent`.
function CampBuilder.lot(lot: Lots.Lot, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = lot.id
	local y = lot.y + LOT_LINE_LIFT
	for _, side in { -1, 1 } do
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
	local x, z = lot.sign.x, lot.sign.z
	local ground = Heightmap.height(x, z)
	post(model, "SignPost", x, z, ground + SIGN_HEIGHT, 0.5, WOOD)
	local board = block(
		model,
		"SignBoard",
		Vector3.new(4, 2.5, 0.3),
		CFrame.new(x, ground + SIGN_HEIGHT - 1.5, z),
		PAINT,
		Enum.Material.Wood,
		false
	)
	CampBuilder.label(lot.text, board, 3, 44)
	model.Parent = parent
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

-- A walked segment as ground strip pieces tilted with the ground; a run of pieces over water becomes a
-- footbridge whose ends rest on the dry ground either side, above the water, unless a bridge site's deck spans it.
local function groundStrip(parent: Instance, s: Segment)
	local style = STRIPS[s.kind] or STRIPS.path
	local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
	local length = math.sqrt(dx * dx + dz * dz)
	local n = math.max(1, math.ceil(length / PIECE))
	local function at(t: number): (number, number)
		return s.a.x + dx * t, s.a.z + dz * t
	end

	-- Per piece: the highest water surface along it, or false when it stays dry.
	local wet: { number | false } = table.create(n)
	local samples = math.max(1, math.ceil(length / n / WET_STEP))
	for k = 1, n do
		local surface: number | false = false
		for m = 0, samples do
			local x, z = at((k - 1 + m / samples) / n)
			local water = Heightmap.water(x, z)
			if water then
				surface = math.max(surface or water, water)
			end
		end
		wet[k] = surface
	end

	local k = 1
	while k <= n do
		local surface = wet[k]
		if surface then
			local j = k
			while j < n and wet[j + 1] do
				j += 1
				surface = math.max(surface, wet[j] :: number)
			end
			local x0, z0 = at((k - 1) / n)
			local x1, z1 = at(j / n)
			local y0 = math.max(Heightmap.height(x0, z0), surface + 0.5) + DECK_LIFT
			local y1 = math.max(Heightmap.height(x1, z1), surface + 0.5) + DECK_LIFT
			if not underBridge((x0 + x1) / 2, (z0 + z1) / 2) then
				footbridge(parent, Vector3.new(x0, y0, z0), Vector3.new(x1, y1, z1), s.width + 2)
			end
			k = j + 1
		else
			local x0, z0 = at((k - 1) / n)
			local x1, z1 = at(k / n)
			local drop = style.lift - STRIP_THICKNESS / 2
			local from = Vector3.new(x0, Heightmap.height(x0, z0) + drop, z0)
			local to = Vector3.new(x1, Heightmap.height(x1, z1) + drop, z1)
			block(
				parent,
				s.kind,
				Vector3.new(s.width, STRIP_THICKNESS, (to - from).Magnitude + 0.5),
				CFrame.lookAt((from + to) / 2, to),
				style.color,
				style.material,
				false
			)
			k += 1
		end
	end
end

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

-- The built network: Paths.BUILT, cut out of the walk-in shells and with a stub to every door. A flight left with
-- under half a step to climb is laid as a path strip.
local function buildPaths(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Paths"
	for index, s in Paths.BUILT do
		local rise = math.abs(Heightmap.height(s.b.x, s.b.z) - Heightmap.height(s.a.x, s.a.z))
		if s.kind == "stairs" and rise >= Scale.STEP_RISE / 2 then
			flight(folder, s, index)
		else
			groundStrip(folder, s)
		end
	end
	folder.Parent = parent
end

-- The drop-off zone at the loop's -Z apex: arriving cars stop on its painted box.
local function buildDropOff(parent: Instance)
	local at = Paths.DROP_OFF
	local zone = slab(parent, "DropOff", at.x, at.z, 12, 14, 0.4, PAINT, Enum.Material.SmoothPlastic)
	zone.Transparency = 0.4
	CampBuilder.label("Drop-off", zone, 4)
end

-- The boundary fence: a low rail on posts along Boundary.POLYGON, walked through, open where a path crosses it.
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
	local poly = Boundary.POLYGON
	for i, a in poly do
		local b = poly[i % #poly + 1]
		local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) / FENCE_SPAN))
		for k = 0, n - 1 do
			local x0, z0 = a.x + (b.x - a.x) * k / n, a.z + (b.z - a.z) * k / n
			local x1, z1 = a.x + (b.x - a.x) * (k + 1) / n, a.z + (b.z - a.z) * (k + 1) / n
			if not onPath((x0 + x1) / 2, (z0 + z1) / 2) then
				local y0, y1 = Heightmap.height(x0, z0), Heightmap.height(x1, z1)
				post(folder, "FencePost", x0, z0, y0 + FENCE_HEIGHT, 0.6, WOOD, false)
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
			end
		end
	end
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
