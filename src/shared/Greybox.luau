--!strict
-- Pure part lists for walk-in greybox buildings, open pavilions and stairs; CampBuilder turns each Box into a Part.

local Scale = require("./Scale")

-- Centre and full size, axis-aligned, in the caller's local frame.
export type Box = { name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number }

local Greybox = {}

local POST = 1.5 -- pavilion post width
local POST_SPACING = 14 -- at most this far between pavilion posts along an edge
local SILL = 4 -- a window's sill over the floor
local WINDOW = 4 -- a window's width and height
local WINDOW_EVERY = 10 -- one window per this much side wall, at least one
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

-- A side wall at x, `depth` long, `ceiling` tall, with its windows: a strip under the sills, a strip over the
-- window heads, and piers between the windows.
local function sideWall(list: { Box }, name: string, x: number, depth: number, ceiling: number)
	local wall = Scale.WALL
	local head = SILL + WINDOW
	table.insert(list, box(`{name}Sill`, x, SILL / 2, 0, wall, SILL, depth))
	table.insert(list, box(`{name}Head`, x, (head + ceiling) / 2, 0, wall, ceiling - head, depth))
	local from = -depth / 2
	for i, z in windowCentres(depth) do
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
-- wall has a WINDOW square opening on a SILL per WINDOW_EVERY of its length. A Ceiling lines the roof inside.
function Greybox.building(width: number, depth: number, ceiling: number, door: Scale.Door): { Box }
	local wall = Scale.WALL
	local gap = Scale.doorSize(door)
	assert(width >= gap.width + 2 and depth >= gap.width + 2, `a {width} x {depth} room is too small for its door`)
	assert(ceiling >= gap.height + 1, `ceiling {ceiling} must clear the {gap.height} door by 1`)
	assert(ceiling >= SILL + WINDOW + 1, `ceiling {ceiling} must clear the windows by 1`)
	local outerW, outerD = width + 2 * wall, depth + 2 * wall
	local frontZ = -depth / 2 - wall / 2
	local jamb = width / 2 + wall - gap.width / 2 -- front wall width either side of the door
	local list = {
		box("Floor", 0, -wall / 2, 0, outerW, wall, outerD),
		box("WallBack", 0, ceiling / 2, depth / 2 + wall / 2, outerW, ceiling, wall),
		box("WallFrontLeft", -gap.width / 2 - jamb / 2, ceiling / 2, frontZ, jamb, ceiling, wall),
		box("WallFrontRight", gap.width / 2 + jamb / 2, ceiling / 2, frontZ, jamb, ceiling, wall),
		box("Lintel", 0, (gap.height + ceiling) / 2, frontZ, gap.width, ceiling - gap.height, wall),
		box("Ceiling", 0, ceiling + CEILING / 2, 0, width, CEILING, depth),
		box("Roof", 0, ceiling + (CEILING + wall) / 2, 0, outerW, wall - CEILING, outerD),
	}
	sideWall(list, "WallLeft", -width / 2 - wall / 2, depth, ceiling)
	sideWall(list, "WallRight", width / 2 + wall / 2, depth, ceiling)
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
