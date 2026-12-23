--!strict
-- Where the camp's prop meshes (WorldArt.PROPS) stand, each a kind, a centre on the ground and a yaw (its front is
-- local -Z): a for-sale sign by every lot, the fire in the campfire ring, a bell post beside the mess hall door, a
-- trail map at the drop-off and one where the terrace trail leaves main street, and lamp posts along main street, the
-- drive and the main trails (to the lodges, the waterfront and the campfire ring). Every footprint (as generated times its scale, turned by its yaw) keeps CLEAR off every built strip's
-- edge, out of every walk-in's walls and porch, off every other open-air site's pad but the green's, out of every
-- waterfront part, on dry ground inside the fence, and off every other prop that stands at the same time. CampBuilder stands them: a lot's sign with the
-- lot, a site's props with the site, the rest with the world.

local Boundary = require("./Boundary")
local Heightmap = require("./Heightmap")
local Lots = require("./Lots")
local Paths = require("./Paths")
local Scale = require("./Scale")
local Sites = require("./Sites")
local Waterfront = require("./Waterfront")
local WorldArt = require("./WorldArt")

-- `site`: built with that site (gone while it is a lot); `lot`: built with that lot (gone once it is bought).
export type Entry = { kind: string, x: number, z: number, yaw: number, site: string?, lot: string? }

local Decor = {}

local PORCH_DEPTH, PORCH_EXTRA = 5, 4 -- Greybox.exterior's porch deck: 5 deep, the door's width + 4 wide
local CLEAR = 1.05 -- a footprint's edge stands this far off every built strip's edge (1, and a sampling margin)
local SAMPLE = 0.5 -- spacing of the points round a footprint's edge that are checked
local STEP, REACH = 0.5, 20 -- a free spot is searched for on a STEP grid up to REACH from where it is wanted
local BELL_GAP = 6 -- the bell post's near edge this far beside the porch's side
-- How far its near edge stands out of the door wall, tried in order: out past the porch, then against the wall.
local BELL_OUTS = { 6, 8, 10, 1.5 }
-- A for-sale label shows this far off, and at least LABEL_PAST beyond the nearest trail's edge.
local LABEL_RANGE, LABEL_PAST = 85, 15
local LAMP_EVERY, LAMP_SPACING, LAMP_MAX = 36, 25, 24
-- A lamp stands LAMP_MARGIN past CLEAR off its strip: exactly CLEAR off fails the clearance checks on rounding.
local LAMP_MARGIN = 0.25
local LAMP_SLIDE = 8 -- a lamp stands at most this far along the strip from where it is wanted
local LAMP_SHIFTS = { 0, 4, -4, LAMP_SLIDE, -LAMP_SLIDE } -- tried along the strip when a lamp's spot is taken
-- The main trails lit besides main street and the drive, as runs of Paths segments' end points: the terrace 1 trails
-- along the lodges' fronts and past the washhouse to lodge 3, the waterfront trail past the dock to the creek mouth,
-- and the campfire ring's trail.
local LAMP_TRAILS: { { { number } } } = {
	{ { 44, 68 }, { 48, 68 }, { 70, 68 }, { 92, 68 }, { 104, 59 }, { 112, 55 } },
	{ { 44, 47 }, { 44, 25 }, { 48, 21 }, { 82, 21 } },
	{ { 44, 25 }, { 43, -2 }, { 47, -6 }, { 62, -6 } },
	{ { -24, 4 }, { -34, 2 }, { -39, -4 }, { -42, -55 }, { -42.6, -57.5 }, { -43, -88 }, { -48, -100 } },
	{ { -2, 17 }, { 0, -3 } },
}
-- The drop-off's map stands on the walk from the drop-off into camp, beside main street's start; the other where the
-- terrace 1 trail leaves main street's corridor east of the mess hall, the way up to staircase A.
local DROP_OFF_WALK = 14
local TERRACE_JUNCTION = { x = 44, z = 47 }
local GREEN = "flagpole_green"

local byId: { [string]: Sites.Site } = {}
for _, s in Sites.all() do
	byId[s.id] = s
end

