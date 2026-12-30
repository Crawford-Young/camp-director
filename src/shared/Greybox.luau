--!strict
-- Pure part lists for walk-in greybox buildings, open pavilions and stairs; CampBuilder turns each Box into a Part.

local Furniture = require("./Furniture")
local Scale = require("./Scale")

-- Centre and full size, axis-aligned, in the caller's local frame.
export type Box = { name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number }
-- A window opening's centre along its side wall: x the wall's inside face (-width / 2 or width / 2), z along it.
export type Window = { x: number, z: number }

local Greybox = {}

local POST = 1.5 -- pavilion post width
local POST_SPACING = 14 -- at most this far between pavilion posts along an edge
local SILL = 4 -- a window's sill over the floor
local WINDOW = 4 -- a window's width and height
local WINDOW_EVERY = 10 -- one window per this much side wall, at least one
local PIER = 1 -- the least wall between two windows, and between a window and the room's corner
local PANE = 0.2 -- a lit window pane's thickness
local AGAINST = 1 -- a piece this near a side wall stands against its windows
local CEILING = 0.25 -- the ceiling lining under the roof
local HUNG = 11 -- a lamp under a high ceiling hangs this high, over the bunks
local CORD = 0.15
local BALCONY = 10.75 -- a balcony's floor top over the lodge's, clear of the door head
local BALCONY_FLOOR = 0.5
local RAIL = 3 -- a balcony's rail over its floor
local BALUSTER_EVERY = 3
local LIGHT_SPACING = 20 -- at most this far between ceiling lights each way

Greybox.LIGHT_RANGE = 30
Greybox.ROW = 7 -- from one row of windows' sill to the next

local function box(name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number): Box
	return { name = name, cx = cx, cy = cy, cz = cz, sx = sx, sy = sy, sz = sz }
end

-- Window centres along a side wall of inside length `depth`: one per WINDOW_EVERY, evenly spaced.
local function windowCentres(depth: number): { number }
	local n = math.max(1, math.floor(depth / WINDOW_EVERY))
	local out = {}
	for i = 1, n do
		table.insert(out, -depth / 2 + depth * (i - 0.5) / n)
	end
	return out
end

-- True when `p` is taller than the sill and stands within AGAINST of the side wall at `x` across a window at `z`.
local function blocks(p: Furniture.Piece, x: number, z: number): boolean
	return p.sy > SILL + 1e-9
		and p.cx * x > 0
		and math.abs(x) - (math.abs(p.cx) + p.sx / 2) < AGAINST
		and math.abs(p.cz - z) < (p.sz + WINDOW) / 2 - 1e-9
end

