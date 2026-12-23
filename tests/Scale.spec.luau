--!strict
-- Scale numbers are Gemini's reviewed layout dataset (valley_sites.json, meta.scale_rules), embedded here as literals
-- because CI has no docs folder: the spec never reads the JSON.
local Harness = require("./harness")
local Scale = require("../src/shared/Scale")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- meta.scale_rules, numbers only (the dataset writes sizes as "6x9", "38x28", ...).
local RULES = {
	character_height = 5.5,
	door_single = { 6, 9 },
	door_double = { 10, 10 },
	cabin_wall_plate = 12,
	mess_hall_ceiling = 20,
	pavilion_ceiling = 24,
	main_street_width = 14,
	footpath_width = 10,
	county_road_width = 24,
	lodge_pad = { 38, 28 },
	small_cabin_pad = { 22, 20 },
}

-- The dataset's reserved pads per building kind (width, depth) the inside size plus two walls must fit.
local PADS: { [string]: { number } } = {
	lodge = { 38, 28 },
	messHall = { 61, 47.8 }, -- grown from the dataset's 44 x 32 to seat the full camp at picnic tables (Scale.messHall)
	office = { 32, 24 },
	gatehouse = { 38, 18 },
	washhouse = { 22, 18 },
	snackShack = { 18, 16 },
}

-- A pair constant may be an array { w, d } or a table with width/depth.
local function dims(t: any): (number, number)
	return t[1] or t.width or t.w, t[2] or t.depth or t.d
end

-- The character a door must let through (Roblox's default R15 size, the dataset's character_height).
local CHARACTER_WIDTH = 2

describe("Scale constants", function()
	it("pins the doors", function()
		expect(Scale.DOOR_SINGLE.width).toBe(RULES.door_single[1])
		expect(Scale.DOOR_SINGLE.height).toBe(RULES.door_single[2])
		expect(Scale.DOOR_DOUBLE.width).toBe(RULES.door_double[1])
		expect(Scale.DOOR_DOUBLE.height).toBe(RULES.door_double[2])
	end)

	it("pins the building heights", function()
		expect(Scale.CABIN_WALL_PLATE).toBe(RULES.cabin_wall_plate)
		expect(Scale.MESS_HALL_CEILING).toBe(RULES.mess_hall_ceiling)
		expect(Scale.PAVILION_CEILING).toBe(RULES.pavilion_ceiling)
	end)

	it("pins the path and road widths", function()
		expect(Scale.MAIN_STREET_WIDTH).toBe(RULES.main_street_width)
		expect(Scale.FOOTPATH_WIDTH).toBe(RULES.footpath_width)
		expect(Scale.ROAD_WIDTH).toBe(RULES.county_road_width)
	end)

	it("pins the stair slope (0.75 riser x 1.5 tread, 6 stud landing, at most 12 steps a flight)", function()
		expect(Scale.STEP_RISE).toBe(0.75)
		expect(Scale.STEP_TREAD).toBe(1.5)
		expect(Scale.LANDING_DEPTH).toBe(6)
		expect(Scale.STEPS_PER_FLIGHT_MAX).toBe(12)
		expect(Scale.STEP_RISE / Scale.STEP_TREAD).toBeCloseTo(0.5)
	end)

	it("pins the reserved pads, the wall and the walkable grade", function()
		local lw, ld = dims(Scale.LODGE_PAD)
		expect(lw).toBe(RULES.lodge_pad[1])
		expect(ld).toBe(RULES.lodge_pad[2])
		local cw, cd = dims(Scale.SMALL_CABIN_PAD)
		expect(cw).toBe(RULES.small_cabin_pad[1])
		expect(cd).toBe(RULES.small_cabin_pad[2])
		local iw, id = dims(Scale.SMALL_CABIN_INSIDE)
		expect(iw).toBe(20)
		expect(id).toBe(16)
		expect(Scale.WALL).toBe(1)
		expect(Scale.WALK_GRADE_MAX).toBe(0.35)
	end)

	it("lets a character through each door with the ceiling above it", function()
		for _, door in { Scale.DOOR_SINGLE, Scale.DOOR_DOUBLE } do
			expect(door.width > CHARACTER_WIDTH).toBe(true)
			expect(door.height > RULES.character_height).toBe(true)
		end
		expect(Scale.CABIN_WALL_PLATE >= Scale.DOOR_SINGLE.height + 1).toBe(true)
		expect(Scale.MESS_HALL_CEILING >= Scale.DOOR_DOUBLE.height + 1).toBe(true)
	end)
end)

