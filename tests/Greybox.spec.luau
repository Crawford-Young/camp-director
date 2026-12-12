--!strict
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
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

	it("walls up a window a piece taller than the sill stands against, keeping the rest", function()
		local w, d, c = 20, 16, 12 -- one window a side wall, centred at z = 0
		local function runsWith(pieces): (number, number, number)
			local boxes = Greybox.building(w, d, c, "single", pieces)
			return #windowRuns(boxes, -w / 2 - WALL / 2, d),
				#windowRuns(boxes, w / 2 + WALL / 2, d),
				#Greybox.windows(w, d, pieces)
		end
		local left, right, listed = runsWith({ piece(-w / 2 + 2, 1.5, 4, 0.5, SILL + 3) })
		expect(left).toBe(0)
		expect(right).toBe(1)
		expect(listed).toBe(1)
		-- Low enough to sit under the sill, set back from the wall, or beside the window: the window stays.
		for _, p in
			{ piece(-w / 2 + 1, 0, 2, 8, SILL), piece(-w / 2 + 3, 0, 2, 8, SILL + 3), piece(-w / 2 + 2, 4, 4, 4, 9) }
		do
			left, right, listed = runsWith({ p })
			expect(left).toBe(1)
			expect(right).toBe(1)
			expect(listed).toBe(2)
		end
		local boxes = Greybox.building(w, d, c, "single", { piece(-w / 2 + 2, 1.5, 4, 0.5, SILL + 3) })
		for _, b in boxes do
			expect(b.sx > 0 and b.sy > 0 and b.sz > 0).toBe(true)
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