-- The side-wall windows of a `width` x `depth` room, each wall's in ascending z: one per WINDOW_EVERY of the wall,
-- evenly spaced. One that a piece of `furniture` (in building()'s frame) taller than the sill stands against slides
-- along the wall to the nearest place clear of the furniture and the other windows; with none, the wall is solid there.
function Greybox.windows(width: number, depth: number, furniture: { Furniture.Piece }?): { Window }
	local pieces = furniture or {}
	local out: { Window } = {}
	for _, x in { -width / 2, width / 2 } do
		local placed: { number } = {}
		local function clear(z: number): boolean
			for _, p in pieces do
				if blocks(p, x, z) then
					return false
				end
			end
			for _, other in placed do
				if math.abs(z - other) < WINDOW + PIER - 1e-9 then
					return false
				end
			end
			return math.abs(z) <= depth / 2 - WINDOW / 2 - PIER + 1e-9
		end
		-- The windows that can stay do, before any other slides.
		local moved: { number } = {}
		for _, z in windowCentres(depth) do
			table.insert(if clear(z) then placed else moved, z)
		end
		for _, z in moved do
			local best: number? = nil
			for _, p in pieces do
				for _, side in { -1, 1 } do
					local to = p.cz + side * (p.sz + WINDOW) / 2
					if clear(to) and (best == nil or math.abs(to - z) < math.abs(best - z)) then
						best = to
					end
				end
			end
			if best then
				table.insert(placed, best)
			end
		end
		table.sort(placed)
		for _, z in placed do
			table.insert(out, { x = x, z = z })
		end
	end
	return out
end

-- A wall from `from` to `to` along its length and `height` tall, its windows' centres in each row (bottom row first,
-- each ascending): a strip under the first sills, a band between rows, a strip over the top window heads, and piers
-- between a row's windows. `add` places the piece spanning a..b along the wall and y0..y1 up.
local function wallWithWindows(
	from: number,
	to: number,
	height: number,
	rows: { { number } },
	add: (string, number, number, number, number) -> ()
)
	add("Sill", from, to, 0, SILL)
	add("Head", from, to, SILL + Greybox.ROW * (#rows - 1) + WINDOW, height)
	for r, centres in rows do
		local sill = SILL + Greybox.ROW * (r - 1)
		local head = sill + WINDOW
		if r > 1 then
			add(`Band{r}`, from, to, sill - Greybox.ROW + WINDOW, sill)
		end
		local row = if r == 1 then "" else `Row{r}`
		local at = from
		for i, c in centres do
			add(`{row}Pier{i}`, at, c - WINDOW / 2, sill, head)
			at = c + WINDOW / 2
		end
		add(`{row}PierEnd`, at, to, sill, head)
	end
end

-- Origin: centre of the interior at floor-top level (y = 0). The door wall faces -Z and has no window; each side
-- wall has a WINDOW square opening on a SILL per WINDOW_EVERY of its length, placed clear of the `furniture`
-- standing against it (Greybox.windows). A Ceiling lines the Roof deck inside; the walls run up to the deck.
-- `rows` puts that many rows of windows on the side walls, only the first moving for furniture, and `front` gives each
-- row of windows on the front wall its centres along x, the lower rows' clear of the door.
function Greybox.building(
	width: number,
	depth: number,
	ceiling: number,
	door: Scale.Door,
	furniture: { Furniture.Piece }?,
	rows: number?,
	front: { { number } }?
): { Box }
	local wall = Scale.WALL
	local gap = Scale.doorSize(door)
	assert(width >= gap.width + 2 and depth >= gap.width + 2, `a {width} x {depth} room is too small for its door`)
	assert(ceiling >= gap.height + 1, `ceiling {ceiling} must clear the {gap.height} door by 1`)
	assert(ceiling >= SILL + WINDOW + 1, `ceiling {ceiling} must clear the windows by 1`)
	local outerW, outerD = width + 2 * wall, depth + 2 * wall
	local frontZ = -depth / 2 - wall / 2
	local plate = ceiling + CEILING -- the walls' top: the Roof deck's underside
	local list = {
		box("Floor", 0, -wall / 2, 0, outerW, wall, outerD),
		box("WallBack", 0, plate / 2, depth / 2 + wall / 2, outerW, plate, wall),
	}
	-- The front wall either side of the door, and the lintel over it.
	local half = width / 2 + wall
	local pieces = {
		{ "WallFrontLeft", -half, -gap.width / 2, 0 },
		{ "WallFrontRight", gap.width / 2, half, 0 },
		{ "Lintel", -gap.width / 2, gap.width / 2, gap.height },
	}
	for _, piece in pieces do
		local name, from, to, base = piece[1] :: string, piece[2] :: number, piece[3] :: number, piece[4] :: number
		local function add(part: string, x0: number, x1: number, y0: number, y1: number)
			y0 = math.max(y0, base)
			if y1 > y0 then
				table.insert(list, box(name .. part, (x0 + x1) / 2, (y0 + y1) / 2, frontZ, x1 - x0, y1 - y0, wall))
			end
		end
		local centres = {}
		local any = false
		for r, row in front or {} do
			centres[r] = {}
			for _, x in row do
				if x > from and x < to and SILL + Greybox.ROW * (r - 1) >= base then
					table.insert(centres[r], x)
					any = true
				end
			end
		end
		if any then
			wallWithWindows(from, to, plate, centres, add)
		else
			add("", from, to, base, plate)
		end
	end
	table.insert(list, box("Ceiling", 0, ceiling + CEILING / 2, 0, width, CEILING, depth))
	table.insert(list, box("Roof", 0, ceiling + (CEILING + wall) / 2, 0, outerW, wall - CEILING, outerD))
	local left, right = {}, {}
	for _, w in Greybox.windows(width, depth, furniture) do
		table.insert(if w.x < 0 then left else right, w.z)
	end
	for _, side in { { "WallLeft", -1, left }, { "WallRight", 1, right } } do
		local name, x = side[1] :: string, (side[2] :: number) * (width / 2 + wall / 2)
		local centres = { side[3] :: { number } }
		for _ = 2, rows or 1 do
			table.insert(centres, windowCentres(depth))
		end
		wallWithWindows(-depth / 2, depth / 2, plate, centres, function(part, from, to, y0, y1)
			table.insert(list, box(name .. part, x, (y0 + y1) / 2, (from + to) / 2, wall, y1 - y0, to - from))
		end)
	end
	return list
end

-- Ceiling lights for a walk-in room, in building()'s frame: a grid at most LIGHT_SPACING apart, a stud under the
-- ceiling, each lighting its cell (CampBuilder hangs a PointLight of LIGHT_RANGE at each).
function Greybox.lights(width: number, depth: number, ceiling: number): { { x: number, y: number, z: number } }
	local nx, nz = math.ceil(width / LIGHT_SPACING), math.ceil(depth / LIGHT_SPACING)
	local out = {}
	for i = 1, nx do
		for k = 1, nz do
			table.insert(
				out,
				{ x = -width / 2 + width * (i - 0.5) / nx, y = ceiling - 1, z = -depth / 2 + depth * (k - 0.5) / nz }
			)
		end
	end
	return out
end

-- A box turned `yaw` about Y, then tilted `tilt` about its own X (CFrame.new(cx, cy, cz) * CFrame.Angles(0, yaw, 0)
-- * CFrame.Angles(tilt, 0, 0)), sized sx, sy, sz in that frame. A wedge is a WedgePart: full along its bottom and
-- its +Z face, its slope falling to its bottom -Z edge.
export type Solid = {
	name: string,
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	yaw: number,
	tilt: number,
	wedge: boolean,
}

local OVERHANG = 2 -- the roof past the walls on every side
local PITCH = 8 / 12 -- roof rise per run
local RISE_MAX = 10 -- the ridge's underside over the wall top, at most
local CORNER = 1.5 -- corner post width; it stands half a wall into the corner
local SKIRT = 0.5 -- the stone skirt proud of the walls
local SKIRT_TOP = 1 -- the skirt's top over the floor
local PORCH_DEPTH = 5
local PORCH_EXTRA = 4 -- the porch wider than the door
local PORCH_EAVE = 0.5 -- the porch roof past the deck, front and sides
local PORCH_PITCH = 2 / 12
local PORCH_ROOF = 0.5 -- porch roof thickness
local PORCH_POST = 1
local PORCH_HEAD = 1.5 -- the porch roof's front edge over the door head, at most
local EAVE_GAP = 0.25 -- the porch roof under the main roof
local CHIMNEY = 4
local CHIMNEY_OVER = 4 -- the chimney over the ridge
local CHIMNEY_ROOT = 4 -- the chimney sunk under the floor top, into falling ground

local function solid(
	name: string,
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	yaw: number?,
	tilt: number?,
	wedge: boolean?
): Solid
	return {
		name = name,
		cx = cx,
		cy = cy,
		cz = cz,
		sx = sx,
		sy = sy,
		sz = sz,
		yaw = yaw or 0,
		tilt = tilt or 0,
		wedge = wedge or false,
	}
end

-- A slab `length` wide whose underside runs `run` across from (z0, y0) on a slope of `angle`, rising towards +Z when
-- `side` is -1 and towards -Z when 1, `thick` thick, overrunning its high end so its top face ends there.
local function slope(
	name: string,
	z0: number,
	y0: number,
	run: number,
	angle: number,
	side: number,
	length: number,
	thick: number
): Solid
	local long = run / math.cos(angle) + thick * math.tan(angle)
	local uz, uy = -side * math.cos(angle), math.sin(angle) -- up the slope
	local nz, ny = side * math.sin(angle), math.cos(angle) -- out of its top face
	local cz = z0 + uz * long / 2 + nz * thick / 2
	local cy = y0 + uy * long / 2 + ny * thick / 2
	return solid(name, 0, cy, cz, length, thick, long, 0, side * angle)
end

-- The outside of a building() shell, in its frame: a gabled roof with its ridge along the long side, OVERHANG past
-- the walls, PITCH but at most RISE_MAX over the wall top (the Roof deck's top), gable ends closing it; log corner
-- posts; a stone skirt round the walls, broken across the porch; a roofed porch at the door, under the main roof and
-- over the door head (unless `porch` is false: the skirt is then broken across the doorway alone); and, when
-- `chimney`, a stone chimney outside an end wall. `rise` sets the roof's own rise over the wall top, `porchWidth` and
-- `porchHead` the porch's width and its roof's height over the door head. Returns the pieces and the ridge top.
function Greybox.exterior(
	width: number,
	depth: number,
	ceiling: number,
	door: Scale.Door,
	extras: {
		chimney: boolean?,
		porch: boolean?,
		rise: number?,
		porchWidth: number?,
		porchHead: number?,
	}?
): ({ Solid }, number)
	local chimney = extras and extras.chimney
	local porch = not (extras and extras.porch == false)
	local wall = Scale.WALL
	local gap = Scale.doorSize(door)
	local outerW, outerD = width + 2 * wall, depth + 2 * wall
	local top = ceiling + wall
	local out: { Solid } = {}

	-- The roof is laid out with its ridge along x, then turned a quarter when the room is deeper than wide.
	local alongX = width >= depth
	local length, half = math.max(outerW, outerD), math.min(outerW, outerD) / 2
	local rise = extras and extras.rise or math.min(PITCH * half, RISE_MAX)
	local angle = math.atan(rise / half)
	local turn = if alongX then 0 else -math.pi / 2
	local c, s = math.cos(turn), math.sin(turn)
	local function add(piece: Solid)
		piece.cx, piece.cz = c * piece.cx + s * piece.cz, -s * piece.cx + c * piece.cz
		piece.yaw += turn
		table.insert(out, piece)
	end
	local eave = top - OVERHANG * math.tan(angle)
	for i, side in { -1, 1 } do
		add(
			slope(
				`RoofSlope{i}`,
				side * (half + OVERHANG),
				eave,
				half + OVERHANG,
				angle,
				side,
				length + 2 * OVERHANG,
				wall
			)
		)
	end
	for i, e in { -1, 1 } do
		local x = e * (length / 2 - wall / 2)
		add(solid(`Gable{2 * i - 1}`, x, top + rise / 2, -half / 2, wall, rise, half, 0, 0, true))
		add(solid(`Gable{2 * i}`, x, top + rise / 2, half / 2, wall, rise, half, math.pi, 0, true))
	end
	local ridge = top + rise + wall / math.cos(angle)
	if chimney then
		local bottom = -CHIMNEY_ROOT
		local x = length / 2 + CHIMNEY / 2
		add(
			solid("Chimney", x, (bottom + ridge + CHIMNEY_OVER) / 2, 0, CHIMNEY, ridge + CHIMNEY_OVER - bottom, CHIMNEY)
		)
	end

	-- Corner posts and the skirt.
	local cornerX, cornerZ = outerW / 2 - wall / 2 + CORNER / 2, outerD / 2 - wall / 2 + CORNER / 2
	for i, u in { -1, 1 } do
		for k, v in { -1, 1 } do
			local name = `CornerPost{2 * (i - 1) + k}`
			table.insert(out, solid(name, u * cornerX, (top - wall) / 2, v * cornerZ, CORNER, top + wall, CORNER))
		end
	end
	local skirtY, skirtH, skirtT = (SKIRT_TOP - wall) / 2, SKIRT_TOP + wall, wall / 2 + SKIRT
	local skirtOut = (SKIRT - wall / 2) / 2 -- the skirt's centre past a wall's outer face
	local porchW = extras and extras.porchWidth or gap.width + PORCH_EXTRA
	local opening = if porch then porchW else gap.width
	local front = outerW / 2 + SKIRT - opening / 2 -- each front skirt piece, beside the porch or the door
	table.insert(out, solid("SkirtBack", 0, skirtY, outerD / 2 + skirtOut, outerW + 2 * SKIRT, skirtH, skirtT))
	for i, u in { -1, 1 } do
		local x = u * (outerW / 2 + skirtOut)
		table.insert(out, solid(`SkirtSide{i}`, x, skirtY, 0, skirtT, skirtH, outerD + 2 * SKIRT))
		local fx = u * (opening / 2 + front / 2)
		table.insert(out, solid(`SkirtFront{i}`, fx, skirtY, -outerD / 2 - skirtOut, front, skirtH, skirtT))
	end

	if not porch then
		return out, ridge
	end
	-- The porch: a deck flush with the floor, a shed roof falling away from the door wall on two posts at its front.
	local face = -outerD / 2
	local reach = PORCH_DEPTH + PORCH_EAVE
	local pitch = math.atan(PORCH_PITCH)
	local thick = PORCH_ROOF / math.cos(pitch) -- the porch roof's height through
	local high = gap.height + (extras and extras.porchHead or PORCH_HEAD) + reach * PORCH_PITCH -- underside at wall
	high = math.min(high, top - EAVE_GAP - thick)
	if alongX then -- the door wall is an eave side: stay under the eave out to its edge
		high = math.min(high, eave + OVERHANG * PORCH_PITCH - EAVE_GAP - thick)
	end
	local low = high - reach * PORCH_PITCH
	assert(low >= gap.height, `the porch roof at {low} drops below the {gap.height} door head`)
	table.insert(out, solid("PorchDeck", 0, -wall / 2, face - PORCH_DEPTH / 2, porchW, wall, PORCH_DEPTH))
	local roof = slope("PorchRoof", face - reach, low, reach, pitch, -1, porchW + 2 * PORCH_EAVE, PORCH_ROOF)
	table.insert(out, roof)
	local postZ = face - PORCH_DEPTH + PORCH_POST / 2
	local postTop = high - (face - postZ) * PORCH_PITCH + PORCH_ROOF / 2 -- into the roof, short of its top
	for i, u in { -1, 1 } do
		local x = u * (porchW / 2 - PORCH_POST / 2)
		table.insert(out, solid(`PorchPost{i}`, x, postTop / 2, postZ, PORCH_POST, postTop, PORCH_POST))
	end
	return out, ridge
end

export type Lodge = {
	z: number, -- the shell's origin, this far behind the site's centre
	boxes: { Box },
	solids: { Solid },
	ridge: number,
	peak: number, -- the top of whatever stands highest on the roof
	lamps: { { x: number, y: number, z: number } },
	lanterns: { { x: number, y: number, z: number } },
}

-- A cross gable over the door: its face flush with the front wall at `face`, its own roof running back until the main
-- roof, `rise` over `half` of the depth, covers it.
local function crossGable(out: { Solid }, width: number, height: number, top: number, face: number, run: number)
	local wall = Scale.WALL
	local over = 1.5
	local angle = math.atan(height / (width / 2))
	local from = face - OVERHANG
	for i, u in { -1, 1 } do
		local turn = -u * math.pi / 2 -- the wedge's full face to the middle, the slope rising to it
		local x = u * width / 4
		table.insert(
			out,
			solid(`GableCross{i}`, x, top + height / 2, face + wall / 2, wall, height, width / 2, turn, 0, true)
		)
		local roof = slope(
			`CrossRoof{i}`,
			-(width / 2 + over),
			top - over * math.tan(angle),
			width / 2 + over,
			angle,
			-1,
			face + run - from,
			wall
		)
		roof.cx, roof.cz, roof.yaw = math.sin(turn) * roof.cz, (from + face + run) / 2, turn
		table.insert(out, roof)
	end
end

-- A balcony over the porch: its floor the porch's full width, a rail round its open sides.
local function balcony(out: { Solid }, width: number, face: number)
	local front = face - PORCH_DEPTH
	local floorY = BALCONY - BALCONY_FLOOR / 2
	table.insert(out, solid("BalconyDeck", 0, floorY, face - PORCH_DEPTH / 2, width, BALCONY_FLOOR, PORCH_DEPTH))
	local railY = BALCONY + RAIL
	table.insert(out, solid("BalconyRail", 0, railY, front + 0.25, width, 0.4, 0.5))
	for i, u in { -1, 1 } do
		local x = u * (width / 2 - 0.25)
		table.insert(out, solid(`BalconyRailSide{i}`, x, railY, face - PORCH_DEPTH / 2, 0.5, 0.4, PORCH_DEPTH))
	end
	local n = math.floor(width / BALUSTER_EVERY)
	for i = 1, n - 1 do
		local x = -width / 2 + width * i / n
		table.insert(out, solid(`BalconyBaluster{i}`, x, BALCONY + RAIL / 2, front + 0.25, 0.3, RAIL, 0.3))
	end
end

-- A lodge at `level` (Scale.LODGE_LEVELS), in the frame of its own shell: building() and exterior() at its size, its
-- windows clear of `furniture` (the level's, in the site's frame), its chimneys up from the attic floor, cross gable,
-- balcony, porch posts, hung lamps and lanterns.
function Greybox.lodge(level: Scale.LodgeLevel, furniture: { Furniture.Piece }): Lodge
	local spec = Scale.BUILDINGS.lodge
	local width, depth, ceiling = spec.width, level.depth, level.ceiling
	local z = (depth - spec.depth) / 2
	local shifted = {}
	for _, p in furniture do
		local moved = table.clone(p)
		moved.cz -= z
		table.insert(shifted, moved)
	end
	local door = spec.door :: Scale.Door
	local boxes = Greybox.building(width, depth, ceiling, door, shifted, level.windows, level.front)
	local solids, ridge = Greybox.exterior(width, depth, ceiling, door, {
		rise = level.rise,
		porchWidth = level.porch,
		porchHead = level.porchHead,
	})
	local top = ceiling + Scale.WALL
	local half = depth / 2 + Scale.WALL
	local face = -half
	local peak = ridge -- the highest thing on the roof, for what has to clear it
	for i, x in level.chimneys do
		local high = ridge + CHIMNEY_OVER + 1
		peak = math.max(peak, high)
		table.insert(solids, solid(`Chimney{i}`, x, (top + high) / 2, half / 4, CHIMNEY, high - top, CHIMNEY))
	end
	local gable = level.gable
	if gable then
		crossGable(solids, gable.width, gable.rise, top, face, (gable.rise + 1.5) * half / level.rise)
	end
	if level.balcony then
		balcony(solids, level.porch, face)
		local post: Solid? = nil
		for _, s in solids do
			post = if s.name == "PorchPost1" then s else post
		end
		local p = assert(post, "a balcony needs the porch")
		for i, x in { -13, -7.5, 7.5, 13 } do
			table.insert(solids, solid(`PorchPost{i + 2}`, x, p.cy, p.cz, p.sx, p.sy, p.sz))
		end
	end
	local lamps = Greybox.lights(width, depth, ceiling)
	for i, lamp in lamps do
		lamp.y = math.min(lamp.y, HUNG)
		if ceiling - lamp.y > 2 then
			table.insert(solids, solid(`HungLamp{i}`, lamp.x, lamp.y, lamp.z, 1.2, 0.6, 1.2))
			local from = lamp.y + 0.3
			table.insert(solids, solid(`LampCord{i}`, lamp.x, (from + ceiling) / 2, lamp.z, CORD, ceiling - from, CORD))
		end
	end
	local lanterns = {}
	for i, l in level.lanterns do
		table.insert(solids, solid(`Lantern{i}`, l.x, l.y, face - l.out, 1, 1.5, 1))
		table.insert(lanterns, { x = l.x, y = l.y, z = face - l.out })
	end
	-- A lit pane in every window above the bottom row, so the upper floors glow at night.
	local panes = 0
	local function pane(x: number, row: number, pz: number, sx: number, sz: number)
		panes += 1
		local y = SILL + Greybox.ROW * (row - 1) + WINDOW / 2
		table.insert(solids, solid(`Pane{panes}`, x, y, pz, sx, WINDOW, sz))
	end
	for row = 2, level.windows or 1 do
		for _, along in windowCentres(depth) do
			for _, side in { -1, 1 } do
				pane(side * (width / 2 + Scale.WALL / 2), row, along, PANE, WINDOW)
			end
		end
	end
	for row, xs in level.front or {} do
		if row >= 2 then
			for _, x in xs do
				pane(x, row, -depth / 2 - Scale.WALL / 2, WINDOW, PANE)
			end
		end
	end
	return { z = z, boxes = boxes, solids = solids, ridge = ridge, peak = peak, lamps = lamps, lanterns = lanterns }
end

-- Post centres along one edge of length `length`, corners included, at most POST_SPACING apart.
local function postOffsets(length: number): { number }
	local half = length / 2 - POST / 2
	local gaps = math.max(1, math.ceil(2 * half / POST_SPACING))
	local out = {}
	for i = 0, gaps do
		table.insert(out, -half + 2 * half * i / gaps)
	end
	return out
end

-- An open-sided pavilion: floor slab, posts around the perimeter, a roof at the ceiling. Origin as building().
function Greybox.pavilion(width: number, depth: number, ceiling: number): { Box }
	local wall = Scale.WALL
	local boxes = {
		box("Floor", 0, -wall / 2, 0, width, wall, depth),
		box("Roof", 0, ceiling + wall / 2, 0, width, wall, depth),
	}
	local xEdge, zEdge = width / 2 - POST / 2, depth / 2 - POST / 2
	local function post(x: number, z: number)
		table.insert(boxes, box(`Post{#boxes - 1}`, x, ceiling / 2, z, POST, ceiling, POST))
	end
	for _, x in postOffsets(width) do
		post(x, -zEdge)
		post(x, zEdge)
	end
	local zs = postOffsets(depth)
	for i = 2, #zs - 1 do -- the corners are already placed
		post(-xEdge, zs[i])
		post(xEdge, zs[i])
	end
	return boxes
end

-- Flights from (0, 0, 0) climbing +Z to `rise`, centred on x = 0: equal risers of at most STEP_RISE on
-- STEP_TREAD treads, a LANDING_DEPTH landing after every STEPS_PER_FLIGHT_MAX steps, every box solid down to y = 0.
-- Returns the boxes and the total run.
function Greybox.stairs(rise: number, width: number?): ({ Box }, number)
	assert(rise > 0, `stairs need a positive rise, got {rise}`)
	local w = width or Scale.FOOTPATH_WIDTH
	local steps = math.ceil(rise / Scale.STEP_RISE - 1e-9)
	local boxes: { Box } = {}
	local z, streak = 0, 0
	for i = 1, steps do
		if streak == Scale.STEPS_PER_FLIGHT_MAX then
			local top = rise * (i - 1) / steps
			table.insert(
				boxes,
				box(`Landing{i - 1}`, 0, top / 2, z + Scale.LANDING_DEPTH / 2, w, top, Scale.LANDING_DEPTH)
			)
			z += Scale.LANDING_DEPTH
			streak = 0
		end
		local top = rise * i / steps
		table.insert(boxes, box(`Step{i}`, 0, top / 2, z + Scale.STEP_TREAD / 2, w, top, Scale.STEP_TREAD))
		z += Scale.STEP_TREAD
		streak += 1
	end
	return boxes, z
end

return table.freeze(Greybox)
