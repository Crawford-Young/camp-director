--!strict
-- Pure part lists for walk-in greybox buildings, open pavilions and stairs; CampBuilder turns each Box into a Part.

local Scale = require("./Scale")

-- Centre and full size, axis-aligned, in the caller's local frame.
export type Box = { name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number }

local Greybox = {}

local POST = 1.5 -- pavilion post width
local POST_SPACING = 14 -- at most this far between pavilion posts along an edge

local function box(name: string, cx: number, cy: number, cz: number, sx: number, sy: number, sz: number): Box
	return { name = name, cx = cx, cy = cy, cz = cz, sx = sx, sy = sy, sz = sz }
end

-- Origin: centre of the interior at floor-top level (y = 0). The door wall faces -Z.
function Greybox.building(width: number, depth: number, ceiling: number, door: Scale.Door): { Box }
	local wall = Scale.WALL
	local gap = Scale.doorSize(door)
	assert(width >= gap.width + 2 and depth >= gap.width + 2, `a {width} x {depth} room is too small for its door`)
	assert(ceiling >= gap.height + 1, `ceiling {ceiling} must clear the {gap.height} door by 1`)
	local outerW, outerD = width + 2 * wall, depth + 2 * wall
	local frontZ = -depth / 2 - wall / 2
	local jamb = width / 2 + wall - gap.width / 2 -- front wall width either side of the door
	return {
		box("Floor", 0, -wall / 2, 0, outerW, wall, outerD),
		box("WallBack", 0, ceiling / 2, depth / 2 + wall / 2, outerW, ceiling, wall),
		box("WallLeft", -width / 2 - wall / 2, ceiling / 2, 0, wall, ceiling, depth),
		box("WallRight", width / 2 + wall / 2, ceiling / 2, 0, wall, ceiling, depth),
		box("WallFrontLeft", -gap.width / 2 - jamb / 2, ceiling / 2, frontZ, jamb, ceiling, wall),
		box("WallFrontRight", gap.width / 2 + jamb / 2, ceiling / 2, frontZ, jamb, ceiling, wall),
		box("Lintel", 0, (gap.height + ceiling) / 2, frontZ, gap.width, ceiling - gap.height, wall),
		box("Roof", 0, ceiling + wall / 2, 0, outerW, wall, outerD),
	}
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
