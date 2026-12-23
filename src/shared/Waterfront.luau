--!strict
-- The waterfront's layout in world studs: the H-dock with its crib, low dive, ladders, lifeguard chair, swim raft and
-- canoe rack; the three-level high dive; the water blob and its launch tower; the waterslide's tower and chute.
-- Every piece is axis-aligned boxes sized for a 5.5-stud camper, climbed by Scale's stairs or ladders. CampBuilder
-- turns PARTS and CHUTE's bars into parts; the spec holds the layout to the lake, the paths and Scale.

local Heightmap = require("./Heightmap")
local Scale = require("./Scale")

-- A box: centre and size. `base` stands in the water or on the ground (nothing lands on it), `deck` is walked on,
-- `climb` is a ladder, `solid` collides.
export type Part = {
	site: string,
	piece: string,
	name: string,
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	solid: boolean,
	base: boolean,
	deck: boolean,
	climb: boolean,
}
-- A straight flight: its foot's centre (x, z) at height y0, climbing `steps` risers of `rise` along (dx, dz).
export type Flight = {
	site: string,
	x: number,
	z: number,
	dx: number,
	dz: number,
	y0: number,
	steps: number,
	rise: number,
}
-- Where a diver, a launched blob rider or a slider hits the water.
export type Entry = { name: string, x: number, z: number }
export type Point3 = { x: number, y: number, z: number }
-- A straight piece of the chute: a box `width` across and `height` thick round the line from a to b.
export type Bar = { name: "Chute" | "ChuteWall", a: Point3, b: Point3, width: number, height: number }

local Waterfront = {}

local W = Heightmap.LAKE_WATER_Y
local TREAD = Scale.STEP_TREAD
local DECK = W + 2 -- the dock's deck top
local RAIL = 3.5
local LADDER_FOOT = W - 4 -- ladders reach 4 under the surface

Waterfront.GAP = 12 -- least plan gap between two sites' pieces
Waterfront.PATCH = 12 -- the open deep-water square each entry lands in

local parts: { Part } = {}
local landings: { [string]: { x: number, z: number } } = {}
local flights: { Flight } = {}
local entries: { Entry } = {}

type Flags = { solid: boolean?, base: boolean?, deck: boolean?, climb: boolean? }

local function add(
	site: string,
	piece: string,
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	y0: number,
	y1: number,
	flags: Flags?
)
	local f: Flags = flags or {}
	table.insert(
		parts,
		table.freeze({
			site = site,
			piece = piece,
			name = name,
			cx = (x0 + x1) / 2,
			cy = (y0 + y1) / 2,
			cz = (z0 + z1) / 2,
			sx = math.abs(x1 - x0),
			sy = math.abs(y1 - y0),
			sz = math.abs(z1 - z0),
			solid = if f.solid == nil then true else f.solid,
			base = f.base == true,
			deck = f.deck == true,
			climb = f.climb == true,
		})
	)
end

-- A deck slab 1 thick whose top is `top`.
local function deck(
	site: string,
	piece: string,
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	top: number,
	base: boolean?
)
	add(site, piece, name, x0, x1, z0, z1, top - 1, top, { deck = true, base = base ~= false })
end

-- A square leg from a stud under the ground or the lake bed (or under `floor`, when lower) up to `top`.
local function leg(site: string, piece: string, x: number, z: number, top: number, floor: number?)
	local foot = math.min(Heightmap.height(x, z), floor or math.huge) - 1
	add(site, piece, "Leg", x - 0.5, x + 0.5, z - 0.5, z + 0.5, foot, top, { base = true })
end

-- A 2 x 2 ladder (a truss) from `foot` to `top` beside (x, z).
local function ladder(site: string, piece: string, x: number, z: number, foot: number, top: number)
	add(site, piece, "Ladder", x - 1, x + 1, z - 1, z + 1, foot, top, { climb = true })
end

