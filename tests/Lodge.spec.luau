--!strict
-- A lodge's four levels (Scale.LODGE_LEVELS) and the shell Greybox.lodge builds for each, in the shell's own frame:
-- its origin `z` studs behind the site's centre, the door facing -Z. Site-frame z is the shell's plus `z`.

local Economy = require("../src/shared/Economy")
local Furniture = require("../src/shared/Furniture")
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Scale = require("../src/shared/Scale")
local fingerprint = require("./fingerprint")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local BEDS = Economy.DEFAULT.lodgeBeds
local FULL = Scale.BUILDINGS.lodge
local PAD = Scale.LODGE_PAD
local FRONT = -FULL.depth / 2 -- the front wall's inner face, site frame
local DOOR = Scale.DOOR_DOUBLE
local EPS = 0.01

local SHELLS = {}
for level, beds in BEDS do
	SHELLS[level] = Greybox.lodge(Scale.lodgeShell(beds), Furniture.lodge(beds))
end

type Span = { name: string, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number }

-- Every box and solid as the site-frame box round it.
local function spans(shell: any): { Span }
	local out = {}
	for _, list in { shell.boxes, shell.solids } do
		for _, p in list do
			local yaw, tilt = p.yaw or 0, p.tilt or 0
			local c, s = math.abs(math.cos(yaw)), math.abs(math.sin(yaw))
			local ct, st = math.abs(math.cos(tilt)), math.abs(math.sin(tilt))
			local ly, lz = ct * p.sy + st * p.sz, st * p.sy + ct * p.sz
			local hx, hy, hz = (c * p.sx + s * lz) / 2, ly / 2, (s * p.sx + c * lz) / 2
			table.insert(out, {
				name = p.name,
				x0 = p.cx - hx,
				x1 = p.cx + hx,
				y0 = p.cy - hy,
				y1 = p.cy + hy,
				z0 = p.cz + shell.z - hz,
				z1 = p.cz + shell.z + hz,
			})
		end
	end
	return out
end

local function hit(list: { Span }, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number): string?
	for _, p in list do
		if p.x0 < x1 and p.x1 > x0 and p.y0 < y1 and p.y1 > y0 and p.z0 < z1 and p.z1 > z0 then
			return p.name
		end
	end
	return nil
end