-- Every walk-in shell's outer walls, the door side grown by the porch's depth along the whole wall (`band`); its own
-- props (the bell post) keep out of just the walls and the porch deck itself, since the mess hall's front has no room
-- past a full-width band before main street.
type Rect = { xMin: number, xMax: number, zMin: number, zMax: number }
type Shell = { id: string, band: Rect, walls: Rect, porch: Rect }
local buildings: { Shell } = {}
for _, s in Sites.all() do
	local kind = Sites.shellKind(s.id)
	if kind then
		local shell = Scale.BUILDINGS[kind]
		local hw, hd = shell.width / 2 + Scale.WALL, shell.depth / 2 + Scale.WALL
		local yaw = s.yaw or 0
		local fx, fz = -math.sin(yaw), -math.cos(yaw)
		local turned = math.abs(fx) > 0.7
		local hx, hz = if turned then hd else hw, if turned then hw else hd
		local deck = (Scale.doorSize(shell.door :: Scale.Door).width + PORCH_EXTRA) / 2
		local cx, cz = s.x + fx * (hd + PORCH_DEPTH / 2), s.z + fz * (hd + PORCH_DEPTH / 2)
		local px, pz = if turned then PORCH_DEPTH / 2 else deck, if turned then deck else PORCH_DEPTH / 2
		table.insert(buildings, {
			id = s.id,
			band = {
				xMin = s.x - hx - (if fx < -0.7 then PORCH_DEPTH else 0),
				xMax = s.x + hx + (if fx > 0.7 then PORCH_DEPTH else 0),
				zMin = s.z - hz - (if not turned and fz < 0 then PORCH_DEPTH else 0),
				zMax = s.z + hz + (if not turned and fz > 0 then PORCH_DEPTH else 0),
			},
			walls = { xMin = s.x - hx, xMax = s.x + hx, zMin = s.z - hz, zMax = s.z + hz },
			porch = { xMin = cx - px, xMax = cx + px, zMin = cz - pz, zMax = cz + pz },
		})
	end
end

local function halves(kind: string): (number, number)
	local art = WorldArt.PROPS[kind]
	return art.size.x * art.scale / 2, art.size.z * art.scale / 2
end

-- Half the footprint's diagonal: a circle holding it at any yaw.
local function radius(kind: string): number
	local hx, hz = halves(kind)
	return math.sqrt(hx * hx + hz * hz)
end

-- How far (x, z) stands past the nearest built strip's edge, and the nearest point on that strip's centreline.
local function nearestStrip(x: number, z: number): (number, number, number)
	local best, bx, bz = math.huge, x, z
	for _, s in Paths.BUILT do
		local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
		local len2 = dx * dx + dz * dz
		local t = if len2 == 0 then 0 else math.clamp(((x - s.a.x) * dx + (z - s.a.z) * dz) / len2, 0, 1)
		local px, pz = s.a.x + t * dx, s.a.z + t * dz
		local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) - s.width / 2
		if d < best then
			best, bx, bz = d, px, pz
		end
	end
	return best, bx, bz
end

-- The yaw that turns a prop's front (local -Z) from (x, z) to (tx, tz).
local function facing(x: number, z: number, tx: number, tz: number): number
	return math.atan2(-(tx - x), -(tz - z))
end

-- The centre and SAMPLE-spaced edge points of a footprint centred on (x, z), turned by yaw.
local function outline(kind: string, x: number, z: number, yaw: number): { { number } }
	local hx, hz = halves(kind)
	local c, s = math.cos(yaw), math.sin(yaw)
	local points = { { x, z } }
	local function add(lx: number, lz: number)
		table.insert(points, { x + lx * c + lz * s, z - lx * s + lz * c })
	end
	local nx, nz = math.ceil(2 * hx / SAMPLE), math.ceil(2 * hz / SAMPLE)
	for k = 0, nx do
		add(-hx + 2 * hx * k / nx, -hz)
		add(-hx + 2 * hx * k / nx, hz)
	end
	for k = 0, nz do
		add(-hx, -hz + 2 * hz * k / nz)
		add(hx, -hz + 2 * hz * k / nz)
	end
	return points
end

local all: { Entry } = {}

