--!strict
-- A person's scale in studs: the character, doors, rooms, paths and steps every built thing is sized from.
-- The numbers are the layout dataset's scale rules (valley_sites.json, meta.scale_rules).

export type Door = "single" | "double"
export type DoorSize = { width: number, height: number }
-- Inside dimensions (clear floor). An open kind is a roof on posts and has no door.
export type Building = { width: number, depth: number, ceiling: number, door: Door?, open: boolean? }
export type Pad = { width: number, depth: number }
export type MessHall = { tablesPerSide: number, rows: number, width: number, depth: number }

local Scale = {}

Scale.DOOR_SINGLE = table.freeze({ width = 6, height = 9 }) :: DoorSize
Scale.DOOR_DOUBLE = table.freeze({ width = 10, height = 10 }) :: DoorSize

Scale.CABIN_WALL_PLATE = 12
Scale.MESS_HALL_CEILING = 20
Scale.PAVILION_CEILING = 24

Scale.MAIN_STREET_WIDTH = 14
Scale.FOOTPATH_WIDTH = 10
Scale.ROAD_WIDTH = 24

-- Stairs climb 1:2: a 0.75 riser on a 1.5 tread, a 6 stud landing after at most 12 steps.
Scale.STEP_RISE = 0.75
Scale.STEP_TREAD = 1.5
Scale.LANDING_DEPTH = 6
Scale.STEPS_PER_FLIGHT_MAX = 12

Scale.LODGE_PAD = table.freeze({ width = 38, depth = 28 }) :: Pad
Scale.SMALL_CABIN_PAD = table.freeze({ width = 22, depth = 20 }) :: Pad
Scale.SMALL_CABIN_INSIDE = table.freeze({ width = 20, depth = 16 }) :: Pad
Scale.WALL = 1 -- wall, floor and roof thickness
Scale.WALK_GRADE_MAX = 0.35 -- rise per run a player walks on bare ground along a path

-- The crowd the camp-wide sites are sized for: 4 lodges of 16 and 8 small cabins of 3 campers, 10 counselors, 8 staff players.
Scale.FULL_CAMP = table.freeze({ campers = 4 * 16 + 8 * 3, counselors = 10, staff = 8, people = 4 * 16 + 8 * 3 + 18 })
-- How many people each site must hold: sleepers for a lodge (at its top level) or cabin, seats elsewhere.
Scale.CAPACITY = table.freeze({
	messHall = Scale.FULL_CAMP.people,
	campfire = Scale.FULL_CAMP.people,
	craftHut = 24,
	lodge = 16, -- at its top level, the last of Economy.DEFAULT.lodgeBeds
	cabin = 3, -- Economy.DEFAULT.cabinBeds
})

-- Furniture sizes for a character 5.5 tall and about 4 wide with arms.
Scale.SEAT_WIDTH = 3 -- bench length per seat
Scale.TABLE_WIDTH = 3
Scale.BENCH_DEPTH = 1.5
Scale.CROWD_AISLE = 6 -- an aisle a crowd walks: the centre aisle from a door
Scale.ROW_AISLE = 4 -- between rows of tables or bunks, a path through a small room
Scale.WALL_CLEAR = 4 -- kept clear along a room's walls
Scale.COUNTER_DEPTH = 3
-- The log double bunk (WorldArt.FURNITURE.bunk scaled 2.35): its footprint head to the wall, 8.2 long and 5.1 across,
-- 7 tall; the mattress tops a camper lies on; gap, the floor kept clear along one long side to climb in from.
Scale.BUNK = table.freeze({ width = 5.1, depth = 8.2, height = 7, lower = 2.2, upper = 6.15, gap = 4 })
-- The picnic-style mess table (WorldArt.FURNITURE.picnicTable as generated): a bench fixed along each long side,
-- `length` along the benches, `depth` across both, `seats` to a bench, `bench` the seat top above the floor.
Scale.PICNIC_TABLE = table.freeze({ length = 7.5, depth = 7.6, height = 3.5, seats = 3, bench = 2 })

-- The mess hall for `people`: an entry lane a crowd aisle deep inside the door, then rows of picnic tables across
-- the hall, tablesPerSide end to end each side of the centre aisle that runs from the door to the serving lane and the
-- counter on the back wall. Of every row length the one with the least wall (width + depth) wins, the narrower on a tie.
function Scale.messHall(people: number): MessHall
	local t = Scale.PICNIC_TABLE
	local best: MessHall? = nil
	for tablesPerSide = 1, 10 do
		local rows = math.ceil(people / (2 * tablesPerSide * 2 * t.seats))
		local width = 2 * (Scale.CROWD_AISLE / 2 + tablesPerSide * t.length + Scale.WALL_CLEAR)
		local depth = Scale.CROWD_AISLE
			+ rows * t.depth
			+ (rows - 1) * Scale.ROW_AISLE
			+ Scale.CROWD_AISLE
			+ Scale.COUNTER_DEPTH
		if best == nil or width + depth < best.width + best.depth then
			best = { tablesPerSide = tablesPerSide, rows = rows, width = width, depth = depth }
		end
	end
	return table.freeze(best :: MessHall)
