--!strict
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

type Box = Greybox.Box

local EPS = 0.01
local WALL = 1
-- The character every door must pass: 2 wide, 5.5 tall (the dataset's character_height).
local CHARACTER_WIDTH, CHARACTER_HEIGHT = 2, 5.5
-- Windows: 4 wide and 4 tall on a sill 4 up.
local SILL, WINDOW = 4, 4

-- True when the open box overlaps the axis-aligned region [x0,x1] x [y0,y1] x [z0,z1].
local function intersects(b: Box, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number): boolean
	return b.cx - b.sx / 2 < x1
		and b.cx + b.sx / 2 > x0
		and b.cy - b.sy / 2 < y1
		and b.cy + b.sy / 2 > y0
		and b.cz - b.sz / 2 < z1
		and b.cz + b.sz / 2 > z0
end

local function anyIntersects(boxes: { Box }, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number)
	for _, b in boxes do
		if intersects(b, x0, x1, y0, y1, z0, z1) then
			return b.name
		end
	end
	return nil
end

local function named(boxes: { Box }, fragment: string): { Box }
	local out = {}
	for _, b in boxes do
		if string.find(b.name, fragment, 1, true) then
			table.insert(out, b)
		end
	end
	return out
end

-- Inside width, depth, ceiling, door: the dataset's cabin, a lodge, the mess hall and the office.
local SIZES: { { any } } = {
	{ 20, 16, 12, "single" },
	{ 34, 24, 14, "double" },
	{ 42, 30, 20, "double" },
	{ 30, 22, 12, "single" },
}

local function doorOf(kind: string): { width: number, height: number }
	return if kind == "single" then Scale.DOOR_SINGLE else Scale.DOOR_DOUBLE
end

describe("Greybox.building", function()
	it("returns positive-size boxes with the named parts", function()
		local boxes = Greybox.building(20, 16, 12, "single")
		for _, b in boxes do
			expect(b.sx > 0 and b.sy > 0 and b.sz > 0).toBe(true)
		end
		expect(#named(boxes, "Floor") >= 1).toBe(true)
		expect(#named(boxes, "Wall") >= 3).toBe(true)
		expect(#named(boxes, "Roof") >= 1).toBe(true)
		expect(#named(boxes, "Lintel") >= 1).toBe(true)
	end)

	it("puts the floor slab at y in [-WALL, 0] under the whole footprint", function()
		for _, s in SIZES do
			local w, d = s[1], s[2]
			local floors = named(Greybox.building(w, d, s[3], s[4]), "Floor")
			local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
			for _, f in floors do
				expect(f.cy + f.sy / 2).toBeCloseTo(0, EPS)
				expect(f.cy - f.sy / 2).toBeCloseTo(-WALL, EPS)
				minX, maxX = math.min(minX, f.cx - f.sx / 2), math.max(maxX, f.cx + f.sx / 2)
				minZ, maxZ = math.min(minZ, f.cz - f.sz / 2), math.max(maxZ, f.cz + f.sz / 2)
			end
			expect(minX <= -w / 2 + EPS and maxX >= w / 2 - EPS).toBe(true)
			expect(minZ <= -d / 2 + EPS and maxZ >= d / 2 - EPS).toBe(true)
		end
	end)

	it("puts the roof above the ceiling covering the footprint", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local roofs = named(Greybox.building(w, d, c, s[4]), "Roof")
			expect(#roofs >= 1).toBe(true)
			local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
			for _, r in roofs do
				expect(r.cy - r.sy / 2 >= c - EPS).toBe(true)
				minX, maxX = math.min(minX, r.cx - r.sx / 2), math.max(maxX, r.cx + r.sx / 2)
				minZ, maxZ = math.min(minZ, r.cz - r.sz / 2), math.max(maxZ, r.cz + r.sz / 2)
			end
			expect(minX <= -w / 2 and maxX >= w / 2).toBe(true)
			expect(minZ <= -d / 2 and maxZ >= d / 2).toBe(true)
		end
	end)

	it("closes the back wall to the ceiling, and the side walls but for their windows", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local boxes = Greybox.building(w, d, c, s[4])
			local function solidAt(x: number, y: number, z: number): boolean
				return anyIntersects(boxes, x - 0.05, x + 0.05, y - 0.05, y + 0.05, z - 0.05, z + 0.05) ~= nil
			end
			for _, y in { 0.5, c / 2, c - 0.5 } do
				for x = -w / 2 - WALL / 2, w / 2 + WALL / 2, 0.5 do
					if not solidAt(x, y, d / 2 + WALL / 2) then
						error(`the back wall of {w}x{d} is open at ({x}, {y})`)
					end
				end
			end
			for _, y in { 0.5, SILL - 0.25, SILL + WINDOW + 0.25, c - 0.5 } do
				for z = -d / 2 + 0.25, d / 2 - 0.25, 0.5 do
					for _, x in { w / 2 + WALL / 2, -w / 2 - WALL / 2 } do
						if not solidAt(x, y, z) then
							error(`the side wall of {w}x{d} is open at ({x}, {y}, {z}) outside a window`)
						end
					end
				end
			end
		end
	end)

	-- The open runs along a side wall at window height, as { from, to } in z.
	local function windowRuns(boxes: { Box }, x: number, d: number): { { number } }
		local runs: { { number } } = {}
		local open: number? = nil
		local step = 0.25
		local y = SILL + WINDOW / 2
		for z = -d / 2 + step / 2, d / 2, step do
			local clear = anyIntersects(boxes, x - 0.05, x + 0.05, y - 0.05, y + 0.05, z - 0.05, z + 0.05) == nil
			if clear and open == nil then
				open = z - step / 2
			elseif not clear and open ~= nil then
				table.insert(runs, { open :: number, z - step / 2 })
				open = nil
			end
		end
		if open ~= nil then
			table.insert(runs, { open :: number, d / 2 })
		end
		return runs
	end

	it("cuts a window 4 wide and 4 tall, sill 4 up, per 10 studs of each side wall, at least one", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local boxes = Greybox.building(w, d, c, s[4])
			for _, x in { w / 2 + WALL / 2, -w / 2 - WALL / 2 } do
				local runs = windowRuns(boxes, x, d)
				expect(#runs).toBe(math.max(1, math.floor(d / 10)))
				for _, r in runs do
					expect(r[2] - r[1]).toBeCloseTo(WINDOW, 0.01)
					local hit = anyIntersects(
						boxes,
						x - WALL / 2 + EPS,
						x + WALL / 2 - EPS,
						SILL + EPS,
						SILL + WINDOW - EPS,
						r[1] + EPS,
						r[2] - EPS
					)
					if hit then
						error(`{hit} fills the {w}x{d} window at z {r[1]}..{r[2]}`)
					end
				end
			end
		end
	end)

	it("cuts no window in the door wall: it is solid everywhere but the door gap", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local door = doorOf(s[4])
			local boxes = Greybox.building(w, d, c, s[4])
			local zf = -d / 2 - WALL / 2
			for x = -w / 2 - WALL / 2, w / 2 + WALL / 2, 0.5 do
				for y = 0.5, c - 0.5, 0.5 do
					local inDoor = math.abs(x) < door.width / 2 and y < door.height
					local solid = anyIntersects(boxes, x - 0.05, x + 0.05, y - 0.05, y + 0.05, zf - 0.05, zf + 0.05)
						~= nil
					if not inDoor and not solid then
						error(`the door wall of {w}x{d} is open at ({x}, {y})`)
					end
				end
			end
		end
	end)

	it("lines the roof with a Ceiling over the whole inside, its underside at the ceiling height", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local ceilings = named(Greybox.building(w, d, c, s[4]), "Ceiling")
			expect(#ceilings).toBe(1)
			local k = ceilings[1]
			expect(k.cy - k.sy / 2).toBeCloseTo(c, EPS)
			expect(k.sx >= w - EPS and k.sz >= d - EPS).toBe(true)
			expect(math.abs(k.cx) < EPS and math.abs(k.cz) < EPS).toBe(true)
		end
	end)

	it("runs every wall up to the Roof deck, leaving no slit under it", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local boxes = Greybox.building(w, d, c, s[4])
			local y = c + 0.1 -- between the ceiling height and the deck
			for _, p in
				{ { w / 2 + WALL / 2, 0 }, { -w / 2 - WALL / 2, 0 }, { 0, d / 2 + WALL / 2 }, { 0, -d / 2 - WALL / 2 } }
			do
				local hit = anyIntersects(boxes, p[1] - 0.05, p[1] + 0.05, y - 0.05, y + 0.05, p[2] - 0.05, p[2] + 0.05)
				if not hit then
					error(`the {w}x{d} wall at ({p[1]}, {p[2]}) stops short of the Roof deck`)
				end
			end
		end
	end)

	it("closes the front wall beside the door gap and over the door, to the ceiling", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local door = doorOf(s[4])
			local boxes = Greybox.building(w, d, c, s[4])
			local zf = -d / 2 - WALL / 2
			local function solidAt(x: number, y: number): boolean
				return anyIntersects(boxes, x - 0.05, x + 0.05, y - 0.05, y + 0.05, zf - 0.05, zf + 0.05) ~= nil
			end
			local sideX = (door.width / 2 + w / 2) / 2
			expect(solidAt(sideX, 1)).toBe(true)
			expect(solidAt(-sideX, c - 1)).toBe(true)
			expect(solidAt(door.width / 2 + 0.25, door.height / 2)).toBe(true)
			expect(solidAt(-door.width / 2 - 0.25, door.height / 2)).toBe(true)
			-- lintel above the door
			expect(solidAt(0, door.height + 0.25)).toBe(true)
			expect(solidAt(0, c - 0.25)).toBe(true)
		end
	end)

	it("cuts a single door 6 wide and 9 high, and a double door 10 wide and 10 high", function()
		for _, s in SIZES do
			local w, d = s[1], s[2]
			local door = doorOf(s[4])
			local boxes = Greybox.building(w, d, s[3], s[4])
			local hit = anyIntersects(
				boxes,
				-door.width / 2 + EPS,
				door.width / 2 - EPS,
				EPS,
				door.height - EPS,
				-d / 2 - WALL + EPS,
				-d / 2 - EPS
			)
			if hit then
				error(`{hit} blocks the {s[4]} door gap of {w}x{d}`)
			end
		end
	end)

	it("makes a single door narrower than a double one", function()
		local single = Greybox.building(34, 24, 14, "single")
		local double = Greybox.building(34, 24, 14, "double")
		local zf = -12 - WALL / 2
		-- x = 4 is inside a double door (half width 5) and beside a single one (half width 3)
		expect(anyIntersects(single, 3.95, 4.05, 1, 2, zf - 0.05, zf + 0.05) ~= nil).toBe(true)
		expect(anyIntersects(double, 3.95, 4.05, 1, 2, zf - 0.05, zf + 0.05) == nil).toBe(true)
	end)

	it("leaves the interior clear", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local hit = anyIntersects(
				Greybox.building(w, d, c, s[4]),
				-w / 2 + EPS,
				w / 2 - EPS,
				EPS,
				c - EPS,
				-d / 2 + EPS,
				d / 2 - EPS
			)
			if hit then
				error(`{hit} intrudes into the {w}x{d} interior`)
			end
		end
	end)

	it("lets a character box walk in through each door", function()
		for _, s in SIZES do
			local d = s[2]
			local door = doorOf(s[4])
			local boxes = Greybox.building(s[1], d, s[3], s[4])
			local half = CHARACTER_WIDTH / 2
			for _, cx in { 0, door.width / 2 - half - EPS, -(door.width / 2 - half - EPS) } do
				local hit = anyIntersects(boxes, cx - half, cx + half, EPS, CHARACTER_HEIGHT, -d / 2 - WALL - 6, 0)
				if hit then
					error(`{hit} blocks a character at x = {cx} through the {s[4]} door`)
				end
			end
		end
	end)

	it("lists every window it cuts, centred in the opening on the side wall's inside face", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local boxes = Greybox.building(w, d, c, s[4])
			local windows = Greybox.windows(w, d)
			expect(#windows).toBe(2 * math.max(1, math.floor(d / 10)))
			for _, side in { -1, 1 } do
				local runs = windowRuns(boxes, side * (w / 2 + WALL / 2), d)
				local listed = {}
				for _, win in windows do
					if win.x * side > 0 then
						expect(math.abs(win.x)).toBe(w / 2)
						table.insert(listed, win.z)
					end
				end
				expect(#listed).toBe(#runs)
				for i, r in runs do
					expect(listed[i]).toBeCloseTo((r[1] + r[2]) / 2, 0.01)
				end
			end
		end
	end)

	-- A piece of furniture in the room's frame.
	local function piece(cx: number, cz: number, sx: number, sz: number, sy: number)
		return { name = "Piece", cx = cx, cz = cz, sx = sx, sz = sz, sy = sy }
	end

	-- The z of every window on the left wall of a 20 wide room `d` deep, from both windows() and the wall's boxes.
	local function leftWindows(d: number, pieces): { number }
		local w, c = 20, 12
		local boxes = Greybox.building(w, d, c, "single", pieces)
		for _, b in boxes do
			expect(b.sx > 0 and b.sy > 0 and b.sz > 0).toBe(true)
		end
		local out = {}
		for _, win in Greybox.windows(w, d, pieces) do
			if win.x < 0 then
				table.insert(out, win.z)
			end
		end
		local runs = windowRuns(boxes, -w / 2 - WALL / 2, d)
		expect(#runs).toBe(#out)
		for i, r in runs do
			expect(out[i]).toBeCloseTo((r[1] + r[2]) / 2, 0.01)
		end
		-- The right wall, with nothing against it, keeps every window.
		expect(#windowRuns(boxes, w / 2 + WALL / 2, d)).toBe(math.max(1, math.floor(d / 10)))
		return out
	end

	it("leaves a window where it is behind a piece under the sill, set back from the wall, or beside it", function()
		for _, p in { piece(-9, 0, 2, 8, SILL), piece(-7, 0, 2, 8, SILL + 3), piece(-8, 4, 4, 4, 9) } do
			local windows = leftWindows(16, { p })
			expect(#windows).toBe(1)
			expect(windows[1]).toBe(0)
		end
	end)

	it("slides a window along the wall to the nearest place clear of a tall piece standing against it", function()
		-- From z = 0, a piece over -0.5..2.5 leaves the nearest clear place at -2.5 (its far side is 4.5 away).
		local windows = leftWindows(16, { piece(-8, 1, 4, 3, 7) })
		expect(#windows).toBe(1)
		expect(windows[1]).toBeCloseTo(-2.5, EPS)
		-- The nearest place clear of one piece is behind another: on to the next one.
		windows = leftWindows(16, { piece(-8, 1, 4, 3, 7), piece(-8, -4, 4, 2, 7) })
		expect(#windows).toBe(1)
		expect(windows[1]).toBeCloseTo(4.5, EPS)
	end)

	it("walls up a window with nowhere clear to go: a stud of wall stays at each corner and between windows", function()
		expect(#leftWindows(16, { piece(-8, 0, 4, 8, 7) })).toBe(0)
		-- Two windows, centred at -5 and 5 in a 20 deep room, and one 5 wide space between the pieces: room for one.
		local windows = leftWindows(20, { piece(-8, -6.25, 4, 7.5, 7), piece(-8, 6.25, 4, 7.5, 7) })
		expect(#windows).toBe(1)
		expect(math.abs(windows[1])).toBeCloseTo(0.5, EPS)
	end)
end)

describe("Greybox.exterior", function()
	type Solid = Greybox.Solid

	-- Inside width, depth, ceiling, door: a cabin, a lodge, the office, the gatehouse, the mess hall (its rise capped)
	-- and a room deeper than wide (its ridge along z).
	local CASES: { { any } } = {
		{ 20, 16, 12, "single" },
		{ 36, 26, 12, "double" },
		{ 30, 22, 12, "single" },
		{ 12, 10, 12, "single" },
		{ 59, 45.8, 20, "double" },
		{ 16, 24, 12, "single" },
	}
	local OVERHANG, PITCH, RISE_MAX = 2, 8 / 12, 10
	local PORCH_DEPTH, PORCH_EXTRA = 5, 4

	-- A building-frame point in s's own frame: s is CFrame.new(c) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(tilt, 0, 0).
	local function toLocal(s: Solid, x: number, y: number, z: number): (number, number, number)
		local dx, dy, dz = x - s.cx, y - s.cy, z - s.cz
		local c, n = math.cos(s.yaw), math.sin(s.yaw)
		local ax, az = c * dx - n * dz, n * dx + c * dz
		local ct, st = math.cos(s.tilt), math.sin(s.tilt)
		return ax, ct * dy + st * az, -st * dy + ct * az
	end

	local function toWorld(s: Solid, lx: number, ly: number, lz: number): (number, number, number)
		local ct, st = math.cos(s.tilt), math.sin(s.tilt)
		local y1, z1 = ct * ly - st * lz, st * ly + ct * lz
		local c, n = math.cos(s.yaw), math.sin(s.yaw)
		return s.cx + c * lx + n * z1, s.cy + y1, s.cz - n * lx + c * z1
	end

	-- True when the point is in s (faces included). A wedge is Roblox's WedgePart: full along its bottom and its +Z
	-- face, its slope falling to its bottom -Z edge.
	local function contains(s: Solid, x: number, y: number, z: number): boolean
		local lx, ly, lz = toLocal(s, x, y, z)
		local tol = 1e-6
		if math.abs(lx) > s.sx / 2 + tol or math.abs(ly) > s.sy / 2 + tol or math.abs(lz) > s.sz / 2 + tol then
			return false
		end
		return not s.wedge or (ly + s.sy / 2) / s.sy <= (lz + s.sz / 2) / s.sz + tol
	end

	-- An (n + 1)^3 grid of points through s, a wedge's under its slope only.
	local function samples(s: Solid, n: number): { { number } }
		local out = {}
		for i = 0, n do
			for j = 0, n do
				for k = 0, n do
					if not s.wedge or j <= k then
						local x, y, z = toWorld(s, s.sx * (i / n - 0.5), s.sy * (j / n - 0.5), s.sz * (k / n - 0.5))
						table.insert(out, { x, y, z })
					end
				end
			end
		end
		return out
	end

	local function pieces(list: { Solid }, fragment: string): { Solid }
		local out = {}
		for _, s in list do
			if string.find(s.name, fragment, 1, true) then
				table.insert(out, s)
			end
		end
		return out
	end

	local function anyContains(list: { Solid }, x: number, y: number, z: number): string?
		for _, s in list do
			if contains(s, x, y, z) then
				return s.name
			end
		end
		return nil
	end

	-- The roof's frame: `along` the ridge (the long side), `across` it; L the outer length, h the outer half-span.
	type Frame =
		{ L: number, h: number, top: number, at: (a: number, y: number, b: number) -> (number, number, number) }
	local function frame(case: { any }): Frame
		local w, d = case[1], case[2]
		local alongX = w >= d
		return {
			L = math.max(w, d) + 2 * WALL,
			h = (math.min(w, d) + 2 * WALL) / 2,
			top = case[3] + WALL, -- the wall plate: the Roof deck's top
			at = function(a: number, y: number, b: number)
				if alongX then
					return a, y, b
				end
				return b, y, a
			end,
		}
	end

	local function build(case: { any }, chimney: boolean?, porch: boolean?): ({ Solid }, number)
		return Greybox.exterior(
			case[1],
			case[2],
			case[3],
			case[4],
			{ chimney = if chimney == nil then true else chimney, porch = porch }
		)
	end

	it("returns positive-size pieces, wedges only at the gables, tilted only in the roofs", function()
		for _, case in CASES do
			for _, s in build(case) do
				expect(s.sx > 0 and s.sy > 0 and s.sz > 0).toBe(true)
				expect(s.wedge).toBe(string.find(s.name, "Gable", 1, true) ~= nil)
				if s.tilt ~= 0 then
					expect(string.find(s.name, "Roof", 1, true) ~= nil).toBe(true)
				end
			end
		end
	end)

	it("pitches two slopes 8 in 12 down onto the wall top's outer edges, the rise capped at 10", function()
		local capped, uncapped = 0, 0
		for _, case in CASES do
			local f = frame(case)
			local slopes = pieces(build(case), "RoofSlope")
			expect(#slopes).toBe(2)
			local tan = math.tan(math.abs(slopes[1].tilt))
			expect(math.tan(math.abs(slopes[2].tilt))).toBeCloseTo(tan, 1e-6)
			local rise = f.h * tan
			expect(rise <= RISE_MAX + EPS).toBe(true)
			if PITCH * f.h <= RISE_MAX then
				expect(tan).toBeCloseTo(PITCH, 1e-6)
				uncapped += 1
			else
				expect(rise).toBeCloseTo(RISE_MAX, 1e-6)
				capped += 1
			end
			for _, side in { -1, 1 } do
				for a = -f.L / 2, f.L / 2, f.L / 4 do
					local x, y, z = f.at(a, f.top, side * f.h)
					local onUnderside = false
					for _, s in slopes do
						local lx, ly, lz = toLocal(s, x, y, z)
						onUnderside = onUnderside
							or (
								math.abs(ly + s.sy / 2) < 1e-6
								and math.abs(lx) <= s.sx / 2
								and math.abs(lz) <= s.sz / 2
							)
					end
					if not onUnderside then
						error(`no slope rests on the wall top at ({x}, {y}, {z})`)
					end
				end
			end
		end
		expect(capped >= 1 and uncapped >= 1).toBe(true)
	end)

	it("meets the slopes at a ridge along the long side, its top the second value", function()
		for _, case in CASES do
			local f = frame(case)
			local list, ridge = build(case)
			for _, s in pieces(list, "RoofSlope") do
				local corners = {}
				for _, u in { -1, 1 } do
					for _, v in { -1, 1 } do
						local x, y, z = toWorld(s, u * s.sx / 2, s.sy / 2, v * s.sz / 2)
						table.insert(corners, { x, y, z })
					end
				end
				table.sort(corners, function(p, q)
					return p[2] > q[2]
				end)
				local ends = {}
				for i = 1, 2 do
					local p = corners[i]
					expect(p[2]).toBeCloseTo(ridge, 1e-6)
					local x, _, z = f.at(p[1], 0, p[3]) -- the swap is its own inverse
					expect(z).toBeCloseTo(0, 1e-6)
					table.insert(ends, x)
				end
				table.sort(ends)
				expect(ends[1]).toBeCloseTo(-f.L / 2 - OVERHANG, 1e-6)
				expect(ends[2]).toBeCloseTo(f.L / 2 + OVERHANG, 1e-6)
			end
		end
	end)

	it("overhangs the walls by 2 on every side and no further than its thickness past that", function()
		for _, case in CASES do
			local f = frame(case)
			local list, ridge = build(case)
			local slopes = pieces(list, "RoofSlope")
			local n = 12
			for i = 0, n do
				for k = 0, n do
					local a = (f.L / 2 + OVERHANG - 0.05) * (2 * i / n - 1)
					local b = (f.h + OVERHANG - 0.05) * (2 * k / n - 1)
					local covered = false
					for y = f.top - OVERHANG, ridge, 0.25 do
						local x, yy, z = f.at(a, y, b)
						covered = covered or anyContains(slopes, x, yy, z) ~= nil
					end
					if not covered then
						error(`no roof over ({a}, {b}) of {case[1]}x{case[2]} (along, across)`)
					end
				end
			end
			for _, s in slopes do
				for _, p in samples(s, 1) do
					local a, _, b = f.at(p[1], 0, p[3])
					expect(math.abs(a) <= f.L / 2 + OVERHANG + EPS).toBe(true)
					expect(math.abs(b) <= f.h + OVERHANG + WALL + EPS).toBe(true)
				end
			end
		end
	end)

	it("closes each gable end from the wall top up to the slopes, and no higher", function()
		for _, case in CASES do
			local f = frame(case)
			local list = build(case)
			local tan = math.tan(math.abs(pieces(list, "RoofSlope")[1].tilt))
			local gables = pieces(list, "Gable")
			expect(#gables >= 2).toBe(true)
			for _, e in { -1, 1 } do
				local a = e * (f.L / 2 - WALL / 2)
				for k = 0, 10 do
					local b = (f.h - 0.1) * (k / 5 - 1)
					local under = f.top + (f.h - math.abs(b)) * tan
					if under - f.top > 0.2 then
						for j = 0, 4 do
							local x, y, z = f.at(a, f.top + 0.05 + (under - f.top - 0.1) * j / 4, b)
							if not anyContains(gables, x, y, z) then
								error(`the {case[1]}x{case[2]} gable end is open at ({x}, {y}, {z})`)
							end
						end
					end
				end
			end
			for _, g in gables do
				for _, p in samples(g, 4) do
					local a, y, b = f.at(p[1], p[2], p[3])
					expect(y >= f.top - EPS and y <= f.top + (f.h - math.abs(b)) * tan + EPS).toBe(true)
					expect(math.abs(a) >= f.L / 2 - WALL - EPS and math.abs(a) <= f.L / 2 + EPS).toBe(true)
				end
			end
		end
	end)

	it("keeps every piece out of the room and over it no lower than the wall top", function()
		for _, case in CASES do
			local w, d = case[1], case[2]
			local f = frame(case)
			for _, s in build(case) do
				for _, p in samples(s, 6) do
					if math.abs(p[1]) < w / 2 - EPS and math.abs(p[3]) < d / 2 - EPS and p[2] < f.top - EPS then
						error(`{s.name} dips into the {w}x{d} room at ({p[1]}, {p[2]}, {p[3]})`)
					end
				end
			end
		end
	end)

	it("lays a porch deck the door's width + 4 wide and 5 deep at the door, flush with the floor", function()
		for _, case in CASES do
			local door = doorOf(case[4])
			local decks = pieces(build(case), "PorchDeck")
			expect(#decks).toBe(1)
			local deck = decks[1]
			local face = -case[2] / 2 - WALL
			expect(deck.cy + deck.sy / 2).toBeCloseTo(0, EPS)
			expect(deck.cx).toBeCloseTo(0, EPS)
			expect(deck.sx).toBeCloseTo(door.width + PORCH_EXTRA, EPS)
			expect(deck.cz + deck.sz / 2).toBeCloseTo(face, EPS)
			expect(deck.cz - deck.sz / 2).toBeCloseTo(face - PORCH_DEPTH, EPS)
		end
	end)

	it("roofs the porch on two posts beside the door, over the door head and under the main roof", function()
		for _, case in CASES do
			local f = frame(case)
			local door = doorOf(case[4])
			local list = build(case)
			local slopes = pieces(list, "RoofSlope")
			local deck = pieces(list, "PorchDeck")[1]
			local roofs = pieces(list, "PorchRoof")
			expect(#roofs).toBe(1)
			local roof = roofs[1]
			for _, p in samples(roof, 6) do
				expect(p[2] >= door.height - EPS and p[2] < f.top).toBe(true)
				local hit = anyContains(slopes, p[1], p[2], p[3])
				if hit then
					error(`the {case[1]}x{case[2]} porch roof runs into {hit}`)
				end
			end
			for i = 0, 6 do
				for k = 0, 6 do
					local x = deck.sx * (i / 6 - 0.5)
					local z = deck.cz + deck.sz * (k / 6 - 0.5)
					local covered = false
					for y = door.height, f.top, 0.1 do
						covered = covered or contains(roof, x, y, z)
					end
					if not covered then
						error(`the {case[1]}x{case[2]} porch roof leaves ({x}, {z}) open`)
					end
				end
			end
			local posts = pieces(list, "PorchPost")
			expect(#posts).toBe(2)
			for _, p in posts do
				expect(p.cy - p.sy / 2 <= EPS and p.cy - p.sy / 2 >= -WALL - EPS).toBe(true)
				expect(math.abs(p.cx) - p.sx / 2 >= door.width / 2 - EPS).toBe(true)
				expect(math.abs(p.cz - deck.cz) + p.sz / 2 <= deck.sz / 2 + EPS).toBe(true)
				expect(contains(roof, p.cx, p.cy + p.sy / 2 - 0.05, p.cz)).toBe(true)
			end
		end
	end)

	it("keeps the doorway clear its full width and height, from 6 out to inside", function()
		for _, case in CASES do
			local d = case[2]
			local door = doorOf(case[4])
			local list = build(case)
			for x = -door.width / 2 + EPS, door.width / 2 - EPS, 0.5 do
				for y = EPS, door.height - EPS, 0.5 do
					for z = -d / 2 - WALL - 6, -d / 2, 0.5 do
						local hit = anyContains(list, x, y, z)
						if hit then
							error(`{hit} blocks the {case[1]}x{d} doorway at ({x}, {y}, {z})`)
						end
					end
				end
			end
		end
	end)

	it("builds no porch when told not to, the skirt then broken across the doorway alone", function()
		for _, case in CASES do
			local door = doorOf(case[4])
			local list = build(case, true, false)
			expect(#pieces(list, "Porch")).toBe(0)
			local skirt = pieces(list, "Skirt")
			local z = -case[2] / 2 - WALL - 0.25
			expect(anyContains(skirt, 0, 0.5, z)).toBe(nil)
			expect(anyContains(skirt, door.width / 2 - 0.05, 0.5, z)).toBe(nil)
			expect(anyContains(skirt, door.width / 2 + 0.05, 0.5, z) ~= nil).toBe(true)
			expect(anyContains(skirt, -door.width / 2 - 0.05, 0.5, z) ~= nil).toBe(true)
		end
	end)

	it("rings the walls with a stone skirt 0.5 proud and 1 up, broken across the porch", function()
		for _, case in CASES do
			local W, D = case[1] + 2 * WALL, case[2] + 2 * WALL
			local porch = doorOf(case[4]).width + PORCH_EXTRA
			local skirt = pieces(build(case), "Skirt")
			local function covered(x: number, z: number, out: number, y: number): boolean
				local sx = if math.abs(x) >= W / 2 - EPS then (if x > 0 then 1 else -1) else 0
				local sz = if sx == 0 then (if z > 0 then 1 else -1) else 0
				return anyContains(skirt, x + sx * out, y, z + sz * out) ~= nil
			end
			local n = 20
			for i = 0, n do
				local t = i / n - 0.5
				for _, p in { { W * t, D / 2 }, { W * t, -D / 2 }, { W / 2, D * t }, { -W / 2, D * t } } do
					local broken = p[2] < 0 and math.abs(p[1]) < porch / 2 - EPS
					if covered(p[1], p[2], 0.25, 0.5) == broken then
						error(`the {W}x{D} skirt at ({p[1]}, {p[2]}) is wrong: broken {broken}`)
					end
					expect(covered(p[1], p[2], 0.55, 0.5)).toBe(false)
					expect(covered(p[1], p[2], 0.25, 1.05)).toBe(false)
				end
			end
		end
	end)

	it("stands a 1.5 square corner post just outside each corner, the full wall height", function()
		for _, case in CASES do
			local f = frame(case)
			local W, D = case[1] + 2 * WALL, case[2] + 2 * WALL
			local posts = pieces(build(case), "CornerPost")
			expect(#posts).toBe(4)
			for _, u in { -1, 1 } do
				for _, v in { -1, 1 } do
					local x, z = u * (W / 2 + 0.5), v * (D / 2 + 0.5)
					expect(anyContains(posts, x, 0.5, z) ~= nil).toBe(true)
					expect(anyContains(posts, x, f.top - 0.05, z) ~= nil).toBe(true)
				end
			end
			for _, p in posts do
				expect(p.sx).toBeCloseTo(1.5, EPS)
				expect(p.sz).toBeCloseTo(1.5, EPS)
				expect(math.abs(p.cx) > W / 2 and math.abs(p.cz) > D / 2).toBe(true)
				expect(p.cy - p.sy / 2 <= EPS).toBe(true)
				expect(p.cy + p.sy / 2).toBeCloseTo(f.top, EPS)
			end
		end
	end)

	it("adds a chimney 4 square outside an end wall, 4 over the ridge, only when asked", function()
		for _, case in CASES do
			local f = frame(case)
			expect(#pieces(build(case, false), "Chimney")).toBe(0)
			local list, ridge = build(case, true)
			local chimneys = pieces(list, "Chimney")
			expect(#chimneys).toBe(1)
			local c = chimneys[1]
			expect(c.tilt).toBe(0)
			expect(c.sx).toBeCloseTo(4, EPS)
			expect(c.sz).toBeCloseTo(4, EPS)
			expect(c.cy + c.sy / 2).toBeCloseTo(ridge + 4, EPS)
			expect(c.cy - c.sy / 2 <= -WALL + EPS).toBe(true)
			local a, _, b = f.at(c.cx, 0, c.cz)
			expect(math.abs(a) - 2 >= f.L / 2 - EPS).toBe(true)
			expect(math.abs(b) + 2 <= f.h).toBe(true)
		end
	end)
end)

describe("Greybox.lights", function()
	it("hangs lights just under the ceiling, inside, every floor point within 0.8 of a light's range", function()
		for _, s in SIZES do
			local w, d, c = s[1], s[2], s[3]
			local lights = Greybox.lights(w, d, c)
			expect(#lights >= 1).toBe(true)
			for _, l in lights do
				expect(l.y < c and l.y >= c - 2).toBe(true)
				expect(math.abs(l.x) < w / 2 and math.abs(l.z) < d / 2).toBe(true)
			end
			for x = -w / 2, w / 2, 1 do
				for z = -d / 2, d / 2, 1 do
					local near = math.huge
					for _, l in lights do
						near = math.min(near, math.sqrt((l.x - x) ^ 2 + l.y ^ 2 + (l.z - z) ^ 2))
					end
					if near > 0.8 * Greybox.LIGHT_RANGE then
						error(`floor point ({x}, {z}) of {w}x{d} is {near} from the nearest light`)
					end
				end
			end
		end
	end)

	it("keeps a light's range at 30", function()
		expect(Greybox.LIGHT_RANGE).toBe(30)
	end)
end)

describe("Greybox.pavilion", function()
	local CASES = {
		{ 54, 84, 24 },
		{ 28, 22, 24 },
	}

	it("has a floor slab, posts and a roof, and no walls", function()
		for _, c in CASES do
			local boxes = Greybox.pavilion(c[1], c[2], c[3])
			for _, b in boxes do
				expect(b.sx > 0 and b.sy > 0 and b.sz > 0).toBe(true)
			end
			expect(#named(boxes, "Floor") >= 1).toBe(true)
			expect(#named(boxes, "Post") >= 4).toBe(true)
			expect(#named(boxes, "Roof") >= 1).toBe(true)
			expect(#named(boxes, "Wall")).toBe(0)
		end
	end)

	it("puts the floor slab at y in [-WALL, 0] under the whole footprint", function()
		for _, c in CASES do
			local w, d = c[1], c[2]
			local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
			for _, f in named(Greybox.pavilion(w, d, c[3]), "Floor") do
				expect(f.cy + f.sy / 2).toBeCloseTo(0, EPS)
				expect(f.cy - f.sy / 2).toBeCloseTo(-WALL, EPS)
				minX, maxX = math.min(minX, f.cx - f.sx / 2), math.max(maxX, f.cx + f.sx / 2)
				minZ, maxZ = math.min(minZ, f.cz - f.sz / 2), math.max(maxZ, f.cz + f.sz / 2)
			end
			expect(minX <= -w / 2 + EPS and maxX >= w / 2 - EPS).toBe(true)
			expect(minZ <= -d / 2 + EPS and maxZ >= d / 2 - EPS).toBe(true)
		end
	end)

	it("roofs the footprint above the ceiling", function()
		for _, c in CASES do
			local w, d, ceiling = c[1], c[2], c[3]
			local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
			for _, r in named(Greybox.pavilion(w, d, ceiling), "Roof") do
				expect(r.cy - r.sy / 2 >= ceiling - EPS).toBe(true)
				minX, maxX = math.min(minX, r.cx - r.sx / 2), math.max(maxX, r.cx + r.sx / 2)
				minZ, maxZ = math.min(minZ, r.cz - r.sz / 2), math.max(maxZ, r.cz + r.sz / 2)
			end
			expect(minX <= -w / 2 and maxX >= w / 2).toBe(true)
			expect(minZ <= -d / 2 and maxZ >= d / 2).toBe(true)
		end
	end)

	it("keeps the posts small, on the perimeter, from the floor up to the roof, one near each corner", function()
		for _, c in CASES do
			local w, d, ceiling = c[1], c[2], c[3]
			local posts = named(Greybox.pavilion(w, d, ceiling), "Post")
			local corners = { [1] = false, [2] = false, [3] = false, [4] = false }
			for _, p in posts do
				expect(p.sx <= 3 and p.sz <= 3).toBe(true)
				expect(p.cy - p.sy / 2 <= EPS).toBe(true)
				expect(p.cy + p.sy / 2 >= ceiling - 1).toBe(true)
				local onX = math.abs(math.abs(p.cx) - w / 2) <= 3
				local onZ = math.abs(math.abs(p.cz) - d / 2) <= 3
				if not (onX or onZ) then
					error(`post at ({p.cx}, {p.cz}) is off the {w}x{d} perimeter`)
				end
				if onX and onZ then
					corners[(if p.cx < 0 then 1 else 2) + (if p.cz < 0 then 0 else 2)] = true
				end
			end
			for i = 1, 4 do
				expect(corners[i]).toBe(true)
			end
		end
	end)

	it("leaves the interior clear except for posts", function()
		for _, c in CASES do
			local w, d, ceiling = c[1], c[2], c[3]
			local rest = {}
			for _, b in Greybox.pavilion(w, d, ceiling) do
				if not string.find(b.name, "Post", 1, true) then
					table.insert(rest, b)
				end
			end
			local hit = anyIntersects(rest, -w / 2 + EPS, w / 2 - EPS, EPS, ceiling - EPS, -d / 2 + EPS, d / 2 - EPS)
			if hit then
				error(`{hit} intrudes into the {w}x{d} pavilion`)
			end
			-- the middle of the floor is free of posts too
			local midHit = anyIntersects(
				named(Greybox.pavilion(w, d, ceiling), "Post"),
				-w / 2 + 4,
				w / 2 - 4,
				EPS,
				ceiling - EPS,
				-d / 2 + 4,
				d / 2 - 4
			)
			if midHit then
				error(`{midHit} stands in the middle of the {w}x{d} pavilion`)
			end
		end
	end)
end)

describe("Greybox.stairs", function()
	local RISES = { 14, 18, 7, 0.75, 9, 24 }

	-- Boxes sorted front to back; steps are the 1.5 deep boxes, landings the 6 deep ones.
	local function build(rise: number): ({ Box }, number)
		local boxes, run = Greybox.stairs(rise)
		local sorted = table.clone(boxes)
		table.sort(sorted, function(a, b)
			return a.cz - a.sz / 2 < b.cz - b.sz / 2
		end)
		return sorted, run
	end

	local function isStep(b: Box): boolean
		return math.abs(b.sz - Scale.STEP_TREAD) < 1e-6
	end

	local function isLanding(b: Box): boolean
		return math.abs(b.sz - Scale.LANDING_DEPTH) < 1e-6
	end

	it("climbs with equal risers of at most 0.75, the step count rounded up, to exactly the rise", function()
		for _, rise in RISES do
			local boxes = build(rise)
			local steps = 0
			local prevTop = 0
			local first: number? = nil
			for _, b in boxes do
				local top = b.cy + b.sy / 2
				if isStep(b) then
					steps += 1
					local r = top - prevTop
					expect(r > 0 and r <= Scale.STEP_RISE + 1e-6).toBe(true)
					if first == nil then
						first = r
					end
					expect(r).toBeCloseTo(first :: number, 1e-6)
				elseif isLanding(b) then
					expect(top).toBeCloseTo(prevTop, 1e-6)
				else
					error(`box {b.name} is neither a step nor a landing: depth {b.sz}`)
				end
				prevTop = top
			end
			expect(prevTop).toBeCloseTo(rise, 1e-6)
			expect(steps).toBe(math.ceil(rise / Scale.STEP_RISE - 1e-9))
		end
	end)

	it("lays the boxes contiguous from z = 0 and reports the total run", function()
		for _, rise in RISES do
			local boxes, run = build(rise)
			local z = 0
			for _, b in boxes do
				expect(b.cz - b.sz / 2).toBeCloseTo(z, 1e-6)
				z = b.cz + b.sz / 2
			end
			expect(run).toBeCloseTo(z, 1e-6)
			-- at least the treads: a 1:2 slope
			expect(run >= math.ceil(rise / Scale.STEP_RISE - 1e-9) * Scale.STEP_TREAD - 1e-6).toBe(true)
		end
	end)

	it("puts a landing after every 12 steps at most, never a longer run of steps", function()
		for _, rise in RISES do
			local boxes = build(rise)
			local streak = 0
			local landings = 0
			local steps = 0
			for _, b in boxes do
				if isStep(b) then
					streak += 1
					steps += 1
					expect(streak <= Scale.STEPS_PER_FLIGHT_MAX).toBe(true)
				else
					landings += 1
					streak = 0
				end
			end
			if steps > Scale.STEPS_PER_FLIGHT_MAX then
				expect(landings >= math.ceil(steps / Scale.STEPS_PER_FLIGHT_MAX) - 1).toBe(true)
			end
		end
	end)

	it("keeps every step solid down to y = 0", function()
		for _, rise in RISES do
			for _, b in build(rise) do
				if isStep(b) then
					expect(b.cy - b.sy / 2 <= 1e-6).toBe(true)
				end
			end
		end
	end)

	it("keeps the flight one width, centred on x = 0", function()
		for _, rise in RISES do
			local boxes = build(rise)
			for _, b in boxes do
				expect(b.sx > 0).toBe(true)
				expect(b.cx).toBeCloseTo(0, 1e-6)
				expect(b.sx).toBeCloseTo(boxes[1].sx, 1e-6)
			end
		end
	end)

	it("rejects a non-positive rise", function()
		expect(function()
			Greybox.stairs(0)
		end).toThrow()
		expect(function()
			Greybox.stairs(-3)
		end).toThrow()
	end)
end)

describe("Greybox.junctions", function()
	local flights: { Greybox.Flight } = {}
	for _, s in Paths.BUILT do
		if s.kind == "stairs" then
			table.insert(flights, s)
		end
	end
	local landings = Greybox.junctions(flights, Heightmap.height)

	-- (x, z) in a landing's own frame: how far across it and how far on from the edge it starts at.
	local function within(l: Greybox.Junction, x: number, z: number): (number, number)
		local rx, rz = x - l.x, z - l.z
		return rx * l.dz - rz * l.dx, rx * l.dx + rz * l.dz + l.depth / 2
	end
	local function covers(l: Greybox.Junction, x: number, z: number): boolean
		local across, along = within(l, x, z)
		return math.abs(across) < l.width / 2 - EPS and along > EPS and along < l.depth - EPS
	end
	-- The flight's low and high ends.
	local function ends(f: Greybox.Flight): (any, any)
		if Heightmap.height(f.b.x, f.b.z) >= Heightmap.height(f.a.x, f.a.z) then
			return f.a, f.b
		end
		return f.b, f.a
	end
	type Bend = { flight: Greybox.Flight, dx: number, dz: number, reach: number, top: number, on: { Greybox.Flight } }
	-- Every flight on Paths.BUILT that others climb on from: the way it climbs, how far from its foot its treads reach,
	-- and the flights climbing on. Found from the flights alone, never from a landing.
	local bends: { Bend } = {}
	for i, f in flights do
		local low, high = ends(f)
		local on = {}
		for j, g in flights do
			local foot = ends(g)
			if i ~= j and foot.x == high.x and foot.z == high.z then
				table.insert(on, g)
			end
		end
		if #on > 0 then
			local dx, dz = high.x - low.x, high.z - low.z
			local length = math.sqrt(dx * dx + dz * dz)
			local top = Heightmap.height(high.x, high.z)
			local _, run = Greybox.stairs(top - Heightmap.height(low.x, low.z), f.width)
			local reach = math.max(run, length)
			table.insert(bends, { flight = f, dx = dx / length, dz = dz / length, reach = reach, top = top, on = on })
		end
	end
	-- The point `along` from the flight's foot and `across` its middle line.
	local function at(b: Bend, along: number, across: number): (number, number)
		local low = ends(b.flight)
		return low.x + b.dx * along + b.dz * across, low.z + b.dz * along - b.dx * across
	end
	-- True when (x, z) is over the ground a flight's treads stand on.
	local function treads(f: Greybox.Flight, x: number, z: number): boolean
		local low, high = ends(f)
		local dx, dz = high.x - low.x, high.z - low.z
		local length = math.sqrt(dx * dx + dz * dz)
		local rx, rz = x - low.x, z - low.z
		local along, across = (rx * dx + rz * dz) / length, (rx * dz - rz * dx) / length
		return along >= 0 and along <= length and math.abs(across) <= f.width / 2
	end

	-- The camp's own flights part over level ground (Paths.spec), so its network may hold no such bend.
	it("lands every flight another one climbs on from, level with its top", function()
		expect(#landings).toBe(#bends)
		for i, b in bends do
			expect(landings[i].top).toBeCloseTo(b.top, 1e-6)
		end
	end)

	it("starts where the last tread ends: covers no step and leaves no slit", function()
		for i, b in bends do
			for across = -b.flight.width / 2, b.flight.width / 2, 0.25 do
				for along = 0, b.reach, 0.25 do
					local x, z = at(b, along, across)
					expect(covers(landings[i], x, z)).toBe(false)
				end
				local x, z = at(b, b.reach + 0.05, across)
				expect(covers(landings[i], x, z)).toBe(true)
			end
		end
	end)

	it("closes every bend on Paths.BUILT: a landing or a flight ahead of the last tread, all the way on", function()
		for i, b in bends do
			for across = -b.flight.width / 2, b.flight.width / 2, 0.25 do
				-- on from the last tread until a flight that climbs on is underfoot
				local reached = false
				for along = b.reach + 0.05, b.reach + 12, 0.1 do
					local x, z = at(b, along, across)
					for _, g in b.on do
						reached = reached or treads(g, x, z)
					end
					if reached or along > b.reach + landings[i].depth - 0.1 then
						break
					end
					expect(covers(landings[i], x, z)).toBe(true)
				end
			end
		end
	end)

	it("closes a turn of up to 60 degrees, whichever flight is the wider", function()
		-- a flight climbing +Z 24 up 64 (its treads take 60, and its top landing the rest), then one turning off it
		for _, degrees in { -60, -30, 0, 30, 60 } do
			for _, widths in { { 8, 8 }, { 6, 8 }, { 8, 6 } } do
				local a = math.rad(degrees)
				local below = { a = { x = 0, z = 0 }, b = { x = 0, z = 64 }, width = widths[1] }
				local above = {
					a = { x = 0, z = 64 },
					b = { x = 20 * math.sin(a), z = 64 + 20 * math.cos(a) },
					width = widths[2],
				}
				local made = Greybox.junctions({ below, above }, function(x, z)
					return (math.abs(x) + z) * 0.375
				end)
				expect(#made).toBe(1)
				expect(made[1].top).toBeCloseTo(24, 1e-6) -- the bend's height, not that of the ground under its middle
				expect(made[1].width).toBe(10)
				expect(made[1].z - made[1].depth / 2).toBeCloseTo(64, 1e-6)
				for across = -3.75, 3.75, 0.25 do
					-- from the lower flight's end edge on, until the point is over the upper flight
					for along = 0.05, 8, 0.25 do
						if across * math.sin(a) + along * math.cos(a) >= 0 then
							break
						end
						expect(covers(made[1], across, 64 + along)).toBe(true)
					end
				end
			end
		end
	end)

	it("reads a flight the same from either end, and leaves flights that meet no other alone", function()
		local up = { a = { x = 0, z = 0 }, b = { x = 0, z = 20 }, width = 6 }
		local on = { a = { x = 10, z = 30 }, b = { x = 0, z = 20 }, width = 8 }
		local height = function(_x: number, z: number): number
			return z
		end
		local one = Greybox.junctions({ up, on }, height)
		local other =
			Greybox.junctions({ { a = up.b, b = up.a, width = 6 }, { a = on.b, b = on.a, width = 8 } }, height)
		expect(#one).toBe(1)
		expect(one[1]).toEqual(other[1])
		expect(one[1].width).toBe(10)
		expect(#Greybox.junctions({ up }, height)).toBe(0)
		-- two flights meeting at their tops: nothing climbs on
		local down = { a = { x = 0, z = 40 }, b = { x = 0, z = 20 }, width = 6 }
		expect(#Greybox.junctions({ up, down }, function(_x, z)
			return -math.abs(z - 20)
		end)).toBe(0)
	end)
end)