-- A rail RAIL tall standing on `y` along an axis-aligned line.
local function rail(site: string, piece: string, x0: number, x1: number, z0: number, z1: number, y: number)
	local t = 0.2
	add(
		site,
		piece,
		"Rail",
		math.min(x0, x1) - t,
		math.max(x0, x1) + t,
		math.min(z0, z1) - t,
		math.max(z0, z1) + t,
		y,
		y + RAIL
	)
end

-- A flight along z (dz = 1 or -1) or x (dx), width `width`, each step a TREAD box 1 thick under its top.
local function flight(
	site: string,
	piece: string,
	x: number,
	z: number,
	dx: number,
	dz: number,
	y0: number,
	steps: number,
	rise: number,
	width: number
)
	assert(rise <= Scale.STEP_RISE + 1e-9 and steps <= Scale.STEPS_PER_FLIGHT_MAX, "a flight breaks Scale's stairs")
	table.insert(
		flights,
		table.freeze({ site = site, x = x, z = z, dx = dx, dz = dz, y0 = y0, steps = steps, rise = rise })
	)
	for i = 1, steps do
		local mx, mz = x + dx * (i - 0.5) * TREAD, z + dz * (i - 0.5) * TREAD
		local hx = if dx ~= 0 then TREAD / 2 else width / 2
		local hz = if dz ~= 0 then TREAD / 2 else width / 2
		local stepTop = y0 + i * rise
		add(site, piece, "Step", mx - hx, mx + hx, mz - hz, mz + hz, stepTop - 1, stepTop)
	end
end

-- The H-dock ------------------------------------------------------------------------------------------------------
-- Arms 10 wide along z, parallel to the shore, joined by a crossbar on the trail's line z = -55; a 10-wide gangway
-- from the trail's end at (-44, -55). The crib is the south bay, closed by a float line between the arm ends.

do
	local s = "waterfront_dock"
	deck(s, "gangway", "Gangway", -44, -57, -50, -60, DECK)
	landings[s] = table.freeze({ x = -44, z = -55 })
	local armZ0, armZ1 = -88, -22
	for _, x in { -62, -102 } do
		deck(s, "dock", "Arm", x - 5, x + 5, armZ0, armZ1, DECK)
		for _, z in { armZ0 + 1, -55, armZ1 - 1 } do
			for _, u in { -4, 4 } do
				leg(s, "dock", x + u, z, DECK - 1)
			end
		end
	end
	deck(s, "dock", "Crossbar", -67, -97, -50, -60, DECK)
	add(s, "dock", "FloatLine", -67, -97, armZ0 + 0.3, armZ0 + 0.7, W, W + 0.4, { solid = false })
	-- The low dive: a step up off the outer arm, a 4-wide board 3 over the water reaching east into the crib.
	add(s, "dock", "LowDiveStep", -102, -99, -78, -74, DECK, DECK + 0.5)
	add(s, "dock", "LowDive", -99, -89, -78, -74, W + 2.6, W + 3)
	table.insert(entries, table.freeze({ name = "low dive", x = -83, z = -76 }))
	-- Ladders out of the crib on each arm's inner face.
	ladder(s, "dock", -68, -72, LADDER_FOOT, DECK)
	ladder(s, "dock", -96, -66, LADDER_FOOT, DECK)
	-- The lifeguard chair on the crossbar, facing the crib: a seat 8 over the deck on four legs, its ladder behind.
	for _, u in { -1.2, 1.2 } do
		for _, v in { -1.2, 1.2 } do
			add(s, "dock", "ChairLeg", -82 + u - 0.3, -82 + u + 0.3, -58 + v - 0.3, -58 + v + 0.3, DECK, DECK + 7.5)
		end
	end
	add(s, "dock", "ChairSeat", -83.5, -80.5, -59.5, -56.5, DECK + 7.5, DECK + 8)
	ladder(s, "dock", -82, -55.5, DECK, DECK + 8)
	-- The swim raft beside the crib, 12 past its float line, a stud over the water with a ladder up.
	deck(s, "raft", "Raft", -74, -90, -100, -116, W + 1)
	ladder(s, "raft", -82, -99, LADDER_FOOT, W + 1)
	-- The canoe rack on the beach east of the trail, south of the gangway: two posts and three canoes stacked.
	local rackX, rackZ = -36, -66
	local ground = Heightmap.height(rackX, rackZ)
	for _, z in { rackZ - 7, rackZ + 7 } do
		add(
			s,
			"canoe_rack",
			"RackPost",
			rackX - 0.5,
			rackX + 0.5,
			z - 0.5,
			z + 0.5,
			ground - 1,
			ground + 6,
			{ base = true }
		)
	end
	for k = 1, 3 do
		local y = ground + 1.5 * k
		add(s, "canoe_rack", "Canoe", rackX - 1.5, rackX + 1.5, rackZ - 8, rackZ + 8, y, y + 1.2)
	end
