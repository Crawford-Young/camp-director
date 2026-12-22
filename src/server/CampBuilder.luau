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
local Decor = require(Shared:WaitForChild("Decor") :: ModuleScript)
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
local PLANK = Color3.fromRGB(168, 124, 80)
local FLOOR = Color3.fromRGB(150, 98, 56) -- a warm oak floor
local WALL = Color3.fromRGB(124, 84, 52) -- warm brown log walls and gables
local CORNER = Color3.fromRGB(84, 56, 34) -- the darker corner posts
local CEILING = Color3.fromRGB(232, 214, 186) -- a pale ceiling that throws the lights back down
local LAMP = Color3.fromRGB(255, 214, 160)
local FLOOR_CUT = 3 -- studs of terrain cut away below a shell floor's top
local ROOF = Color3.fromRGB(58, 94, 62) -- forest-green shingles
local STONE = Color3.fromRGB(128, 128, 122)
local PAINT = Color3.fromRGB(240, 240, 232)
local GRAVEL = Color3.fromRGB(150, 140, 124)
local TOY = Color3.fromRGB(245, 200, 60)
local FIRE = Color3.fromRGB(255, 140, 60)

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

-- A lamp post's lantern light this far under the top of its 12-tall mesh, and how far it reaches.
local LANTERN_DROP = 1.5
local LANTERN_RANGE = 24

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
	label: string,
	spec: Building,
	x: number,
	z: number,
	yaw: number,
	furniture: { Furniture.Piece }?,
	extras: { chimney: boolean?, porch: boolean? }?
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
			Enum.Material.Slate
		)
	end
	CampBuilder.label(label, parts.Roof, labelOver)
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
	local boothX = site.x + postX + ARCH_POST / 2 + 5 + booth.depth / 2 + Scale.WALL
	-- No porch: the booth's door wall stands 5 from the arch post, so its 6-wide doorway is clear to walk out of.
	building(parent, "Gatehouse", booth, boothX, site.z, math.pi / 2, nil, { porch = false })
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
	light.Brightness = 1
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

-- A waterfront site from Shared.Waterfront: every box a part (ladders climbable trusses), and for the waterslide its
-- chute, an 8-wide floor with side walls along each leg and a flat pad at each turn.
local function waterfront(site: Site, parent: Instance)
	local labelled: BasePart? = nil
	for _, q in Waterfront.PARTS do
		if q.site ~= site.id or q.name == "Chute" then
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
		end
		if q.deck and (labelled == nil or q.cy > labelled.Position.Y) then
			labelled = part
		end
	end
	if site.id == "waterslide" then
		local pts, half, wall = Waterfront.CHUTE.points, Waterfront.CHUTE.width / 2, Waterfront.CHUTE.wall
		for i = 2, #pts do
			local a, b =
				Vector3.new(pts[i - 1].x, pts[i - 1].y, pts[i - 1].z), Vector3.new(pts[i].x, pts[i].y, pts[i].z)
			local floor = bar(parent, "Chute", a, b, 2 * half, 0.5, SLIDE, Enum.Material.SmoothPlastic, true)
			for _, side in { -1, 1 } do
				local offset = floor.CFrame.RightVector * side * half + Vector3.new(0, wall / 2, 0)
				bar(parent, "ChuteWall", a + offset, b + offset, 0.4, wall, SLIDE, Enum.Material.SmoothPlastic, true)
			end
			if i < #pts then
				block(
					parent,
					"ChuteTurn",
					Vector3.new(2 * half, 0.5, 2 * half),
					CFrame.new(b),
					SLIDE,
					Enum.Material.SmoothPlastic
				)
			end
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
		local extras = { chimney = kind == "lodge" or kind == "messHall" }
		building(model, site.name, Scale.BUILDINGS[kind], site.x, site.z, site.yaw or 0, Furniture.forSite(id), extras)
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

