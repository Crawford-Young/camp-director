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
local AGAINST = 1 -- a piece this near a side wall stands against its windows
local CEILING = 0.25 -- the ceiling lining under the roof
local LIGHT_SPACING = 20 -- at most this far between ceiling lights each way

Greybox.LIGHT_RANGE = 30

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

-- A side wall at x, `depth` long, `height` tall, with its windows at `centres` (in z, ascending): a strip under the
-- sills, a strip over the window heads, and piers between the windows.
local function sideWall(list: { Box }, name: string, x: number, depth: number, height: number, centres: { number })
	local wall = Scale.WALL
	local head = SILL + WINDOW
	table.insert(list, box(`{name}Sill`, x, SILL / 2, 0, wall, SILL, depth))
	table.insert(list, box(`{name}Head`, x, (head + height) / 2, 0, wall, height - head, depth))
	local from = -depth / 2
	for i, z in centres do
		local to = z - WINDOW / 2
		table.insert(list, box(`{name}Pier{i}`, x, SILL + WINDOW / 2, (from + to) / 2, wall, WINDOW, to - from))
		from = z + WINDOW / 2
	end
	table.insert(
		list,
		box(`{name}PierEnd`, x, SILL + WINDOW / 2, (from + depth / 2) / 2, wall, WINDOW, depth / 2 - from)
	)
end

-- Origin: centre of the interior at floor-top level (y = 0). The door wall faces -Z and has no window; each side
-- wall has a WINDOW square opening on a SILL per WINDOW_EVERY of its length, placed clear of the `furniture`
-- standing against it (Greybox.windows). A Ceiling lines the Roof deck inside; the walls run up to the deck.
function Greybox.building(
	width: number,
	depth: number,
	ceiling: number,
	door: Scale.Door,
	furniture: { Furniture.Piece }?
): { Box }
	local wall = Scale.WALL
	local gap = Scale.doorSize(door)
	assert(width >= gap.width + 2 and depth >= gap.width + 2, `a {width} x {depth} room is too small for its door`)
	assert(ceiling >= gap.height + 1, `ceiling {ceiling} must clear the {gap.height} door by 1`)
	assert(ceiling >= SILL + WINDOW + 1, `ceiling {ceiling} must clear the windows by 1`)
	local outerW, outerD = width + 2 * wall, depth + 2 * wall
	local frontZ = -depth / 2 - wall / 2
	local jamb = width / 2 + wall - gap.width / 2 -- front wall width either side of the door
	local plate = ceiling + CEILING -- the walls' top: the Roof deck's underside
	local list = {
		box("Floor", 0, -wall / 2, 0, outerW, wall, outerD),
		box("WallBack", 0, plate / 2, depth / 2 + wall / 2, outerW, plate, wall),
		box("WallFrontLeft", -gap.width / 2 - jamb / 2, plate / 2, frontZ, jamb, plate, wall),
		box("WallFrontRight", gap.width / 2 + jamb / 2, plate / 2, frontZ, jamb, plate, wall),
		box("Lintel", 0, (gap.height + plate) / 2, frontZ, gap.width, plate - gap.height, wall),
		box("Ceiling", 0, ceiling + CEILING / 2, 0, width, CEILING, depth),
		box("Roof", 0, ceiling + (CEILING + wall) / 2, 0, outerW, wall - CEILING, outerD),
	}
	local left, right = {}, {}
	for _, w in Greybox.windows(width, depth, furniture) do
		table.insert(if w.x < 0 then left else right, w.z)
	end
	sideWall(list, "WallLeft", -width / 2 - wall / 2, depth, plate, left)
	sideWall(list, "WallRight", width / 2 + wall / 2, depth, plate, right)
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
-- `chimney`, a stone chimney outside an end wall. Returns the pieces and the ridge top.
function Greybox.exterior(
	width: number,
	depth: number,
	ceiling: number,
	door: Scale.Door,
	extras: { chimney: boolean?, porch: boolean? }?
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
	local rise = math.min(PITCH * half, RISE_MAX)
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
	local porchW = gap.width + PORCH_EXTRA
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
	local high = gap.height + PORCH_HEAD + reach * PORCH_PITCH -- its underside at the wall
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

export type Flight = { a: { x: number, z: number }, b: { x: number, z: number }, width: number }
export type Junction = {
	x: number, -- the pad's middle
	z: number,
	dx: number, -- the way the flight below climbs, a unit vector; `depth` lies along it
	dz: number,
	width: number,
	depth: number,
	top: number,
}

local JUNCTION_LIP = 1 -- how far a landing reaches past the flight's sides
local JUNCTION_DEPTH = 0.7 -- of its width: deep enough to close a turn of up to 60 degrees

-- A landing at the top of each flight that another one climbs on from: level with its last tread and starting where that
-- tread ends (its run can pass the flight's end), so it fills the bend without covering a step of the flight below.
-- `height` is the ground's.
function Greybox.junctions(flights: { Flight }, height: (x: number, z: number) -> number): { Junction }
	local ends = {}
	for i, f in flights do
		local up = height(f.b.x, f.b.z) >= height(f.a.x, f.a.z)
		ends[i] = { low = if up then f.a else f.b, high = if up then f.b else f.a, width = f.width }
	end
	local out: { Junction } = {}
	for i, f in ends do
		local width = 0
		for j, next in ends do
			if i ~= j and next.low.x == f.high.x and next.low.z == f.high.z then
				width = math.max(width, next.width)
			end
		end
		if width > 0 then
			local dx, dz = f.high.x - f.low.x, f.high.z - f.low.z
			local length = math.sqrt(dx * dx + dz * dz)
			dx, dz = dx / length, dz / length
			local top = height(f.high.x, f.high.z)
			local _, run = Greybox.stairs(top - height(f.low.x, f.low.z), f.width)
			width = math.max(width, f.width) + 2 * JUNCTION_LIP
			local depth = width * JUNCTION_DEPTH
			local middle = math.max(run, length) + depth / 2 -- along the flight, from its foot
			table.insert(out, {
				x = f.low.x + dx * middle,
				z = f.low.z + dz * middle,
				dx = dx,
				dz = dz,
				width = width,
				depth = depth,
				top = top,
			})
		end
	end
	return out
end

return table.freeze(Greybox)
