--!strict
-- Furniture inside the walk-in shells, sized from the people each must hold (Scale.CAPACITY): the mess hall's benched
-- tables and serving counter, the bunks in lodges and small cabins. Each piece is in its building's frame (Greybox's
-- origin: the inside's centre at floor level, the door in the -Z wall); CampBuilder turns it with the building.

local Scale = require("./Scale")
local Sites = require("./Sites")

-- Centre and footprint on the floor, and its height; solid, low enough to walk round, too high to walk over.
export type Piece = { name: string, cx: number, cz: number, sx: number, sz: number, sy: number }

local Furniture = {}

local BENCH_HEIGHT = 2.5
local TABLE_HEIGHT = 3.5
local COUNTER_HEIGHT = 4
local DOUBLE_HEIGHT = 7
local SINGLE_HEIGHT = 3
local BUNK_GAP = 4 -- between bunks along a wall: a camper stands there to climb in

local function piece(list: { Piece }, name: string, cx: number, cz: number, sx: number, sz: number, sy: number)
	table.insert(list, table.freeze({ name = name, cx = cx, cz = cz, sx = sx, sz = sz, sy = sy }))
end

-- The mess hall for `people` (Scale.messHall): past the entry lane inside the door, rows of a bench, a table and a bench
-- across the hall, a table each side of the centre aisle; ROW_AISLE between rows; the serving lane and the counter on
-- the back wall.
function Furniture.messHall(people: number): { Piece }
	local m = Scale.messHall(people)
	local length = m.seatsPerSide * Scale.SEAT_WIDTH
	local x = Scale.CROWD_AISLE / 2 + length / 2
	local list: { Piece } = {}
	local z = -m.depth / 2 + Scale.CROWD_AISLE
	for _ = 1, m.rows do
		for _, side in { -1, 1 } do
			piece(list, "Bench", side * x, z + Scale.BENCH_DEPTH / 2, length, Scale.BENCH_DEPTH, BENCH_HEIGHT)
			piece(
				list,
				"Table",
				side * x,
				z + Scale.BENCH_DEPTH + Scale.TABLE_WIDTH / 2,
				length,
				Scale.TABLE_WIDTH,
				TABLE_HEIGHT
			)
			piece(
				list,
				"Bench",
				side * x,
				z + Scale.BENCH_DEPTH + Scale.TABLE_WIDTH + Scale.BENCH_DEPTH / 2,
				length,
				Scale.BENCH_DEPTH,
				BENCH_HEIGHT
			)
		end
		z += Scale.TABLE_WIDTH + 2 * Scale.BENCH_DEPTH + Scale.ROW_AISLE
	end
	local counterLength = m.width - 2 * Scale.WALL_CLEAR
	piece(list, "Counter", 0, m.depth / 2 - Scale.COUNTER_DEPTH / 2, counterLength, Scale.COUNTER_DEPTH, COUNTER_HEIGHT)
	return list
end

-- Bunks head to the side walls, alternating left and right from the back wall forward, BUNK_GAP apart: a double for
-- every two sleepers, a single for an odd one over. Errors when they would run past the front wall.
local function bunkRoom(spec: Scale.Building, sleepers: number): { Piece }
	local bunks = math.ceil(sleepers / 2)
	local perSide = math.ceil(bunks / 2)
	local run = perSide * Scale.BUNK.width + (perSide - 1) * BUNK_GAP
	if run > spec.depth then
		error(`{sleepers} sleepers need {run} of wall, which does not fit a {spec.depth} deep room`)
	end
	local list: { Piece } = {}
	local x = spec.width / 2 - Scale.BUNK.depth / 2
	for i = 0, bunks - 1 do
		local side = if i % 2 == 0 then -1 else 1
		local z = spec.depth / 2 - Scale.BUNK.width / 2 - (i // 2) * (Scale.BUNK.width + BUNK_GAP)
		local single = i == bunks - 1 and sleepers % 2 == 1
		local name = if single then "BunkSingle" else "BunkDouble"
		piece(
			list,
			name,
			side * x,
			z,
			Scale.BUNK.depth,
			Scale.BUNK.width,
			if single then SINGLE_HEIGHT else DOUBLE_HEIGHT
		)
	end
	return list
end

-- A bench, a table and a bench across z from `z`, `length` long and centred on x = 0; returns the far edge.
local function tableUnit(list: { Piece }, z: number, length: number): number
	piece(list, "Bench", 0, z + Scale.BENCH_DEPTH / 2, length, Scale.BENCH_DEPTH, BENCH_HEIGHT)
	piece(list, "Table", 0, z + Scale.BENCH_DEPTH + Scale.TABLE_WIDTH / 2, length, Scale.TABLE_WIDTH, TABLE_HEIGHT)
	local far = z + 2 * Scale.BENCH_DEPTH + Scale.TABLE_WIDTH
	piece(list, "Bench", 0, far - Scale.BENCH_DEPTH / 2, length, Scale.BENCH_DEPTH, BENCH_HEIGHT)
	return far
end

-- The open arts & crafts pavilion seating `people` on its `width` x `depth` pad (origin its centre): benched
-- tables along x, a ROW_AISLE in from the open sides, ROW_AISLE between them, centred in z. Errors when they would
-- come nearer the posted edges than ARTS_EDGE.
local ARTS_EDGE = 3
function Furniture.artsCrafts(people: number, width: number, depth: number): { Piece }
	local perSide = math.floor((width - 2 * Scale.ROW_AISLE) / Scale.SEAT_WIDTH)
	local tables = math.ceil(people / (2 * perSide))
	local unit = Scale.TABLE_WIDTH + 2 * Scale.BENCH_DEPTH
	local total = tables * unit + (tables - 1) * Scale.ROW_AISLE
	if total > depth - 2 * ARTS_EDGE then
		error(`{people} crafters need {total} of depth, which does not fit a {depth} deep pavilion`)
	end
	local list: { Piece } = {}
	local z = -total / 2
	for _ = 1, tables do
		z = tableUnit(list, z, perSide * Scale.SEAT_WIDTH) + Scale.ROW_AISLE
	end
	return list
end

-- A lodge sleeping `campers`; its first level is Scale.CAPACITY.lodgeStart, its top Scale.CAPACITY.lodge.
function Furniture.lodge(campers: number): { Piece }
	return bunkRoom(Scale.BUILDINGS.lodge, campers)
end

-- A small cabin sleeping `campers` (Scale.CAPACITY.cabin).
function Furniture.cabin(campers: number): { Piece }
	return bunkRoom(Scale.BUILDINGS.cabin, campers)
end

-- The furniture CampBuilder stands in a site's shell when the site is built.
function Furniture.forSite(id: string): { Piece }
	local kind = Sites.shellKind(id)
	if kind == "messHall" then
		return Furniture.messHall(Scale.CAPACITY.messHall)
	elseif kind == "lodge" then
		return Furniture.lodge(Scale.CAPACITY.lodgeStart)
	elseif kind == "cabin" then
		return Furniture.cabin(Scale.CAPACITY.cabin)
	elseif id == "arts_crafts" then
		for _, site in Sites.all() do
			if site.id == id then
				return Furniture.artsCrafts(Scale.CAPACITY.craftHut, site.w, site.d)
			end
		end
	end
	return {}
end

return table.freeze(Furniture)