-- Whether a `kind` footprint at (x, z), turned by yaw, may stand: `own` is the site whose pad it may stand on, `pair`
-- a site or lot it never stands together with.
local function free(kind: string, x: number, z: number, yaw: number, own: string?, pair: string?): boolean
	local r = radius(kind)
	local edge = nearestStrip(x, z)
	if edge < CLEAR + math.min(halves(kind)) then
		return false
	end
	for _, e in all do
		local paired = pair ~= nil and (e.site == pair or e.lot == pair)
		if not paired and math.sqrt((e.x - x) ^ 2 + (e.z - z) ^ 2) < r + radius(e.kind) then
			return false
		end
	end
	for _, p in outline(kind, x, z, yaw) do
		local px, pz = p[1], p[2]
		if Heightmap.water(px, pz) ~= nil or not Boundary.inside(px, pz) then
			return false
		end
		for _, w in Waterfront.PARTS do
			if math.abs(px - w.cx) < w.sx / 2 and math.abs(pz - w.cz) < w.sz / 2 then
				return false
			end
		end
		for _, b in buildings do
			for _, rect in if b.id == own then { b.walls, b.porch } else { b.band } do
				if px > rect.xMin and px < rect.xMax and pz > rect.zMin and pz < rect.zMax then
					return false
				end
			end
		end
		for _, s in Sites.all() do
			if s.w > 0 and s.id ~= GREEN and s.id ~= own and not Sites.shellKind(s.id) then
				local hx, hz = Sites.halves(s)
				if math.abs(px - s.x) < hx and math.abs(pz - s.z) < hz then
					return false
				end
			end
		end
		if edge < CLEAR + r and nearestStrip(px, pz) < CLEAR then
			return false
		end
	end
	return true
end

local function add(kind: string, x: number, z: number, yaw: number, site: string?, lot: string?): Entry
	local e = table.freeze({ kind = kind, x = x, z = z, yaw = yaw, site = site, lot = lot })
	table.insert(all, e)
	return e
end

-- Grid offsets within REACH, nearest first.
local OFFSETS: { { number } } = {}
for i = -REACH / STEP, REACH / STEP do
	for k = -REACH / STEP, REACH / STEP do
		local dx, dz = i * STEP, k * STEP
		if dx * dx + dz * dz <= REACH * REACH then
			table.insert(OFFSETS, { dx, dz, dx * dx + dz * dz })
		end
	end
end
table.sort(OFFSETS, function(p, q)
	if p[3] ~= q[3] then
		return p[3] < q[3]
	elseif p[1] ~= q[1] then
		return p[1] < q[1]
	end
	return p[2] < q[2]
end)

-- The free spot nearest (x, z) for a `kind` facing the nearest built strip.
local function facingPath(kind: string, x: number, z: number, own: string?, pair: string?): (number, number, number)
	for _, o in OFFSETS do
		local cx, cz = x + o[1], z + o[2]
		local _, px, pz = nearestStrip(cx, cz)
		local yaw = facing(cx, cz, px, pz)
		if free(kind, cx, cz, yaw, own, pair) then
			return cx, cz, yaw
		end
	end
	error(`a {kind} has nowhere to stand near ({x}, {z})`)
end

-- The fire at the campfire ring's centre.
local ring = byId.campfire_ring
assert(free("campfire", ring.x, ring.z, 0, ring.id), "the campfire has no room at the ring's centre")
add("campfire", ring.x, ring.z, 0, ring.id)

-- The bell post facing out of the mess hall door, BELL_GAP beside the porch's side, its near edge BELL_OUTS out of the
-- door wall: the first side and distance that is free.
do
	local hall = byId.mess_hall
	local shell = Scale.BUILDINGS.messHall
	local yaw = hall.yaw or 0
	local fx, fz = -math.sin(yaw), -math.cos(yaw)
	local ax, az = -fz, fx
	local hx, hz = halves("bellPost")
	local along = Scale.doorSize(shell.door :: Scale.Door).width / 2 + PORCH_EXTRA / 2 + BELL_GAP + hx
	local face = shell.depth / 2 + Scale.WALL + hz
	local placed = false
	for _, out in BELL_OUTS do
		for _, side in { 1, -1 } do
			local x = hall.x + ax * side * along + fx * (face + out)
			local z = hall.z + az * side * along + fz * (face + out)
			if not placed and free("bellPost", x, z, yaw, hall.id) then
				add("bellPost", x, z, yaw, hall.id)
				placed = true
			end
		end
	end
	assert(placed, "the bell post has no room beside the mess hall door")
end

-- The trail maps.
do
	local drop = Paths.DROP_OFF
	local x, z, yaw = facingPath("trailMap", drop.x, drop.z - DROP_OFF_WALK)
	add("trailMap", x, z, yaw)
	x, z, yaw = facingPath("trailMap", TERRACE_JUNCTION.x, TERRACE_JUNCTION.z)
	add("trailMap", x, z, yaw)
end

-- A for-sale sign by every lot: the free spot nearest where Lots puts its sign, facing the nearest strip.
local forLot: { [string]: Entry } = {}
for _, id in Lots.PURCHASABLE do
	local sign = Lots.lot(id, nil).sign
	local x, z, yaw = facingPath("forSale", sign.x, sign.z, nil, id)
	forLot[id] = add("forSale", x, z, yaw, nil, id)
