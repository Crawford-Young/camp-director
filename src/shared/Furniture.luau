--!strict
-- Furniture inside the walk-in shells, sized from the people each must hold (Scale.CAPACITY): the mess hall's picnic
-- tables and serving counter, the log bunks in lodges and small cabins, the arts & crafts pavilion's picnic tables,
-- the snack shack's counter, the office's desk and chairs, the washhouse's stalls and sinks. Each piece is in its
-- building's frame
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

-- A picnic table centred on (cx, cz), its benches along x (along z when `turned`), a seat spot every length / seats
-- facing across it.
local function picnicTable(list: { Piece }, cx: number, cz: number, turned: boolean?)
	local t = Scale.PICNIC_TABLE
	local pitch = t.length / t.seats
	local seats: { Spot } = {}
	for _, side in { -1, 1 } do
		for i = 1, t.seats do
			local along = -t.length / 2 + (i - 0.5) * pitch
			table.insert(
				seats,
				if turned
					then spot("Seat", cx + side * SEAT_IN, t.bench, cz + along, -side, 0)
					else spot("Seat", cx + along, t.bench, cz + side * SEAT_IN, 0, -side)
			)
		end
	end
	local sx, sz = if turned then t.depth else t.length, if turned then t.length else t.depth
	piece(list, "PicnicTable", cx, cz, sx, sz, t.height, table.freeze(seats))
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
	if math.abs(p.sx - t.length) > 1e-9 then -- turned: benches along z
		piece(list, "Table", p.cx, p.cz, Scale.TABLE_WIDTH, t.length, t.height)
		for _, side in { -1, 1 } do
			piece(list, "Bench", p.cx + side * SEAT_IN, p.cz, benchDepth, t.length, t.bench)
		end
	else
		piece(list, "Table", p.cx, p.cz, t.length, Scale.TABLE_WIDTH, t.height)
		for _, side in { -1, 1 } do
			piece(list, "Bench", p.cx, p.cz + side * SEAT_IN, t.length, benchDepth, t.bench)
		end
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

-- The bunk slots of a room, in the order they fill: head to a side wall, in rows BUNK.gap apart from the back wall, the
-- row nearest the door first (the back-wall bunks close the back corners in), left then right, when the two rows leave the aisle between them; then head to the back wall outward from the aisle,
-- each climbed into from its aisle side, as far as the side rows. Each slot is (cx, cz, sx, sz).
local function bunkSlots(spec: Scale.Building, aisle: number): { { number } }
	local b = Scale.BUNK
	local slots: { { number } } = {}
	local reach = spec.width / 2
	if spec.width - 2 * b.depth >= aisle - 1e-9 then
		reach = spec.width / 2 - b.depth
		for i = math.floor((spec.depth + b.gap) / (b.width + b.gap) + 1e-9) - 1, 0, -1 do
			local z = spec.depth / 2 - b.width / 2 - i * (b.width + b.gap)
			for _, side in { -1, 1 } do
				table.insert(slots, { side * (spec.width / 2 - b.depth / 2), z, b.depth, b.width })
			end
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
		-- A single is a plain cot: its sleeper lies on its top.
		local spots = { spot("Lower", cx, if single then SINGLE_HEIGHT else b.lower, cz, fx, fz) }
		if not single then
			table.insert(spots, spot("Upper", cx, b.upper, cz, fx, fz))
		end
		local name = if single then "BunkSingle" else "BunkDouble"
		piece(list, name, cx, cz, s[3], s[4], if single then SINGLE_HEIGHT else b.height, table.freeze(spots))
	end
	return list
end

-- The open arts & crafts pavilion seating `people` on its `width` x `depth` pad (origin its centre): picnic tables
-- turned so their benches run along z, end to end in columns no nearer the z edges than ARTS_EDGE, the columns a
-- ROW_AISLE apart and centred, at least a ROW_AISLE in from the x edges. Errors when they do not fit.
local ARTS_EDGE = 3
function Furniture.artsCrafts(people: number, width: number, depth: number): { Piece }
	local t = Scale.PICNIC_TABLE
	local tables = math.ceil(people / (2 * t.seats))
	local perColumn = math.floor((depth - 2 * ARTS_EDGE) / t.length + 1e-9)
	if perColumn < 1 then
		error(`a {t.length} long picnic table does not fit a {depth} deep pavilion`)
	end
	local columns = math.ceil(tables / perColumn)
	local total = columns * t.depth + (columns - 1) * Scale.ROW_AISLE
	if total > width - 2 * Scale.ROW_AISLE + 1e-9 then
		error(`{people} crafters need {total} of width, which does not fit a {width} wide pavilion`)
	end
	local list: { Piece } = {}
	local placed = 0
	for c = 1, columns do
		local n = math.min(perColumn, tables - placed)
		local x = -total / 2 + (c - 0.5) * t.depth + (c - 1) * Scale.ROW_AISLE
		for i = 1, n do
			picnicTable(list, x, (i - 0.5 - n / 2) * t.length, true)
		end
		placed += n
	end
	return list