describe("Scale.BUILDINGS", function()
	it("has every kind of the dataset", function()
		for _, kind in { "cabin", "lodge", "messHall", "office", "gatehouse", "washhouse", "snackShack", "pavilion" } do
			if Scale.BUILDINGS[kind] == nil then
				error(`missing building kind {kind}`)
			end
		end
	end)

	it("sizes the small cabin 20 x 16 inside, 12 high, single door", function()
		local c = Scale.BUILDINGS.cabin
		expect(c.width).toBe(20)
		expect(c.depth).toBe(16)
		expect(c.ceiling).toBe(12)
		expect(c.door).toBe("single")
		local iw, id = dims(Scale.SMALL_CABIN_INSIDE)
		expect(c.width).toBe(iw)
		expect(c.depth).toBe(id)
	end)

	it("gives the mess hall a 20 high ceiling and double doors", function()
		expect(Scale.BUILDINGS.messHall.ceiling).toBe(Scale.MESS_HALL_CEILING)
		expect(Scale.BUILDINGS.messHall.door).toBe("double")
	end)

	it("gives the lodge double doors and the office a single door", function()
		expect(Scale.BUILDINGS.lodge.door).toBe("double")
		expect(Scale.BUILDINGS.office.door).toBe("single")
	end)

	it("fits every kind's inside plus its two walls on the dataset pad", function()
		for kind, pad in PADS do
			local b = Scale.BUILDINGS[kind]
			if b == nil then
				error(`missing building kind {kind}`)
			end
			if b.width + 2 * Scale.WALL > pad[1] or b.depth + 2 * Scale.WALL > pad[2] then
				error(`{kind} {b.width} x {b.depth} plus walls does not fit the {pad[1]} x {pad[2]} pad`)
			end
		end
	end)

	it("makes the pavilion open-sided, 24 high", function()
		expect(Scale.BUILDINGS.pavilion.open).toBe(true)
		expect(Scale.BUILDINGS.pavilion.ceiling).toBe(Scale.PAVILION_CEILING)
	end)

	it("lets a character through every enclosed kind's door, ceiling at least door height + 1", function()
		local enclosed = 0
		for kind, b in Scale.BUILDINGS do
			if b.open ~= true then
				enclosed += 1
				local door = if b.door == "single"
					then Scale.DOOR_SINGLE
					elseif b.door == "double" then Scale.DOOR_DOUBLE
					else nil
				if door == nil then
					error(`{kind} door must be "single" or "double", got {b.door}`)
				end
				expect(door.width > CHARACTER_WIDTH).toBe(true)
				expect(door.height > RULES.character_height).toBe(true)
				if b.ceiling < door.height + 1 then
					error(`{kind} ceiling {b.ceiling} is under its door height {door.height} + 1`)
				end
				if b.width < door.width + 2 or b.depth < door.width + 2 then
					error(`{kind} is too small for its door`)
				end
			end
		end
		expect(enclosed >= 7).toBe(true)
	end)
end)

describe("Scale.CAPACITY", function()
	it("counts the full camp: 4 lodges x 16 and 8 cabins x 3 campers, 10 counselors, 8 staff", function()
		local c = Scale.CAPACITY
		expect(c.lodge).toBe(16)
		expect(c.cabin).toBe(3)
		expect(Scale.FULL_CAMP.campers).toBe(4 * 16 + 8 * 3)
		expect(Scale.FULL_CAMP.people).toBe(88 + 10 + 8)
		expect(c.messHall).toBe(Scale.FULL_CAMP.people)
		expect(c.campfire).toBe(Scale.FULL_CAMP.people)
		expect(c.craftHut).toBe(24)
	end)
end)

describe("Scale.messHall", function()
	it(
		"lays out rows of picnic tables end to end either side of a 6 wide centre aisle, a serving lane and counter behind",
		function()
			local m = Scale.messHall(Scale.CAPACITY.messHall)
			local t = Scale.PICNIC_TABLE
			-- each row: tablesPerSide tables each side of the aisle, t.seats on each of a table's two benches
			local seats = m.rows * 2 * m.tablesPerSide * 2 * t.seats
			expect(seats >= 106).toBe(true)
			-- the layout spans: an entry lane + table rows + 4 between rows + serving lane + counter; aisle + tables + 4 clear
			expect(m.depth).toBeCloseTo(
				Scale.CROWD_AISLE
					+ m.rows * t.depth
					+ (m.rows - 1) * Scale.ROW_AISLE
					+ Scale.CROWD_AISLE
					+ Scale.COUNTER_DEPTH,
				1e-9
			)
			expect(m.width).toBeCloseTo(
				2 * (Scale.CROWD_AISLE / 2 + m.tablesPerSide * t.length + Scale.WALL_CLEAR),
				1e-9
			)
		end
	)

	it(
		"picks the layout with the least wall: 59 x 45.8 inside, 3 rows of 3 tables a side (108 seats) for 106",
		function()
			local m = Scale.messHall(106)
			expect(m.tablesPerSide).toBe(3)
			expect(m.rows).toBe(3)
			expect(m.width).toBeCloseTo(59, 1e-9)
			expect(m.depth).toBeCloseTo(45.8, 1e-9)
			local b = Scale.BUILDINGS.messHall
			expect(b.width).toBe(m.width)
			expect(b.depth).toBe(m.depth)
		end
	)

	it("shrinks with fewer people", function()
		local m = Scale.messHall(20)
		expect(m.rows * 4 * m.tablesPerSide * Scale.PICNIC_TABLE.seats >= 20).toBe(true)
		expect(m.width * m.depth < 59 * 45.8).toBe(true)
	end)
end)