end

-- The high dive ---------------------------------------------------------------------------------------------------
-- A 20 x 22.5 tower: a switchback stair on its west 12 (lane A up north, a landing, lane B back south), a platform
-- over its east 8 at each level with a 6-wide board reaching 8 east over open water, 9 clear over every step and
-- landing. Levels: the swim-up deck a stud over the water, then 10, 20 and 30 over it.

do
	local s, p = "high_dive", "high_dive"
	local cx, cz = -176, -61.25
	local x0, x1, z0, z1 = cx - 10, cx + 10, cz - 11.25, cz + 11.25
	local south, north = z0 + Scale.LANDING_DEPTH, z1 - Scale.LANDING_DEPTH -- the flights run between these
	local levels = { W + 1, W + 10, W + 20, W + 30 }
	local bands = { cz - 7, cz, cz + 7 }
	for k, y in levels do
		deck(s, p, "Platform", cx + 2, x1, z0, z1, y)
		deck(s, p, "Landing", x0, cx + 2, z0, south, y)
		if k == 1 then
			ladder(s, p, cx + 6, z0 - 1, LADDER_FOOT, y)
			continue
		end
		local below = levels[k - 1]
		local rise = (y - below) / 14
		local mid = below + 7 * rise
		flight(s, p, cx - 7, south, 0, 1, below, 7, rise, 6)
		deck(s, p, "Landing", x0, cx + 2, north, z1, mid)
		flight(s, p, cx - 1, north, 0, -1, mid, 7, rise, 6)
		local band = bands[k - 1]
		add(s, p, "Board", x1, x1 + 8, band - 3, band + 3, y - 0.4, y)
		rail(s, p, x1, x1 + 8, band - 3, band - 3, y)
		rail(s, p, x1, x1 + 8, band + 3, band + 3, y)
		table.insert(entries, table.freeze({ name = `high dive {k - 1}`, x = x1 + 10, z = band }))
		rail(s, p, x0, x1, z0, z0, y)
		rail(s, p, x0, x0, z0, south - 0.2, y) -- stops short of the lane A foot
		-- The platform rails stand on the platform, clear of the stairwell lanes and landings beside it.
		rail(s, p, cx + 2.2, x1, z1, z1, y)
		rail(s, p, cx + 2.2, cx + 2.2, south, z1, y)
		rail(s, p, x1, x1, z0, band - 3, y)
		rail(s, p, x1, x1, band + 3, z1, y)
	end
	for _, u in { x0 + 0.5, x1 - 0.5 } do
		for _, v in { z0 + 0.5, cz, z1 - 0.5 } do
			if u > cx or v ~= cz then -- no post in the west stair lane
				leg(s, p, u, v, levels[#levels] - 1)
			end
		end
	end
end

-- The water blob --------------------------------------------------------------------------------------------------
-- A 44 x 16 blob floating along z; a launch platform 14 over the water at its north end; a 4-wide stair up its
-- west side in two flights from a swim-up deck. A rider sits on the south end and lands past it.

do
	local s, p = "water_blob", "water_blob"
	local bx, bz0, bz1 = -129, -78, -34
	add(s, p, "Blob", bx - 8, bx + 8, bz0, bz1, W - 1.5, W + 3.5, { base = true })
	local top = W + 14
	deck(s, p, "LaunchPlatform", -142, -120, bz1, bz1 + 6, top)
	rail(s, p, -142, -120, bz1 + 6, bz1 + 6, top)
	rail(s, p, -120, -120, bz1, bz1 + 6, top)
	local steps = math.ceil((top - (W + 1)) / Scale.STEP_RISE)
	local rise = (top - (W + 1)) / steps
	local half = steps // 2
	local landing = bz1 - half * TREAD - Scale.LANDING_DEPTH
	local foot = landing - (steps - half) * TREAD
	flight(s, p, -140, foot, 0, 1, W + 1, steps - half, rise, 4)
	local mid = W + 1 + (steps - half) * rise
	deck(s, p, "Landing", -142, -138, landing, landing + Scale.LANDING_DEPTH, mid)
	flight(s, p, -140, landing + Scale.LANDING_DEPTH, 0, 1, mid, half, rise, 4)
	deck(s, p, "SwimDeck", -143, -137, foot - 6, foot, W + 1)
	ladder(s, p, -140, foot - 7, LADDER_FOOT, W + 1)
	for _, x in { -141.5, -120.5 } do
		leg(s, p, x, bz1 + 5.5, top - 1)
	end
	leg(s, p, -141.5, landing + 3, mid - 1)
	table.insert(entries, table.freeze({ name = "blob launch", x = bx, z = bz0 - 8 }))
end

-- The waterslide --------------------------------------------------------------------------------------------------
-- A tower on the south shore climbed by a switchback (an odd number of flights so the top lands at the north end),
-- a platform 36 over the water, and an 8-wide walled chute: west along the shore, north, then east to its exit 2 over
-- deep water. Its two turns are level, so one leg's floor meets the next without a step.

local START = W + 36
local CHUTE_HALF, CHUTE_WALL = 4, 2
local CHUTE_FLOOR, CHUTE_WALL_WIDTH = 0.5, 0.4
local chute: { Point3 } = {}
local bars: { Bar } = {}

do
	local s, p = "waterslide", "slide_tower"
	local x0, x1 = -98, -86
	local north = -136 -- the flights' north end; the top platform is north of it
	local ground = Heightmap.height(-92, -152)
	local rise = START - ground
	local n = math.ceil(rise / Scale.STEP_RISE)
	local f = math.ceil(n / Scale.STEPS_PER_FLIGHT_MAX)
	if f % 2 == 0 then
		f += 1
	end
	local per = math.ceil(n / f)
	local r = rise / (f * per)
	local south = north - per * TREAD
	deck(s, p, "Landing", x0, x1, south - Scale.LANDING_DEPTH, south, ground)
	landings[s] = table.freeze({ x = (x0 + x1) / 2, z = south - Scale.LANDING_DEPTH / 2 })
	for k = 1, f do
		local y0 = ground + (k - 1) * per * r
		local y1 = y0 + per * r
		if k % 2 == 1 then
			flight(s, p, -95, south, 0, 1, y0, per, r, 6)
			deck(s, p, if k == f then "TopPlatform" else "Landing", x0, x1, north, north + Scale.LANDING_DEPTH, y1)
		else
			flight(s, p, -89, north, 0, -1, y0, per, r, 6)
			deck(s, p, "Landing", x0, x1, south - Scale.LANDING_DEPTH, south, y1)
		end
	end
	rail(s, p, x0, x1, north + Scale.LANDING_DEPTH, north + Scale.LANDING_DEPTH, START)
	rail(s, p, x1, x1, north, north + Scale.LANDING_DEPTH, START)
	rail(s, p, -92, x1, north, north, START)
	for _, x in { x0 + 0.5, x1 - 0.5 } do
		for _, z in { south - Scale.LANDING_DEPTH + 0.5, north + Scale.LANDING_DEPTH - 0.5 } do
			leg(s, p, x, z, START - 1, ground - 1) -- from under the foot landing
		end
	end

	local zc = north + Scale.LANDING_DEPTH / 2
	local plan = { { x = x0, z = zc }, { x = -158, z = zc }, { x = -158, z = -105 }, { x = -130, z = -105 } }
	-- How far along the plan each corner is; all of the fall happens between the turns' level squares.
	local at = { 0 }
	for i = 2, #plan do
		at[i] = at[i - 1] + math.abs(plan[i].x - plan[i - 1].x) + math.abs(plan[i].z - plan[i - 1].z)
	end
	local total = at[#plan]
	local function sloped(d: number): number
		local run = d
		for i = 2, #plan - 1 do
			run -= math.clamp(d - (at[i] - CHUTE_HALF), 0, 2 * CHUTE_HALF)
		end
		return run
	end
	-- The point `d` along leg i's plan, counted from the slide's start.
	local function along(i: number, d: number): Point3
		local a, b = plan[i], plan[i + 1]
		local u = (d - at[i]) / (at[i + 1] - at[i])
		return table.freeze({
			x = a.x + (b.x - a.x) * u,
			y = START - (START - (W + 2)) * sloped(d) / sloped(total),
			z = a.z + (b.z - a.z) * u,
		})
	end
	local function bar(name: "Chute" | "ChuteWall", a: Point3, b: Point3, width: number, height: number)
		table.insert(bars, table.freeze({ name = name, a = a, b = b, width = width, height = height }))
	end
	-- A wall on the floor from a to b, (ox, oz) to its side.
	local function wall(a: Point3, b: Point3, ox: number, oz: number)
		local up = CHUTE_WALL / 2
		bar(
			"ChuteWall",
			table.freeze({ x = a.x + ox, y = a.y + up, z = a.z + oz }),
			table.freeze({ x = b.x + ox, y = b.y + up, z = b.z + oz }),
			CHUTE_WALL_WIDTH,
			CHUTE_WALL
		)
	end
	for i = 1, #plan - 1 do
		local first, last = i == 1, i == #plan - 1
		local a = along(i, at[i] + (if first then 0 else CHUTE_HALF))
		local b = along(i, at[i + 1] - (if last then 0 else CHUTE_HALF))
		-- the leg's direction, times half the chute
		local hx, hz = math.sign(b.x - a.x) * CHUTE_HALF, math.sign(b.z - a.z) * CHUTE_HALF
		table.insert(chute, a)
		table.insert(chute, b)
		bar("Chute", a, b, 2 * CHUTE_HALF, CHUTE_FLOOR)
		wall(a, b, -hz, hx)
		wall(a, b, hz, -hx)
		if not last then
			-- The turn: walled ahead and on the side away from the next leg.
			local corner = along(i, at[i + 1])
			table.insert(chute, corner)
			local far = table.freeze({ x = corner.x + hx, y = corner.y, z = corner.z + hz })
			bar("Chute", b, far, 2 * CHUTE_HALF, CHUTE_FLOOR)
			local after = plan[i + 2]
			local nx, nz = math.sign(after.x - corner.x) * CHUTE_HALF, math.sign(after.z - corner.z) * CHUTE_HALF
			wall(b, far, -nx, -nz)
			local past = 1 + CHUTE_WALL_WIDTH / 2 / CHUTE_HALF -- as far as the other wall's outer face
			wall(
				table.freeze({ x = corner.x - nx * past, y = corner.y, z = corner.z - nz * past }),
				table.freeze({ x = corner.x + nx, y = corner.y, z = corner.z + nz }),
				hx,
				hz
			)
		end
	end
	-- Each leg's plan, grown by half the chute at its turns; a post under the chute every 14 studs.
	for i = 1, #plan - 1 do
		local a, b = plan[i], plan[i + 1]
		add(
			s,
			"slide_chute",
			"Chute",
			math.min(a.x, b.x) - CHUTE_HALF,
			math.max(a.x, b.x) + CHUTE_HALF,
			math.min(a.z, b.z) - CHUTE_HALF,
			math.max(a.z, b.z) + CHUTE_HALF,
			along(i, at[i + 1]).y,
			along(i, at[i]).y,
			{ solid = false }
		)
	end
	for i = 1, #plan - 1 do
		local d = at[i] + 10
		while d < math.min(at[i + 1], total - 8) do
			local q = along(i, d)
			add(
				s,
				"slide_chute",
				"ChutePost",
				q.x - 0.5,
				q.x + 0.5,
				q.z - 0.5,
				q.z + 0.5,
				Heightmap.height(q.x, q.z) - 1,
				q.y - 0.5,
				{ base = true }
			)
			d += 14
		end
	end
	local exit = chute[#chute]
	table.insert(entries, table.freeze({ name = "slide exit", x = exit.x + 7, z = exit.z }))
end

Waterfront.PARTS = table.freeze(parts)
Waterfront.FLIGHTS = table.freeze(flights)
Waterfront.ENTRIES = table.freeze(entries)
-- The line a rider follows, start to exit, and the boxes the chute is built from.
Waterfront.CHUTE = table.freeze({ points = table.freeze(chute), bars = table.freeze(bars), width = 2 * CHUTE_HALF })

-- The site's footprint: the bounding box of its parts but rails, ladders, the raft and the canoe rack, as centre and size.
function Waterfront.footprint(site: string): (number, number, number, number)
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for _, q in parts do
		local skip = q.name == "Rail" or q.name == "Ladder" or q.piece == "raft" or q.piece == "canoe_rack"
		if q.site == site and not skip then
			x0, x1 = math.min(x0, q.cx - q.sx / 2), math.max(x1, q.cx + q.sx / 2)
			z0, z1 = math.min(z0, q.cz - q.sz / 2), math.max(z1, q.cz + q.sz / 2)
		end
	end
	return (x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0
end

-- A site's parts, in PARTS order; empty for a site with none.
function Waterfront.partsOf(site: string): { Part }
	local out: { Part } = {}
	for _, q in parts do
		if q.site == site then
			table.insert(out, q)
		end
	end
	return out
end

-- Where a camper walks on to a site from dry shore: the dock gangway's land end, the waterslide stair's foot landing;
-- nil for a site reached only by swimming (the high dive, the water blob).
function Waterfront.landing(site: string): { x: number, z: number }?
	return landings[site]
end

-- The H-dock's ways, clear of the lifeguard chair's ladder on the crossbar and of the low dive's step on the outer arm.
local CROSS_Z = -52
local OUTER_LANE_X = -104.5
local ON_LANE = 0.5 -- studs off a lane that still count as on it
local GANGWAY_TURN = table.freeze({ x = -48, z = CROSS_Z })

-- The turns from a site's landing to a point on its deck, walking on the deck all the way; empty when straight on.
-- The H-dock's: along the crossbar, then down the arm.
function Waterfront.turns(site: string, x: number, z: number): { { x: number, z: number } }
	if site ~= "waterfront_dock" or x > -57 then
		return {}
	end
	local out = { GANGWAY_TURN }
	if math.abs(z - CROSS_Z) >= ON_LANE then
		local column = if x > -97 then x else OUTER_LANE_X
		table.insert(out, table.freeze({ x = column, z = CROSS_Z }))
		if math.abs(x - column) >= ON_LANE then
			table.insert(out, table.freeze({ x = column, z = z }))
		end
	end
	return out
end

return table.freeze(Waterfront)
