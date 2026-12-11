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

	it("seats the full camp on benches, both sides of every table", function()
		local pieces, counter = hall()
		expect(seats(pieces) >= Scale.FULL_CAMP.people).toBe(true)
		expect(count(pieces, "Bench")).toBe(2 * count(pieces, "Table"))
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

	it("keeps 4 clear along the walls and 4 between table rows", function()
		local pieces, counter = hall()
		for _, p in pieces do
			if p.name ~= "Counter" then
				expect(math.abs(p.cx) + p.sx / 2 <= spec.width / 2 - Scale.WALL_CLEAR + 1e-9).toBe(true)
				expect(p.cz - p.sz / 2 >= -spec.depth / 2 + Scale.WALL_CLEAR - 1e-9).toBe(true)
			end
		end
		-- tables in successive rows on the same side: their benches ROW_AISLE apart
		local unit = Scale.TABLE_WIDTH + 2 * Scale.BENCH_DEPTH
		for _, t in pieces do
			for _, u in pieces do
				if t.name == "Table" and u.name == "Table" and t.cx == u.cx and t.cz < u.cz then
					local gap = u.cz - t.cz - unit
					if gap < Scale.ROW_AISLE - 1e-9 then
						error(`table rows {gap} apart`)
					end
				end
			end
		end
	end)
end)

describe("Furniture bunk rooms", function()
	it("sleeps 16 in a lodge as 8 double bunks either side of a 6 wide aisle", function()
		local pieces = Furniture.lodge(Scale.CAPACITY.lodge)
		expect(count(pieces, "BunkDouble")).toBe(8)
		expect(sleepers(pieces)).toBe(16)
		expectPlaced("lodge", pieces, Scale.BUILDINGS.lodge, Scale.CROWD_AISLE, Scale.BUILDINGS.lodge.depth / 2)
	end)

	it("shows a lodge's first level as 2 double bunks, and grows with the camper count", function()
		local pieces = Furniture.lodge(Scale.CAPACITY.lodgeStart)
		expect(count(pieces, "BunkDouble")).toBe(2)
		expect(sleepers(pieces)).toBe(4)
		expect(sleepers(Furniture.lodge(10))).toBe(10)
	end)

	it("keeps every lodge bunk on the lodge's 38 x 28 pad", function()
		local spec = Scale.BUILDINGS.lodge
		expect(spec.width + 2 * Scale.WALL).toBe(Scale.LODGE_PAD.width)
		expect(spec.depth + 2 * Scale.WALL).toBe(Scale.LODGE_PAD.depth)
	end)

	it("sleeps 3 in a small cabin: a double and a single, a 4 wide path clear from the door", function()
		local pieces = Furniture.cabin(Scale.CAPACITY.cabin)
		expect(count(pieces, "BunkDouble")).toBe(1)
		expect(count(pieces, "BunkSingle")).toBe(1)
		expect(sleepers(pieces)).toBe(3)
		expectPlaced("cabin", pieces, Scale.BUILDINGS.cabin, Scale.ROW_AISLE, Scale.BUILDINGS.cabin.depth / 2)
	end)

	it("refuses more campers than the room holds", function()
		expect(function()
			Furniture.lodge(40)
		end).toThrow("does not fit")
	end)
end)

describe("Furniture.forSite", function()
	it("furnishes the mess hall, every lodge at its first level and every small cabin", function()
		expect(seats(Furniture.forSite("mess_hall"))).toBe(seats(Furniture.messHall(Scale.CAPACITY.messHall)))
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
