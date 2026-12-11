--!strict
-- A person's scale in studs: the character, doors, rooms, paths and steps every built thing is sized from.
-- The numbers are the layout dataset's scale rules (valley_sites.json, meta.scale_rules).

export type Door = "single" | "double"
export type DoorSize = { width: number, height: number }
-- Inside dimensions (clear floor). An open kind is a roof on posts and has no door.
export type Building = { width: number, depth: number, ceiling: number, door: Door?, open: boolean? }
export type Pad = { width: number, depth: number }

local Scale = {}

Scale.CHARACTER_HEIGHT = 5.5
Scale.CHARACTER_WIDTH = 2
Scale.WALK_SPEED = 16
Scale.TRAIL_SHOES_SPEED = 20
Scale.TRAIL_RUNNER_SPEED = 25.6

Scale.DOOR_SINGLE = table.freeze({ width = 6, height = 9 }) :: DoorSize
Scale.DOOR_DOUBLE = table.freeze({ width = 10, height = 10 }) :: DoorSize

Scale.CABIN_WALL_PLATE = 12
Scale.CABIN_RIDGE = 16
Scale.MESS_HALL_CEILING = 20
Scale.PAVILION_CEILING = 24

Scale.MAIN_STREET_WIDTH = 14
Scale.FOOTPATH_WIDTH = 8
Scale.ROAD_WIDTH = 24

-- Stairs climb 1:2: a 0.75 riser on a 1.5 tread, a 6 stud landing after at most 12 steps.
Scale.STEP_RISE = 0.75
Scale.STEP_TREAD = 1.5
Scale.LANDING_DEPTH = 6
Scale.STEPS_PER_FLIGHT_MAX = 12

Scale.LODGE_PAD = table.freeze({ width = 38, depth = 28 }) :: Pad
Scale.SMALL_CABIN_PAD = table.freeze({ width = 22, depth = 20 }) :: Pad
Scale.SMALL_CABIN_INSIDE = table.freeze({ width = 20, depth = 16 }) :: Pad
Scale.PORCH_DEPTH = 4
Scale.WALL = 1 -- wall, floor and roof thickness
Scale.WALK_GRADE_MAX = 0.35 -- rise per run a player walks on bare ground along a path

-- Each enclosed kind's inside plus a wall each side fits its dataset pad.
Scale.BUILDINGS = table.freeze({
	cabin = table.freeze({ width = 20, depth = 16, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	lodge = table.freeze({ width = 36, depth = 26, ceiling = Scale.CABIN_WALL_PLATE, door = "double" }),
	messHall = table.freeze({ width = 42, depth = 30, ceiling = Scale.MESS_HALL_CEILING, door = "double" }),
	office = table.freeze({ width = 30, depth = 22, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	gatehouse = table.freeze({ width = 12, depth = 10, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	washhouse = table.freeze({ width = 20, depth = 16, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	snackShack = table.freeze({ width = 16, depth = 14, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	-- The open basketball pavilion; the arts & crafts pavilion uses the same posts and roof on its 28 x 22 pad.
	pavilion = table.freeze({ width = 54, depth = 84, ceiling = Scale.PAVILION_CEILING, open = true }),
}) :: { [string]: Building }

function Scale.doorSize(door: Door): DoorSize
	return if door == "double" then Scale.DOOR_DOUBLE else Scale.DOOR_SINGLE
end

function Scale.walkSeconds(distance: number): number
	return distance / Scale.WALK_SPEED
end

return table.freeze(Scale)