end

local hall = Scale.messHall(Scale.CAPACITY.messHall)

-- Each enclosed kind's inside plus a wall each side fits its dataset pad; the mess hall's pad grew to its capacity.
Scale.BUILDINGS = table.freeze({
	cabin = table.freeze({ width = 20, depth = 16, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	lodge = table.freeze({ width = 36, depth = 26, ceiling = Scale.CABIN_WALL_PLATE, door = "double" }),
	messHall = table.freeze({
		width = hall.width,
		depth = hall.depth,
		ceiling = Scale.MESS_HALL_CEILING,
		door = "double",
	}),
	office = table.freeze({ width = 30, depth = 22, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	gatehouse = table.freeze({ width = 12, depth = 10, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	washhouse = table.freeze({ width = 20, depth = 16, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	snackShack = table.freeze({ width = 16, depth = 14, ceiling = Scale.CABIN_WALL_PLATE, door = "single" }),
	-- The open basketball pavilion; the arts & crafts pavilion uses the same posts and roof on its 28 x 22 pad.
	pavilion = table.freeze({ width = 54, depth = 84, ceiling = Scale.PAVILION_CEILING, open = true }),
}) :: { [string]: Building }

-- A lodge at one of its levels, its bunks `beds` of them. The front wall and the door are the same at every level and
-- the back wall moves out to `depth`. `rise` is the roof's over the wall top; `porch` the porch's width and
-- `porchHead` its roof over the door head; `windows` the rows on the side walls and `front` each front row's centres
-- along the wall; `chimneys` their places along the ridge; `gable` a cross gable over the door; `lanterns` each at x,
-- y over the floor and `out` in front of the front wall.
export type LodgeLevel = {
	beds: number,
	depth: number,
	ceiling: number,
	rise: number,
	porch: number,
	porchHead: number,
	balcony: boolean,
	windows: number,
	front: { { number } },
	chimneys: { number },
	gable: { width: number, rise: number }?,
	lanterns: { { x: number, y: number, out: number } },
}

local function lantern(x: number, y: number, out: number)
	return table.freeze({ x = x, y = y, out = out })
end

-- On the wall either side of the door.
local BY_DOOR = { lantern(-6, 7.5, 0.4), lantern(6, 7.5, 0.4) }

Scale.LODGE_LEVELS = table.freeze({
	{
		beds = 4,
		depth = 14,
		ceiling = Scale.CABIN_WALL_PLATE,
		rise = 4,
		porch = 14,
		porchHead = 1.5,
		balcony = false,
		windows = 1,
		front = {},
		chimneys = {},
		lanterns = {},
	},
	{
		beds = 8,
		depth = 22,
		ceiling = 14,
		rise = 7,
		porch = 15,
		porchHead = 1.5,
		balcony = false,
		windows = 1,
		front = { { -11.5, 11.5 } },
		chimneys = {},
		lanterns = BY_DOOR,
	},
	{
		beds = 12,
		depth = 26,
		ceiling = 18,
		rise = 9.5,
		porch = 15,
		porchHead = 1.5,
		balcony = false,
		windows = 2,
		front = { { -14.5, -9.5, 9.5, 14.5 }, { -14.5, -9.5, 9.5, 14.5 } },
		chimneys = { 15 },
		gable = { width = 12, rise = 7 },
		lanterns = { BY_DOOR[1], BY_DOOR[2], lantern(-17.25, 7.5, 0.4), lantern(17.25, 7.5, 0.4) },
	},
	{
		beds = 16,
		depth = 26,
		ceiling = 24,
		rise = 16,
		porch = 37,
		porchHead = 6.5,
		balcony = true,
		windows = 3,
		front = { { -14.5, -9, 9, 14.5 }, { -14.5, -9, 0, 9, 14.5 }, { -14.5, -9, 0, 9, 14.5 } },
		chimneys = { -15, 15 },
		gable = { width = 18, rise = 13 },
		-- by the door, on the balcony's end posts and high in the gable
		lanterns = { BY_DOOR[1], BY_DOOR[2], lantern(-17.1, 14.5, 4.5), lantern(17.1, 14.5, 4.5), lantern(0, 31, 0.4) },
	},
}) :: { LodgeLevel }

-- The level of a lodge with `beds` beds, the top one when none are named.
function Scale.lodgeShell(beds: number?): LodgeLevel
	if beds == nil then
		return Scale.LODGE_LEVELS[#Scale.LODGE_LEVELS]
	end
	for _, level in Scale.LODGE_LEVELS do
		if level.beds == beds then
			return level
		end
	end
	error(`no lodge level has {beds} beds`)
end

function Scale.doorSize(door: Door): DoorSize
	return if door == "double" then Scale.DOOR_DOUBLE else Scale.DOOR_SINGLE
end

return table.freeze(Scale)