local function count(list: { any }, prefix: string): number
	local n = 0
	for _, p in list do
		n += if string.sub(p.name, 1, #prefix) == prefix then 1 else 0
	end
	return n
end

-- The spans without the lit panes, for what is built of the openings themselves.
local function unpaned(shell: any): { Span }
	local out = {}
	for _, s in spans(shell) do
		if string.sub(s.name, 1, 4) ~= "Pane" then
			table.insert(out, s)
		end
	end
	return out
end

describe("Scale.LODGE_LEVELS", function()
	it("has a level for each of the economy's lodge beds, and the top one for no beds named", function()
		expect(#Scale.LODGE_LEVELS).toBe(#BEDS)
		for level, beds in BEDS do
			expect(Scale.lodgeShell(beds).beds).toBe(beds)
			expect(Scale.lodgeShell(beds)).toBe(Scale.LODGE_LEVELS[level])
		end
		expect(Scale.lodgeShell(nil)).toBe(Scale.LODGE_LEVELS[#BEDS])
		expect((pcall(Scale.lodgeShell, 5))).toBe(false)
	end)

	it("grows to the lodge's footprint at the top and never past it", function()
		local depth = 0
		for _, l in Scale.LODGE_LEVELS do
			expect(l.depth >= depth and l.depth <= FULL.depth).toBe(true)
			depth = l.depth
		end
		expect(depth).toBe(FULL.depth)
	end)

	it("is clearly bigger at every level: more room inside and a ridge at least 4 higher", function()
		local volume, ridge = 0, 0
		for level, l in Scale.LODGE_LEVELS do
			local v = FULL.width * l.depth * l.ceiling
			expect(v > volume).toBe(true)
			expect(SHELLS[level].ridge >= ridge + 4).toBe(true)
			volume, ridge = v, SHELLS[level].ridge
		end
		local first, top = Scale.LODGE_LEVELS[1], Scale.LODGE_LEVELS[4]
		expect(top.ceiling >= 2 * first.ceiling).toBe(true)
		expect(SHELLS[4].ridge >= 40).toBe(true)
	end)
end)

describe("Greybox.lodge", function()
	it("keeps the front wall where it is, inside the pad at every level", function()
		for level, shell in SHELLS do
			expect(shell.z - Scale.LODGE_LEVELS[level].depth / 2).toBeCloseTo(FRONT, 1e-9)
			for _, b in shell.boxes do
				expect(math.abs(b.cx) + b.sx / 2 <= PAD.width / 2 + EPS).toBe(true)
				expect(math.abs(b.cz + shell.z) + b.sz / 2 <= PAD.depth / 2 + EPS).toBe(true)
			end
		end
	end)

	it("leaves the same double door open at every level", function()
		for _, shell in SHELLS do
			local list = spans(shell)
			local half = DOOR.width / 2 - EPS
			expect(hit(list, -half, half, EPS, DOOR.height - EPS, FRONT - 14, FRONT + 4)).toBe(nil)
			-- the jambs and the lintel
			for _, x in { -DOOR.width / 2 - 0.25, DOOR.width / 2 + 0.25 } do
				expect(hit(list, x, x + EPS, 1, 2, FRONT - 0.5, FRONT - 0.4) ~= nil).toBe(true)
			end
			expect(hit(list, 0, EPS, DOOR.height + 0.1, DOOR.height + 0.2, FRONT - 0.5, FRONT - 0.4) ~= nil).toBe(true)
		end
	end)

	it("keeps each level's bunks inside its room, where the top level has them", function()
		local top = Furniture.lodge(BEDS[#BEDS])
		for level, beds in BEDS do
			local l = Scale.LODGE_LEVELS[level]
			for i, p in Furniture.lodge(beds) do
				expect(p.cx).toBe(top[i].cx)
				expect(p.cz).toBe(top[i].cz)
				expect(math.abs(p.cx) + p.sx / 2 <= FULL.width / 2 + EPS).toBe(true)
				expect(p.cz - p.sz / 2 >= FRONT - EPS).toBe(true)
				expect(p.cz + p.sz / 2 <= FRONT + l.depth + EPS).toBe(true)
			end
		end
	end)

	it("builds nothing in the room but lamps hung over the bunks", function()
		for level, shell in SHELLS do
			local l = Scale.LODGE_LEVELS[level]
			local low = {}
			for _, p in spans(shell) do
				if p.y0 < 10 then
					table.insert(low, p)
				end
			end
			local half = FULL.width / 2 - EPS
			expect(hit(low, -half, half, EPS, l.ceiling, FRONT + EPS, FRONT + l.depth - EPS)).toBe(nil)
		end
	end)

	it("has a window row on the side walls at levels 1 and 2, two at level 3 and three at level 4", function()
		for level, rows in { 1, 1, 2, 3 } do
			local shell = SHELLS[level]
			local list = unpaned(shell)
			local x = -FULL.width / 2 - 0.5
			local found = 0
			local open = false
			for y = 0.5, Scale.LODGE_LEVELS[level].ceiling - 0.5, 0.5 do
				local hole = false
				for z = FRONT + 1, FRONT + Scale.LODGE_LEVELS[level].depth - 1, 0.5 do
					hole = hole or hit(list, x, x + EPS, y, y + EPS, z, z + EPS) == nil
				end
				found += if hole and not open then 1 else 0
				open = hole
			end
			expect(found).toBe(rows)
		end
	end)

	it("has front windows from level 2, more of them at each level", function()
		local last = 0
		for level, l in Scale.LODGE_LEVELS do
			local n = 0
			for _, row in l.front do
				n += #row
			end
			expect(if level == 1 then n == 0 else n > last).toBe(true)
			last = n
			local list = unpaned(SHELLS[level])
			for row, xs in l.front do
				local y = Greybox.ROW * (row - 1) + 6
				for _, x in xs do
					expect(hit(list, x, x + EPS, y, y + EPS, FRONT - 0.5, FRONT - 0.4)).toBe(nil)
				end
			end
		end
	end)

	it("fills each upper window, and no bottom one, with one pane inside the wall's thickness", function()
		for level, l in Scale.LODGE_LEVELS do
			local shell = SHELLS[level]
			local panes = {}
			for _, s in spans(shell) do
				if string.sub(s.name, 1, 4) == "Pane" then
					table.insert(panes, s)
				end
			end
			local back = FRONT + l.depth
			local openings = 0
			local function check(x0: number, x1: number, y: number, z0: number, z1: number)
				openings += 1
				local filling = 0
				for _, p in panes do
					-- Across the opening exactly, and thinner than the wall it sits in.
					local alongX = math.abs(p.x0 - x0) < EPS and math.abs(p.x1 - x1) < EPS
					local alongZ = math.abs(p.z0 - z0) < EPS and math.abs(p.z1 - z1) < EPS
					local insideX = p.x0 > x0 and p.x1 < x1 and p.x1 - p.x0 < Scale.WALL / 2
					local insideZ = p.z0 > z0 and p.z1 < z1 and p.z1 - p.z0 < Scale.WALL / 2
					local high = math.abs(p.y0 - y) < EPS and math.abs(p.y1 - y - 4) < EPS
					if high and ((alongX and insideZ) or (alongZ and insideX)) then
						filling += 1
					end
				end
				expect(filling).toBe(1)
			end
			for row = 2, l.windows or 1 do
				local y = 4 + Greybox.ROW * (row - 1)
				for _, w in Greybox.windows(FULL.width, l.depth, {}) do
					local z = shell.z + w.z
					local out = if w.x < 0 then w.x - Scale.WALL else w.x
					check(out, out + Scale.WALL, y, z - 2, z + 2)
				end
			end
			for row, xs in l.front do
				if row >= 2 then
					for _, x in xs do
						check(x - 2, x + 2, 4 + Greybox.ROW * (row - 1), FRONT - Scale.WALL, FRONT)
					end
				end
			end
			expect(#panes).toBe(openings)
			expect(openings > 0).toBe(level >= 3)
		end
	end)

	it("stands no bunk across a window", function()
		for level, beds in BEDS do
			local l = Scale.LODGE_LEVELS[level]
			local list = spans(SHELLS[level])
			local function open(x: number, z: number): boolean
				return hit(list, x, x + EPS, 6, 6 + EPS, z, z + EPS) == nil
			end
			for _, p in Furniture.lodge(beds) do
				for _, side in { -1, 1 } do
					local gap = FULL.width / 2 - (p.cx * side + p.sx / 2)
					if gap < 1 then
						for z = p.cz - p.sz / 2 + 0.1, p.cz + p.sz / 2 - 0.1, 0.25 do
							expect(open(side * (FULL.width / 2 + 0.5), z)).toBe(false)
						end
					end
				end
				if p.cz - p.sz / 2 - FRONT < 1 or FRONT + l.depth - (p.cz + p.sz / 2) < 0 then
					error("a bunk against the front wall")
				end
			end
		end
	end)

	it("runs 0, 0, 1 and 2 chimneys from the attic floor up through the roof", function()
		for level, n in { 0, 0, 1, 2 } do
			local shell = SHELLS[level]
			expect(count(shell.solids, "Chimney")).toBe(n)
			for _, p in spans(shell) do
				if string.sub(p.name, 1, 7) == "Chimney" then
					expect(p.y0 >= Scale.LODGE_LEVELS[level].ceiling).toBe(true)
					expect(math.max(math.abs(p.x0), math.abs(p.x1)) < FULL.width / 2).toBe(true)
					expect(p.y1 >= shell.ridge + 2).toBe(true)
				end
			end
		end
	end)

	it("keeps the porch off the upgrade pad below the top level, and 5 deep at every level", function()
		local face = FRONT - Scale.WALL
		for level, shell in SHELLS do
			local width = 0
			for _, p in spans(shell) do
				if string.sub(p.name, 1, 5) == "Porch" or string.sub(p.name, 1, 7) == "Balcony" then
					width = math.max(width, -2 * p.x0, 2 * p.x1)
					expect(p.z0 >= face - 5.6).toBe(true) -- the roof's slab leans just past its eave
				end
				-- the pad stands beside the door (CampService): x 8 to 14, 15 to 21 studs off the site's centre
				-- the main roof's eave, far over a head, reaches the pad's near edge as it always has
				if
					level < 4
					and string.sub(p.name, 1, 9) ~= "RoofSlope"
					and p.y0 < 14
					and p.z0 < -15
					and p.z1 > -21
				then
					expect(p.x1 <= 8 + EPS or p.x0 >= 14 - EPS).toBe(true)
				end
			end
			expect(width <= if level == 4 then PAD.width + EPS else 16 + EPS).toBe(true)
			if level == 4 then
				expect(width >= PAD.width - 2).toBe(true)
			end
		end
		expect(count(SHELLS[4].solids, "BalconyDeck")).toBe(1)
		expect(count(SHELLS[4].solids, "PorchPost") >= 6).toBe(true)
	end)

	it("lights more lanterns at each level, and no more than 10 lights a lodge", function()
		local last = -1
		for level, shell in SHELLS do
			local n = #shell.lanterns
			expect(if level == 1 then n == 0 else n > last).toBe(true)
			last = n
			expect(#shell.lamps + n <= 10).toBe(true)
			expect(count(shell.solids, "Lantern")).toBe(n)
		end
	end)

	it("hangs the lamps low enough to light the bunks, on a cord where the ceiling is high", function()
		for level, shell in SHELLS do
			local ceiling = Scale.LODGE_LEVELS[level].ceiling
			for _, lamp in shell.lamps do
				expect(lamp.y <= 13 and lamp.y >= 9 and lamp.y <= ceiling - 1).toBe(true)
			end
			expect(count(shell.solids, "LampCord")).toBe(if ceiling > 13 then #shell.lamps else 0)
			for _, p in spans(shell) do
				if string.sub(p.name, 1, 8) == "LampCord" then
					expect(p.y1).toBeCloseTo(ceiling, 1e-9)
				end
			end
		end
	end)
end)

-- The other walk-in buildings' shells, as they were before lodges grew.
describe("the other buildings' shells", function()
	it("are piece for piece as before", function()
		local PINNED: { [string]: { number } } = {
			cabin = { 1144249524, 1175065517, 629249280 },
			messHall = { 2902131751, 3707585461, 3738900929 },
			office = { 2587257314, 3032321904, 1614406848 },
			gatehouse = { 1166148794, 3873096709, 629249280 },
			washhouse = { 1144249524, 1175065517, 629249280 },
			snackShack = { 114878396, 2864804699, 629249280 },
		}
		for kind, pinned in PINNED do
			local s = Scale.BUILDINGS[kind]
			local door = s.door :: Scale.Door
			local outside = Greybox.exterior(s.width, s.depth, s.ceiling, door, { chimney = kind == "messHall" })
			expect(fingerprint(Greybox.building(s.width, s.depth, s.ceiling, door))).toBe(pinned[1])
			expect(fingerprint(outside)).toBe(pinned[2])
			expect(fingerprint(Greybox.lights(s.width, s.depth, s.ceiling))).toBe(pinned[3])
		end
	end)
end)
