--!strict
-- Furniture inside the walk-in shells, sized from the people each must hold (Scale.CAPACITY): the mess hall's picnic
-- tables and serving counter, the log bunks in lodges and small cabins. Each piece is in its building's frame
-- (Greybox's origin: the inside's centre at floor level, the door in the -Z wall); CampBuilder turns it with the
-- building, stands WorldArt's mesh for it where there is one, and a Seat on each of its spots.

local Scale = require("./Scale")
local Sites = require("./Sites")

-- A place to sit or lie on a piece: x, z over its footprint, y the top of the seat or mattress above the floor,
-- (faceX, faceZ) the level unit direction the sitter faces. "Seat" at a table; "Lower" and "Upper" in a bunk.
export type Spot = { name: string, x: number, y: number, z: number, faceX: number, faceZ: number }
-- Centre and footprint on the floor, and its height; solid, low enough to walk round, too high to walk over.
export type Piece = { name: string, cx: number, cz: number, sx: number, sz: number, sy: number, spots: { Spot }? }

local Furniture = {}

local BENCH_HEIGHT = 2.5
local TABLE_HEIGHT = 3.5
local COUNTER_HEIGHT = 4
local SINGLE_HEIGHT = 3

local function piece(
	list: { Piece },
	name: string,
	cx: number,
	cz: number,
	sx: number,
	sz: number,
	sy: number,
	spots: { Spot }?
)
	local p: Piece = { name = name, cx = cx, cz = cz, sx = sx, sz = sz, sy = sy, spots = spots }
	table.insert(list, table.freeze(p))
end

local function spot(name: string, x: number, y: number, z: number, faceX: number, faceZ: number): Spot
	return table.freeze({ name = name, x = x, y = y, z = z, faceX = faceX, faceZ = faceZ })
end

-- The picnic table's bench centres sit this far either side of its middle: a 2 deep seat flush with its outer edge.
local SEAT_IN = Scale.PICNIC_TABLE.depth / 2 - 1

-- A picnic table centred on (cx, cz), its benches along x, a seat spot every length / seats facing across it.
local function picnicTable(list: { Piece }, cx: number, cz: number)
	local t = Scale.PICNIC_TABLE
	local pitch = t.length / t.seats
	local seats: { Spot } = {}
	for _, side in { -1, 1 } do
		for i = 1, t.seats do
			local x = cx - t.length / 2 + (i - 0.5) * pitch
			table.insert(seats, spot("Seat", x, t.bench, cz + side * SEAT_IN, 0, -side))
		end
	end
	piece(list, "PicnicTable", cx, cz, t.length, t.depth, t.height, table.freeze(seats))
end

-- The boxes CampBuilder stands for a piece until (or unless) its mesh loads: a picnic table as a table between two
-- benches, its seats on the benches; any other piece as itself.
function Furniture.boxes(p: Piece): { Piece }
	if p.name ~= "PicnicTable" then
		return { p }
	end
	local t = Scale.PICNIC_TABLE
	local list: { Piece } = {}
	local benchDepth = 2 * (t.depth / 2 - SEAT_IN)
	piece(list, "Table", p.cx, p.cz, t.length, Scale.TABLE_WIDTH, t.height)
	for _, side in { -1, 1 } do
		piece(list, "Bench", p.cx, p.cz + side * SEAT_IN, t.length, benchDepth, t.bench)
	end
	return list
end

-- The mess hall for `people` (Scale.messHall): past the entry lane inside the door, rows of picnic tables end to end
-- across the hall, tablesPerSide each side of the centre aisle; ROW_AISLE between rows; the serving lane and the
-- counter on the back wall.
function Furniture.messHall(people: number): { Piece }
	local m = Scale.messHall(people)
	local t = Scale.PICNIC_TABLE
	local list: { Piece } = {}
	local z = -m.depth / 2 + Scale.CROWD_AISLE + t.depth / 2
	for _ = 1, m.rows do
		for _, side in { -1, 1 } do
			for i = 1, m.tablesPerSide do
				picnicTable(list, side * (Scale.CROWD_AISLE / 2 + (i - 0.5) * t.length), z)
			end
		end
		z += t.depth + Scale.ROW_AISLE
	end
	local counterLength = m.width - 2 * Scale.WALL_CLEAR
	piece(list, "Counter", 0, m.depth / 2 - Scale.COUNTER_DEPTH / 2, counterLength, Scale.COUNTER_DEPTH, COUNTER_HEIGHT)
	return list
end

-- The bunk slots of a room, in the order they fill: head to a side wall from the back wall forward, BUNK.gap apart,
-- left then right, when the two rows leave the aisle between them; then head to the back wall outward from the aisle,
-- each climbed into from its aisle side, as far as the side rows. Each slot is (cx, cz, sx, sz).
local function bunkSlots(spec: Scale.Building, aisle: number): { { number } }
	local b = Scale.BUNK
	local slots: { { number } } = {}
	local reach = spec.width / 2
	if spec.width - 2 * b.depth >= aisle - 1e-9 then
		reach = spec.width / 2 - b.depth
		local i = 0
		while (i + 1) * b.width + i * b.gap <= spec.depth + 1e-9 do
			local z = spec.depth / 2 - b.width / 2 - i * (b.width + b.gap)
			for _, side in { -1, 1 } do
				table.insert(slots, { side * (spec.width / 2 - b.depth / 2), z, b.depth, b.width })
			end
			i += 1
		end
	end
	local j = 0
	while aisle / 2 + j * (b.width + b.gap) + b.width <= reach + 1e-9 do
		local x = aisle / 2 + j * (b.width + b.gap) + b.width / 2
		for _, side in { -1, 1 } do
			table.insert(slots, { side * x, spec.depth / 2 - b.depth / 2, b.width, b.depth })
		end
		j += 1
	end
	return slots
end

-- A double bunk for every two sleepers, a single for an odd one over, in bunkSlots order, either side of `aisle`
-- from the door to the back wall. Each sleeper's spot is on a mattress, facing the room's middle. Errors when the
-- slots run out.
local function bunkRoom(spec: Scale.Building, sleepers: number, aisle: number): { Piece }
	local b = Scale.BUNK
	local bunks = math.ceil(sleepers / 2)
	local slots = bunkSlots(spec, aisle)
	if bunks > #slots then
		error(
			`{sleepers} sleepers need {bunks} bunks, which does not fit the {#slots} of a {spec.width} x {spec.depth} room`
		)
	end
	local list: { Piece } = {}
	for i = 1, bunks do
		local s = slots[i]
		local cx, cz = s[1], s[2]
		local alongX = s[3] > s[4]
		local fx, fz = if alongX then -math.sign(cx) else 0, if alongX then 0 else -1
		local single = i == bunks and sleepers % 2 == 1
		local spots = { spot("Lower", cx, b.lower, cz, fx, fz) }
		if not single then
			table.insert(spots, spot("Upper", cx, b.upper, cz, fx, fz))
		end
		local name = if single then "BunkSingle" else "BunkDouble"
		piece(list, name, cx, cz, s[3], s[4], if single then SINGLE_HEIGHT else b.height, table.freeze(spots))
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
	return bunkRoom(Scale.BUILDINGS.lodge, campers, Scale.CROWD_AISLE)
end

-- A small cabin sleeping `campers` (Scale.CAPACITY.cabin).
function Furniture.cabin(campers: number): { Piece }
	return bunkRoom(Scale.BUILDINGS.cabin, campers, Scale.ROW_AISLE)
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