end

-- Lamp posts along LAMP_TRAILS, then main street and the drive: chains of strip segments end to end, a lamp wanted
-- LAMP_EVERY on from the last one along each (the first LAMP_EVERY / 2 in), on alternating sides, its thin side to the
-- strip and its footprint CLEAR off the edge; a taken spot tries LAMP_SHIFTS along the strip, either side, and is
-- skipped when none is free or another lamp stands within LAMP_SPACING, the next wanted 2 * LAMP_SLIDE further on.
do
	type Run = { a: Sites.Point, b: Sites.Point, width: number }
	local chains: { { Run } } = {}
	for _, trail in LAMP_TRAILS do
		local chain: { Run } = {}
		for i = 1, #trail - 1 do
			local a, b = trail[i], trail[i + 1]
			local found: Run? = nil
			for _, s in Paths.SEGMENTS do
				if s.a.x == a[1] and s.a.z == a[2] and s.b.x == b[1] and s.b.z == b[2] then
					found = s
				elseif s.a.x == b[1] and s.a.z == b[2] and s.b.x == a[1] and s.b.z == a[2] then
					found = { a = s.b, b = s.a, width = s.width }
				end
			end
			table.insert(chain, (assert(found, `no path from ({a[1]}, {a[2]}) to ({b[1]}, {b[2]})`)))
		end
		table.insert(chains, chain)
	end
	local last: Paths.Segment? = nil
	for _, s in Paths.SEGMENTS do
		if s.kind == "street" or s.kind == "drive" then
			if last and last.kind == s.kind and last.b.x == s.a.x and last.b.z == s.a.z then
				table.insert(chains[#chains], s)
			else
				table.insert(chains, { s })
			end
			last = s
		end
	end
	local lamps: { Entry } = {}
	local hx = halves("lampPost")
	for _, chain in chains do
		local total = 0
		for _, s in chain do
			total += math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
		end
		-- The point at arc length t along the chain, its strip's unit direction and half width.
		local function at(t: number): (number, number, number, number, number)
			for _, s in chain do
				local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
				local len = math.sqrt(dx * dx + dz * dz)
				if t <= len then
					return s.a.x + dx * t / len, s.a.z + dz * t / len, dx / len, dz / len, s.width / 2
				end
				t -= len
			end
			error("past the chain's end")
		end
		local side = 1
		local want = LAMP_EVERY / 2
		while want <= total + LAMP_SLIDE and #lamps < LAMP_MAX do
			local done: number? = nil
			for _, shift in LAMP_SHIFTS do
				for _, s in { side, -side } do
					local t = want + shift
					if not done and t >= 0 and t <= total then
						local cx, cz, ux, uz, half = at(t)
						-- The normal on side s; the lamp's local X along it.
						local nx, nz = -uz * s, ux * s
						local off = half + hx + CLEAR + LAMP_MARGIN
						local x, z = cx + nx * off, cz + nz * off
						local yaw = math.atan2(-nz, nx)
						local spaced = true
						for _, l in lamps do
							spaced = spaced and math.sqrt((l.x - x) ^ 2 + (l.z - z) ^ 2) >= LAMP_SPACING
						end
						if spaced and free("lampPost", x, z, yaw) then
							table.insert(lamps, add("lampPost", x, z, yaw))
							side = -s
							done = t
						end
					end
				end
			end
			want = if done then done + LAMP_EVERY else want + 2 * LAMP_SLIDE
		end
	end
end

Decor.ALL = table.freeze(all)

-- The for-sale sign by lot `id`.
function Decor.forLot(id: string): Entry
	return assert(forLot[id], `{id} is not a lot`)
end

-- How far off lot `id`'s for-sale label shows: LABEL_RANGE, or further where the nearest trail is, so that a sign on the
-- far shore reads from a stretch of it.
function Decor.labelRange(id: string): number
	local e = Decor.forLot(id)
	return math.max(LABEL_RANGE, nearestStrip(e.x, e.z) + LABEL_PAST)
end

-- The props built with site `id`.
function Decor.at(id: string): { Entry }
	local out: { Entry } = {}
	for _, e in all do
		if e.site == id then
			table.insert(out, e)
		end
	end
	return out
end

-- The props built with the world: neither a site's nor a lot's.
function Decor.world(): { Entry }
	local out: { Entry } = {}
	for _, e in all do
		if e.site == nil and e.lot == nil then
			table.insert(out, e)
		end
	end
	return out
end

return table.freeze(Decor)