-- An unbought site: a low outline of its pad on the ground, walked through, and its for-sale sign (Decor) facing the
-- trail, a post and board until the mesh replaces them, under its name and price. A Model named by the lot's id under
-- `parent`.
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

-- The world's own Decor props (lamp posts, trail maps), each lamp with a warm light at its lantern.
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
			light.Brightness = 1
			light.Parent = lantern
		end
	end
	folder.Parent = parent
end

-- The north headwall waterfall, three terraced flat alpine pools, two crisp rocky cascades, and wide rounded
-- mossy granite boulders (WorldArt.RIVER_BOULDER via Art.mesh). Zero FillBall spheres and zero sloped voxel water.
local function buildWaterfall(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Waterfall"

	local wf = Heightmap.WATERFALL
	local foamColor = Color3.fromRGB(244, 251, 255)
	local waterCore = Color3.fromRGB(78, 192, 232)
	local waterLight = Color3.fromRGB(205, 242, 255)

	local function makeCascade(
		name: string,
		from: Vector3,
		to: Vector3,
		w0: number,
		w1: number,
		layers: number,
		c0: number,
		c1: number
	)
		local span = to - from
		local horiz = Vector3.new(span.X, 0, span.Z)
		local fwd = if horiz.Magnitude > 0.01 then horiz.Unit else Vector3.new(0, 0, 1)
		local right = fwd:Cross(Vector3.yAxis).Unit
		local downDir = (span.Unit + Vector3.new(0, -0.5, 0)).Unit
		-- Beam flows along Attachment +X and spreads its width along +Y, so CFrame.fromMatrix keeps every curtain face-on.
		local topCF = CFrame.fromMatrix(from, fwd, right)
		local botCF = CFrame.fromMatrix(to, downDir, right)

		local specs = {
			{ 0.0, w0, w1, waterCore, waterLight, 0.14, 2.2 },
			{ 0.6, w0 * 0.82, w1 * 0.9, foamColor, Color3.fromRGB(232, 249, 255), 0.28, 3.0 },
		}
		for i = 1, math.min(layers, #specs) do
			local sp = specs[i]
			local off = fwd * sp[1]
			local topAnchor = CampBuilder.part({
				size = Vector3.one,
				cframe = topCF + off,
				color = waterCore,
				collide = false,
				transparency = 1,
				name = `{name}Top{i}`,
			}, folder)
			local botAnchor = CampBuilder.part({
				size = Vector3.one,
				cframe = botCF + off,
				color = waterCore,
				collide = false,
				transparency = 1,
				name = `{name}Bottom{i}`,
			}, folder)
			local attTop = Instance.new("Attachment")
			attTop.Parent = topAnchor
			local attBot = Instance.new("Attachment")
			attBot.Parent = botAnchor

			local beam = Instance.new("Beam")
			beam.Name = `{name}Beam{i}`
			beam.Attachment0 = attTop
			beam.Attachment1 = attBot
			beam.Texture = "rbxasset://textures/particles/smoke_main.dds"
			beam.TextureMode = Enum.TextureMode.Wrap
			beam.TextureLength = 4.5
			beam.TextureSpeed = sp[7]
			beam.LightEmission = 0.12
			beam.LightInfluence = 0.82
			beam.Segments = 16
			beam.CurveSize0 = c0
			beam.CurveSize1 = c1
			beam.Width0 = sp[2]
			beam.Width1 = sp[3]
			beam.Color = ColorSequence.new(sp[4], sp[5])
			beam.Transparency = NumberSequence.new(sp[6])
			beam.FaceCamera = false
			beam.Parent = folder
		end
	end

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
		em.Lifetime = NumberRange.new(1.2, 2.2)
		em.Rate = rate
		em.Speed = NumberRange.new(sp0, sp1)
		em.EmissionDirection = Enum.NormalId.Top
		em.SpreadAngle = Vector2.new(35, 35)
		em.Acceleration = Vector3.new(0, 1.5, 2)
		em.Parent = anchor
	end

	-- 1. Main headwall waterfall anchored straight into the granite cliff face -> flat Plunge Pool.
	local headY = Heightmap.height(wf.x, wf.z) - 1.0
	makeCascade(
		"HeadwallFall",
		Vector3.new(wf.x, headY, wf.z),
		Vector3.new(-14, wf.poolY - 0.2, -245),
		10,
		15,
		2,
		5,
		-5
	)
	mistAt("HeadwallMist", Vector3.new(-14, wf.poolY + 0.6, -245), 26, 4, 12, 0.5, 5, 11)

	-- 2. Upper gorge cascade bridging Plunge Pool's south lip -> Mid-Gorge Pool's north edge.
	makeCascade("UpperCascade", Vector3.new(-13, 54.1, -231), Vector3.new(-18, 28.4, -196), 12, 15, 2, 6, -5)
	mistAt("UpperMist", Vector3.new(-18, 29.0, -196), 16, 3, 7, 0.54, 3, 6)

	-- 3. Lower cove cascade bridging Mid-Gorge Pool's south lip -> Kettle Lake's north cove.
	makeCascade("LowerCascade", Vector3.new(-35, 28.6, -153), Vector3.new(-58, 15.9, -129), 13, 17, 2, 6, -5)
	mistAt("LowerMist", Vector3.new(-58, 16.5, -129), 18, 3.5, 8, 0.52, 3, 7)

	-- Weathered grey alpine granite boulders framing all three pools and flanking spillway lips (never blocking center flow).
	local boulder = WorldArt.RIVER_BOULDER
	if boulder and boulder.meshId > 0 then
		local seed = 42
		local function rand(): number
			seed = (seed * 1664525 + 1013904223) % 4294967296
			return seed / 4294967296
		end

		local function placeBoulder(x: number, z: number, sx: number, sy: number, sz: number, sink: number)
			if x > -2 and z < -250 then
				return -- keep Stargazing Deck completely clear
			end
			local y = Heightmap.height(x, z) - sink + sy * 0.5
			local cf = CFrame.new(x, y, z) * CFrame.Angles(0, rand() * math.pi * 2, 0)
			Art.mesh(folder, "RiverBoulder", boulder.meshId, boulder.textureId, Vector3.new(sx, sy, sz), cf)
		end

		-- Headwall plunge pool rim.
		for _, pt in
			{ { -26, -248, 12, 6, 9 }, { -22, -234, 9, 4.5, 7 }, { -1, -244, 10, 5, 8 }, { 1, -232, 8.5, 4.2, 6.5 } }
		do
			placeBoulder(pt[1], pt[2], pt[3], pt[4], pt[5], 1.6)
		end

		-- Flank both banks of the inflow pools and cascade spillways.
		local samples = Heightmap.inflowSamples(12)
		for i = 1, #samples - 1 do
			local a, b = samples[i], samples[i + 1]
			local dir = Vector3.new(b.x - a.x, 0, b.z - a.z)
			if dir.Magnitude > 0.1 then
				local right = dir.Unit:Cross(Vector3.yAxis)
				for _, side in { -1, 1 } do
					local dist = a.half + 2.8 + rand() * 3.0
					local bx = a.x + right.X * side * dist
					local bz = a.z + right.Z * side * dist
					placeBoulder(bx, bz, 7 + rand() * 6, 3.5 + rand() * 3, 5 + rand() * 5, 1.2)
				end
			end
		end

		-- Spillway flank boulders (clear of center cascade lanes).
		for _, m in
			{
				{ -4, -220, 8, 4.2, 6.5 },
				{ -24, -214, 8.5, 4.5, 7 },
				{ -25, -154, 8, 4, 6.5 },
				{ -46, -150, 9, 4.5, 7 },
			}
		do
			placeBoulder(m[1], m[2], m[3], m[4], m[5], 1.2)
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