end

-- The snack shack: a serving counter across the room from one side wall, leaving a ROW_AISLE pass at its other end
-- and a ROW_AISLE behind it for the staff, and the rest of the room on the door side for the queue.
function Furniture.snackShack(): { Piece }
	local s = Scale.BUILDINGS.snackShack
	local length = s.width - Scale.ROW_AISLE
	local list: { Piece } = {}
	local cz = s.depth / 2 - Scale.ROW_AISLE - Scale.COUNTER_DEPTH / 2
	piece(list, "Counter", -s.width / 2 + length / 2, cz, length, Scale.COUNTER_DEPTH, COUNTER_HEIGHT)
	return list
end

-- The camp office: a desk across the room a ROW_AISLE in from the back wall, its chair behind it facing the door and
-- two visitor chairs in front facing it; the floor by the door stays clear for the buy pads.
local DESK_LENGTH, DESK_DEPTH = 6, 3
local CHAIR = 2 -- a chair's footprint each way; its seat is a picnic bench's height
function Furniture.office(): { Piece }
	local s = Scale.BUILDINGS.office
	local seat = Scale.PICNIC_TABLE.bench
	local list: { Piece } = {}
	local back = s.depth / 2 - Scale.ROW_AISLE
	piece(list, "Desk", 0, back - DESK_DEPTH / 2, DESK_LENGTH, DESK_DEPTH, TABLE_HEIGHT)
	local z = back + CHAIR / 2
	piece(list, "Chair", 0, z, CHAIR, CHAIR, seat, table.freeze({ spot("Seat", 0, seat, z, 0, -1) }))
	z = back - DESK_DEPTH - CHAIR / 2
	for _, side in { -1, 1 } do
		local x = side * DESK_LENGTH / 4
		piece(list, "Chair", x, z, CHAIR, CHAIR, seat, table.freeze({ spot("Seat", x, seat, z, 0, 1) }))
	end
	return list
end

-- The washhouse: stall partitions out from one side wall, a stall STALL_WIDTH wide each from the back wall forward
-- while a ROW_AISLE is left by the front wall; a sink counter along the other side wall; the middle clear.
local STALL_WIDTH, STALL_DEPTH, STALL_HEIGHT, PARTITION = 3, 4, 7, 0.25
local SINK_DEPTH, SINK_HEIGHT = 2, 3
function Furniture.washhouse(): { Piece }
	local s = Scale.BUILDINGS.washhouse
	local list: { Piece } = {}
	for k = 1, math.floor((s.depth - Scale.ROW_AISLE) / STALL_WIDTH + 1e-9) do
		local cz = s.depth / 2 - k * STALL_WIDTH
		piece(list, "Stall", -s.width / 2 + STALL_DEPTH / 2, cz, STALL_DEPTH, PARTITION, STALL_HEIGHT)
	end
	local length = s.depth - 2 * Scale.ROW_AISLE
	piece(list, "Sinks", s.width / 2 - SINK_DEPTH / 2, 0, SINK_DEPTH, length, SINK_HEIGHT)
	return list
end

-- A lodge sleeping `campers`: Scale.CAPACITY.lodge at its top level. A lower level has the first of its bunks.
function Furniture.lodge(campers: number): { Piece }
	return bunkRoom(Scale.BUILDINGS.lodge, campers, Scale.CROWD_AISLE)
end

-- A small cabin sleeping `campers` (Scale.CAPACITY.cabin).
function Furniture.cabin(campers: number): { Piece }
	return bunkRoom(Scale.BUILDINGS.cabin, campers, Scale.ROW_AISLE)
end

-- The furniture CampBuilder stands in a site's shell when the site is built: a lodge's for `beds`, by default its top
-- level's (Spots stands campers clear of those, so clear of every lower level's too).
function Furniture.forSite(id: string, beds: number?): { Piece }
	local kind = Sites.shellKind(id)
	if kind == "messHall" then
		return Furniture.messHall(Scale.CAPACITY.messHall)
	elseif kind == "lodge" then
		return Furniture.lodge(beds or Scale.CAPACITY.lodge)
	elseif kind == "cabin" then
		return Furniture.cabin(Scale.CAPACITY.cabin)
	elseif kind == "snackShack" then
		return Furniture.snackShack()
	elseif kind == "office" then
		return Furniture.office()
	elseif kind == "washhouse" then
		return Furniture.washhouse()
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
