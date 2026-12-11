--!strict
-- Furniture inside the walk-in shells, sized from the people each must hold at full camp (Scale.CAPACITY). Every
-- piece is in its building's frame: the origin the inside's centre at floor level, the door in the -Z wall.
local Furniture = require("../src/shared/Furniture")
local Harness = require("./harness")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

type Piece = Furniture.Piece

local function overlaps(a: Piece, b: Piece): boolean
	return math.abs(a.cx - b.cx) < (a.sx + b.sx) / 2 - 1e-9 and math.abs(a.cz - b.cz) < (a.sz + b.sz) / 2 - 1e-9
end

local function inRect(p: Piece, xMin: number, xMax: number, zMin: number, zMax: number): boolean
	return p.cx + p.sx / 2 > xMin + 1e-9
		and p.cx - p.sx / 2 < xMax - 1e-9
		and p.cz + p.sz / 2 > zMin + 1e-9
		and p.cz - p.sz / 2 < zMax - 1e-9
end

-- Inside the walls, out of the doorway (the door's width, CROWD_AISLE deep inside it), out of the aisle from the
-- door (aisle wide, from the front wall to aisleEnd), and off every other piece.
local function expectPlaced(label: string, pieces: { Piece }, spec: Scale.Building, aisle: number, aisleEnd: number)
	local w, d = spec.width, spec.depth
	local door = Scale.doorSize(spec.door :: Scale.Door).width
	for i, p in pieces do
		if math.abs(p.cx) + p.sx / 2 > w / 2 + 1e-9 or math.abs(p.cz) + p.sz / 2 > d / 2 + 1e-9 then
			error(`{label} {p.name} {i} pokes through a wall`)
		end
		if inRect(p, -door / 2, door / 2, -d / 2, -d / 2 + Scale.CROWD_AISLE) then
			error(`{label} {p.name} {i} stands in the doorway`)
		end
		if inRect(p, -aisle / 2, aisle / 2, -d / 2, aisleEnd) then
			error(`{label} {p.name} {i} stands in the aisle from the door`)
		end
		if p.sy <= 0 then
			error(`{label} {p.name} {i} has no height`)
		end
		for j = i + 1, #pieces do
			if overlaps(p, pieces[j]) then
				error(`{label} {p.name} {i} overlaps {pieces[j].name} {j}`)
			end
		end
	end
end

local function count(pieces: { Piece }, name: string): number
	local n = 0
	for _, p in pieces do
		if p.name == name then
			n += 1
		end
	end
	return n
end

-- A seat is SEAT_WIDTH of bench.
local function seats(pieces: { Piece }): number
	local n = 0
	for _, p in pieces do
		if p.name == "Bench" then
			n += math.floor(math.max(p.sx, p.sz) / Scale.SEAT_WIDTH + 1e-9)
		end
	end
	return n
end

-- The named spots (seats or sleep spots) every piece carries, with the piece each belongs to.
local function spots(pieces: { Piece }, name: string?): { { spot: Furniture.Spot, piece: Piece } }
	local list = {}
	for _, p in pieces do
		for _, s in p.spots or {} do
			if name == nil or s.name == name then
				table.insert(list, { spot = s, piece = p })
			end
		end
	end
	return list
end

-- A spot over its piece's footprint, facing level along a unit vector.
local function expectOver(label: string, s: Furniture.Spot, p: Piece)
	if math.abs(s.x - p.cx) > p.sx / 2 + 1e-9 or math.abs(s.z - p.cz) > p.sz / 2 + 1e-9 then
		error(`{label} {s.name} at ({s.x}, {s.z}) is off its {p.name}`)
	end
	expect(s.faceX * s.faceX + s.faceZ * s.faceZ).toBeCloseTo(1, 1e-9)
end

local function sleepers(pieces: { Piece }): number
	return 2 * count(pieces, "BunkDouble") + count(pieces, "BunkSingle")
end

local function siteById(id: string): Sites.Site
	for _, s in Sites.all() do
		if s.id == id then
			return s
		end
	end
	error(`no site {id}`)
end

-- The full camp's mess hall and the front of its counter.
local function hall(): ({ Piece }, number)
	local pieces = Furniture.messHall(Scale.CAPACITY.messHall)
	local counter = 0
	for _, p in pieces do
		if p.name == "Counter" then
			counter = p.cz - p.sz / 2
		end
	end
	return pieces, counter
end

describe("Furniture.messHall", function()
	local spec = Scale.BUILDINGS.messHall
	local t = Scale.PICNIC_TABLE

	it("seats the full camp at picnic tables, 3 seats a bench side, 6 a table", function()
		local pieces = hall()
		local m = Scale.messHall(Scale.CAPACITY.messHall)
		expect(count(pieces, "PicnicTable")).toBe(2 * m.tablesPerSide * m.rows)
		expect(count(pieces, "Bench")).toBe(0)
		expect(count(pieces, "Table")).toBe(0)
		expect(#spots(pieces, "Seat") >= Scale.FULL_CAMP.people).toBe(true)
		for _, p in pieces do
			if p.name == "PicnicTable" then
				expect(p.sx).toBe(t.length)
				expect(p.sz).toBe(t.depth)
				expect(p.sy).toBe(t.height)
				expect(#(p.spots :: { Furniture.Spot })).toBe(2 * t.seats)
			end
		end
	end)

	it("faces every seat across its table at bench height, 3 to a side", function()
		local pieces = hall()
		for _, p in pieces do
			if p.name == "PicnicTable" then
				local near, far = 0, 0
				for _, s in p.spots :: { Furniture.Spot } do
					expectOver("mess hall", s, p)
					expect(s.y).toBe(t.bench)
					expect((p.cx - s.x) * s.faceX + (p.cz - s.z) * s.faceZ > 0).toBe(true)
					if s.z < p.cz then
						near += 1
					else
						far += 1
					end
				end
				expect(near).toBe(t.seats)
				expect(far).toBe(t.seats)
			end
		end
	end)

	it("keeps every piece inside the walls, out of the doorway and the centre aisle, apart", function()
		local pieces, counter = hall()
		expectPlaced("mess hall", pieces, spec, Scale.CROWD_AISLE, counter)
	end)

	it("runs a serving counter along the back wall, a crowd aisle clear in front of it", function()
		local pieces, counter = hall()
		expect(count(pieces, "Counter")).toBe(1)
		for _, p in pieces do
			if p.name == "Counter" then
				expect(p.cz + p.sz / 2).toBeCloseTo(spec.depth / 2, 1e-9)
			elseif inRect(p, -spec.width / 2, spec.width / 2, counter - Scale.CROWD_AISLE, counter) then
				error(`mess hall {p.name} blocks the serving lane`)
			end
		end
	end)

	it("stands tables end to end in a row, 4 clear along the walls and 4 between rows", function()
		local pieces = hall()
		for _, p in pieces do
			if p.name ~= "Counter" then
				expect(math.abs(p.cx) + p.sx / 2 <= spec.width / 2 - Scale.WALL_CLEAR + 1e-9).toBe(true)
				expect(p.cz - p.sz / 2 >= -spec.depth / 2 + Scale.WALL_CLEAR - 1e-9).toBe(true)
			end
		end
		for _, a in pieces do
			for _, b in pieces do
				if a.name == "PicnicTable" and b.name == "PicnicTable" and a ~= b then
					local dx, dz = math.abs(a.cx - b.cx), b.cz - a.cz
					if math.abs(dz) < 1e-9 and a.cx * b.cx > 0 and dx < t.length + 1e-9 then
						expect(dx).toBeCloseTo(t.length, 1e-9) -- end to end
					elseif math.abs(a.cx - b.cx) < 1e-9 and dz > 0 and dz - t.depth < Scale.ROW_AISLE - 1e-9 then
						error(`table rows {dz - t.depth} apart`)
					end
				end
			end
		end
	end)

	it("falls back to a table and two benches inside a picnic table's footprint, a bench under every seat", function()
		local p = hall()[1]
		expect(p.name).toBe("PicnicTable")
		local boxes = Furniture.boxes(p)
		expect(count(boxes, "Table")).toBe(1)
		expect(count(boxes, "Bench")).toBe(2)
		for _, b in boxes do
			expect(math.abs(b.cx - p.cx) + b.sx / 2 <= p.sx / 2 + 1e-9).toBe(true)
			expect(math.abs(b.cz - p.cz) + b.sz / 2 <= p.sz / 2 + 1e-9).toBe(true)
		end
		for _, s in p.spots :: { Furniture.Spot } do
			local under = false
			for _, b in boxes do
				if b.name == "Bench" and math.abs(s.z - b.cz) <= b.sz / 2 and math.abs(b.sy - s.y) < 1e-9 then
					under = true
				end
			end
			expect(under).toBe(true)
		end
		local bunk = Furniture.cabin(3)[1]
		expect(#Furniture.boxes(bunk)).toBe(1)
	end)
end)

-- Every bunk: Scale.BUNK's footprint, head against a wall, a long side clear BUNK_GAP for climbing in (or on the
-- aisle), and a sleep spot on each mattress over it.
local function expectBunks(label: string, pieces: { Piece }, spec: Scale.Building)
	local b = Scale.BUNK
	for i, p in pieces do
		expect(math.max(p.sx, p.sz)).toBe(b.depth)
		expect(math.min(p.sx, p.sz)).toBe(b.width)
		local alongX = p.sx > p.sz
		local headed = if alongX
			then math.abs(math.abs(p.cx) + p.sx / 2 - spec.width / 2) < 1e-9
			else math.abs(math.abs(p.cz) + p.sz / 2 - spec.depth / 2) < 1e-9
		if not headed then
			error(`{label} bunk {i} has no wall at its head`)
		end
		local clear = false
		for _, side in { -1, 1 } do
			local lane: Piece = if alongX
				then { name = "Lane", cx = p.cx, cz = p.cz + side * (p.sz + b.gap) / 2, sx = p.sx, sz = b.gap, sy = 1 }
				else {
					name = "Lane",
					cx = p.cx + side * (p.sx + b.gap) / 2,
					cz = p.cz,
					sx = b.gap,
					sz = p.sz,
					sy = 1,
				}
			local free = math.abs(lane.cx) + lane.sx / 2 <= spec.width / 2 + 1e-9
				and math.abs(lane.cz) + lane.sz / 2 <= spec.depth / 2 + 1e-9
			for j, q in pieces do
				if j ~= i and overlaps(lane, q) then
					free = false
				end
			end
			clear = clear or free
		end
		if not clear then
			error(`{label} bunk {i} has no clear side to climb in from`)
		end
		local names = {}
		for _, s in p.spots or {} do
			expectOver(label, s, p)
			names[s.name] = s.y
		end
		expect(names.Lower).toBe(b.lower)
		if p.name == "BunkDouble" then
			expect(names.Upper).toBe(b.upper)
			expect(#(p.spots :: { Furniture.Spot })).toBe(2)
			expect(p.sy).toBe(b.height)
		else
			expect(#(p.spots :: { Furniture.Spot })).toBe(1)
		end
	end
	expect(#spots(pieces)).toBe(sleepers(pieces))
end

describe("Furniture bunk rooms", function()
	it("sleeps 16 in a lodge as 8 log double bunks either side of a 6 wide aisle", function()
		local spec = Scale.BUILDINGS.lodge
		local pieces = Furniture.lodge(Scale.CAPACITY.lodge)
		expect(count(pieces, "BunkDouble")).toBe(8)
		expect(sleepers(pieces)).toBe(16)
		expectPlaced("lodge", pieces, spec, Scale.CROWD_AISLE, spec.depth / 2)
		expectBunks("lodge", pieces, spec)
	end)

	it("shows a lodge's first level as 2 double bunks, and grows with the camper count", function()
		local pieces = Furniture.lodge(Scale.CAPACITY.lodgeStart)
		expect(count(pieces, "BunkDouble")).toBe(2)
		expect(sleepers(pieces)).toBe(4)
		expect(sleepers(Furniture.lodge(10))).toBe(10)
		expectBunks("lodge of 10", Furniture.lodge(10), Scale.BUILDINGS.lodge)
	end)

	it("keeps every lodge bunk on the lodge's 38 x 28 pad", function()
		local spec = Scale.BUILDINGS.lodge
		expect(spec.width + 2 * Scale.WALL).toBe(Scale.LODGE_PAD.width)
		expect(spec.depth + 2 * Scale.WALL).toBe(Scale.LODGE_PAD.depth)
	end)

	it("sleeps 3 in a small cabin: a double and a single, a 4 wide path clear from the door", function()
		local spec = Scale.BUILDINGS.cabin
		local pieces = Furniture.cabin(Scale.CAPACITY.cabin)
		expect(count(pieces, "BunkDouble")).toBe(1)
		expect(count(pieces, "BunkSingle")).toBe(1)
		expect(sleepers(pieces)).toBe(3)
		expectPlaced("cabin", pieces, spec, Scale.ROW_AISLE, spec.depth / 2)
		expectBunks("cabin", pieces, spec)
	end)

	it("refuses more campers than the room holds", function()
		expect(function()
			Furniture.lodge(40)
		end).toThrow("does not fit")
		expect(function()
			Furniture.lodge(18)
		end).toThrow("does not fit")
	end)
end)

describe("Furniture.forSite", function()
	it("furnishes the mess hall, every lodge at its first level and every small cabin", function()
		expect(#spots(Furniture.forSite("mess_hall"), "Seat")).toBe(#spots(hall(), "Seat"))
		expect(sleepers(Furniture.forSite("lodge_3"))).toBe(Scale.CAPACITY.lodgeStart)
		expect(sleepers(Furniture.forSite("cabin_8"))).toBe(Scale.CAPACITY.cabin)
		expect(#Furniture.forSite("flagpole_green")).toBe(0)
	end)

	it("fits every walk-in shell plus its walls on its site's pad", function()
		for _, s in Sites.all() do
			local kind = Sites.shellKind(s.id)
			if kind then
				local b = Scale.BUILDINGS[kind]
				if b.width + 2 * Scale.WALL > s.w + 1e-9 or b.depth + 2 * Scale.WALL > s.d + 1e-9 then
					error(`{s.id}'s {kind} {b.width} x {b.depth} plus walls overhangs its {s.w} x {s.d} pad`)
				end
			end
		end
		expect(siteById("mess_hall").w).toBe(Scale.BUILDINGS.messHall.width + 2 * Scale.WALL)
	end)
end)

describe("Furniture.artsCrafts", function()
	local Props = require("../src/shared/Props")
	local site = siteById("arts_crafts")
	local pieces = Furniture.forSite("arts_crafts")

	it("seats the craft hut's 24 on benches, both sides of every table", function()
		expect(seats(pieces) >= Scale.CAPACITY.craftHut).toBe(true)
		expect(count(pieces, "Bench")).toBe(2 * count(pieces, "Table"))
	end)

	it("stands every piece on the pad, off the pavilion posts and every other piece", function()
		local posts = Props.at("arts_crafts")
		expect(#posts >= 4).toBe(true)
		for i, p in pieces do
			expect(p.sy > 0).toBe(true)
			if math.abs(p.cx) + p.sx / 2 > site.w / 2 or math.abs(p.cz) + p.sz / 2 > site.d / 2 then
				error(`{p.name} {i} leaves the {site.w} x {site.d} pad`)
			end
			for _, q in posts do
				local post = { name = q.name, cx = q.x - site.x, cz = q.z - site.z, sx = q.sx, sz = q.sz, sy = 1 }
				if overlaps(p, post) then
					error(`{p.name} {i} stands on a pavilion post`)
				end
			end
			for j = i + 1, #pieces do
				if overlaps(p, pieces[j]) then
					error(`{p.name} {i} overlaps {pieces[j].name} {j}`)
				end
			end
		end
	end)

	it("keeps a row aisle between tables' benches and a row aisle in from the pad's edges", function()
		for i, p in pieces do
			for j = i + 1, #pieces do
				local q = pieces[j]
				local apart = math.abs(p.cz - q.cz) - (p.sz + q.sz) / 2
				local tableBetween = false -- benches either side of one table face across it
				for _, t in pieces do
					if
						t.name == "Table"
						and (t.cz - p.cz) * (t.cz - q.cz) < 0
						and apart <= Scale.TABLE_WIDTH + 1e-9
					then
						tableBetween = true
					end
				end
				if p.name == "Bench" and q.name == "Bench" and not tableBetween and apart < Scale.ROW_AISLE - 1e-9 then
					error(`benches {i} and {j} are {apart} apart`)
				end
			end
			expect(site.w / 2 - (math.abs(p.cx) + p.sx / 2) >= Scale.ROW_AISLE - 1e-9).toBe(true)
			expect(site.d / 2 - (math.abs(p.cz) + p.sz / 2) >= 3 - 1e-9).toBe(true)
		end
	end)
end)
