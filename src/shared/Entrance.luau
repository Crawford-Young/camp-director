--!strict
-- Pure geometry for the Camp Entrance archway, carved signboard, and arrival plaza connectors matching
-- docs/games/camp-director/assets/concept-art/02-entrance-arch-gatehouse.png. All arch and sign pieces are in the
-- arch's local frame: origin on the ground at Sites.GATE (0, y, 235), +Z facing County Road, -Z facing camp.
-- CampBuilder places each piece as a Roblox Part; tests/Entrance.spec.luau checks clearances and grounding.

local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Sites = require("./Sites")

local Entrance = {}

export type Kind = "box" | "cylinder" | "wedge" | "ball"
export type Role =
	"stone"
	| "stoneCap"
	| "log"
	| "logEnd"
	| "roof"
	| "trim"
	| "wall"
	| "metal"
	| "wood"
	| "rock"
	| "mulch"
	| "shrub"
	| "pad"
	| "paint"
	| "amber"

export type Piece = {
	name: string,
	kind: Kind,
	role: Role,
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	rx: number?,
	ry: number?,
	rz: number?,
	from: { x: number, y: number, z: number }?,
	to: { x: number, y: number, z: number }?,
	diameter: number?,
	collide: boolean?, -- nil is solid
}

export type Rect = { x: number, z: number, hx: number, hz: number }

Entrance.CLEAR_WIDTH = 28 -- clear road gap between pier caps is 28.2 (strictly >= 26)
Entrance.CLEAR_HEIGHT = 17 -- lower crossbeam underside is 17.6 (strictly >= 16)
Entrance.PIER_X = 17.0
-- East pier outer face is 19.9; gatehouse (depth 10 + 2 walls = 12, half 6) door wall stands at 25.0 (5.1 clear),
-- and its roof overhang (-2 -> 23.0) clears the arch roof (+21.6) by 1.4.
Entrance.GATEHOUSE_X = 31.0

Entrance.SIGN_Y = 21.4
Entrance.SIGN_SIZE = table.freeze({ x = 24.0, y = 2.9, z = 0.75 })

-- West split-rail fence from the west pier to the creek bank. The boundary fence is across the water: the drive fills
-- the ground between the creek and the boundary, so there is no dry line to it.
Entrance.WEST_WING = table.freeze({
	table.freeze({ x = -19.7, z = 235 }),
	table.freeze({ x = -24, z = 228 }),
})

-- Planter island inside the drop-off loop, west of the line campers walk down the middle to the gate.
Entrance.ISLAND = table.freeze({ x = -7, z = 208, radius = 3.0 })

Entrance.PAD_HALF = 6 -- the drop-off pad is square

-- Fence spans whose midpoints fall inside the gravel parking bay are skipped so the fence never cuts across stalls.
Entrance.PARKING_BOUNDS = table.freeze({ xMin = 30.5, xMax = 53.5, zMin = 197.5, zMax = 226.5 })

local ROOF_LENGTH = 43.2
local ROOF_HALF = 4.6
local ROOF_EAVE_Y = 24.4
local ROOF_PITCH = 8 / 12
local ROOF_THICK = 0.9

local function box(
	name: string,
	role: Role,
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	rx: number?,
	ry: number?,
	rz: number?
): Piece
	return {
		name = name,
		kind = "box",
		role = role,
		cx = cx,
		cy = cy,
		cz = cz,
		sx = sx,
		sy = sy,
		sz = sz,
		rx = rx or 0,
		ry = ry or 0,
		rz = rz or 0,
	}
end

local function wedge(
	name: string,
	role: Role,
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	ry: number?
): Piece
	return {
		name = name,
		kind = "wedge",
		role = role,
		cx = cx,
		cy = cy,
		cz = cz,
		sx = sx,
		sy = sy,
		sz = sz,
		rx = 0,
		ry = ry or 0,
		rz = 0,
	}
end

local function cylinder(
	name: string,
	role: Role,
	ax: number,
	ay: number,
	az: number,
	bx: number,
	by: number,
	bz: number,
	diameter: number
): Piece
	local dx, dy, dz = bx - ax, by - ay, bz - az
	local len = math.sqrt(dx * dx + dy * dy + dz * dz)
	return {
		name = name,
		kind = "cylinder",
		role = role,
		cx = (ax + bx) / 2,
		cy = (ay + by) / 2,
		cz = (az + bz) / 2,
		sx = len,
		sy = diameter,
		sz = diameter,
		from = { x = ax, y = ay, z = az },
		to = { x = bx, y = by, z = bz },
		diameter = diameter,
	}
end

-- River-stone piers, round peeled-timber columns/beams/braces, and gabled green-shingled roof cap.
function Entrance.archParts(): { Piece }
	local out: { Piece } = {}
	local px = Entrance.PIER_X

	for _, side in { -1, 1 } do
		local x = side * px
		local tag = if side < 0 then "West" else "East"
		-- Tapered river-stone pier, base sunk 2.5 studs into ground so slopes never expose a gap.
		table.insert(out, box(`{tag}PierBase`, "stone", x, -0.25, 0, 5.6, 4.5, 5.6))
		table.insert(out, box(`{tag}PierShaft`, "stone", x, 3.75, 0, 4.8, 3.5, 4.8))
		table.insert(out, box(`{tag}PierCap`, "stoneCap", x, 5.95, 0, 5.8, 0.9, 5.8))
		-- Upright peeled-timber column seated inside the stone cap.
		table.insert(out, cylinder(`{tag}ArchColumn`, "log", x, 6.1, 0, x, 24.6, 0, 2.4))
		-- Angled timber knee brace supporting the lower crossbeam.
		table.insert(out, cylinder(`{tag}ArchBrace`, "log", side * 16.5, 13.8, 0, side * 13.3, 18.2, 0, 1.25))
	end

	-- Lower and upper horizontal round crossbeams with pale heartwood end discs.
	table.insert(out, cylinder("ArchBeamLower", "log", -20.2, 18.6, 0, 20.2, 18.6, 0, 2.0))
	table.insert(out, cylinder("ArchBeamUpper", "log", -20.4, 24.2, 0, 20.4, 24.2, 0, 2.0))
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "West" else "East"
		table.insert(out, cylinder(`{tag}LowerLogEnd`, "logEnd", side * 20.15, 18.6, 0, side * 20.29, 18.6, 0, 1.82))
		table.insert(out, cylinder(`{tag}UpperLogEnd`, "logEnd", side * 20.35, 24.2, 0, side * 20.49, 24.2, 0, 1.82))
	end

	-- Gabled green-shingled roof cap matching Greybox.slope convention.
	local angle = math.atan(ROOF_PITCH)
	local rise = ROOF_HALF * ROOF_PITCH
	local long = ROOF_HALF / math.cos(angle) + ROOF_THICK * math.tan(angle)
	for i, side in { -1, 1 } do
		local uz, uy = -side * math.cos(angle), math.sin(angle)
		local nz, ny = side * math.sin(angle), math.cos(angle)
		local cz = side * ROOF_HALF + uz * long / 2 + nz * ROOF_THICK / 2
		local cy = ROOF_EAVE_Y + uy * long / 2 + ny * ROOF_THICK / 2
		table.insert(out, box(`RoofSlope{i}`, "roof", 0, cy, cz, ROOF_LENGTH, ROOF_THICK, long, side * angle, 0, 0))
	end
	local ridgeTop = ROOF_EAVE_Y + rise + ROOF_THICK / math.cos(angle)
	table.insert(out, box("RidgeCap", "trim", 0, ridgeTop - 0.15, 0, ROOF_LENGTH + 0.4, 0.7, 1.1))

	-- Gable infill wedges closing both ends above the upper beam.
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "West" else "East"
		local gx = side * 19.0
		table.insert(
			out,
			wedge(`{tag}GableNorth`, "wall", gx, ROOF_EAVE_Y + rise / 2, -ROOF_HALF / 2, 1.0, rise, ROOF_HALF, 0)
		)
		table.insert(
			out,
			wedge(`{tag}GableSouth`, "wall", gx, ROOF_EAVE_Y + rise / 2, ROOF_HALF / 2, 1.0, rise, ROOF_HALF, math.pi)
		)
	end

	-- Five exposed round rafters beneath the eaves.
	for i, rx in { -17.0, -8.5, 0, 8.5, 17.0 } do
		table.insert(out, cylinder(`Rafter{i}`, "log", rx, 24.1, -4.4, rx, 24.1, 4.4, 0.85))
	end

	return out
end

-- Carved wooden signboard and iron hangers suspended between the lower and upper crossbeams.
function Entrance.signParts(): { Piece }
	local s = Entrance.SIGN_SIZE
	local y = Entrance.SIGN_Y
	return {
		box("Board", "log", 0, y, 0, s.x, s.y, s.z),
		box("SignNotch", "log", 0, y, 0, s.x + 1.4, 1.8, 0.68),
		box("SignTrimTop", "trim", 0, y + 1.52, 0, s.x + 0.6, 0.30, 0.92),
		box("SignTrimBottom", "trim", 0, y - 1.52, 0, s.x + 0.6, 0.30, 0.92),
		box("SignHangerLeft", "metal", -7.5, 23.45, 0, 0.32, 1.5, 0.32),
		box("SignHangerRight", "metal", 7.5, 23.45, 0, 0.32, 1.5, 0.32),
	}
end

-- Conservative axis-aligned bounds (xMin, xMax, yMin, yMax, zMin, zMax) for any Piece in local arch coordinates.
function Entrance.bounds(p: Piece): (number, number, number, number, number, number)
	if p.kind == "cylinder" and p.from and p.to and p.diameter then
		local r = p.diameter / 2
		return math.min(p.from.x, p.to.x) - r,
			math.max(p.from.x, p.to.x) + r,
			math.min(p.from.y, p.to.y) - r,
			math.max(p.from.y, p.to.y) + r,
			math.min(p.from.z, p.to.z) - r,
			math.max(p.from.z, p.to.z) + r
	end
	local rx, ry = p.rx or 0, p.ry or 0
	local hx, hy, hz = p.sx / 2, p.sy / 2, p.sz / 2
	-- Rotate half-extents by ry around Y, then rx around X.
	local cy, sy = math.abs(math.cos(ry)), math.abs(math.sin(ry))
	local rx1 = hx * cy + hz * sy
	local rz1 = hx * sy + hz * cy
	local cx, sx = math.abs(math.cos(rx)), math.abs(math.sin(rx))
	local ry2 = hy * cx + rz1 * sx
	local rz2 = hy * sx + rz1 * cx
	return p.cx - rx1, p.cx + rx1, p.cy - ry2, p.cy + ry2, p.cz - rz2, p.cz + rz2
end

-- True when `p` stays strictly outside the road clearance volume [-halfW, halfW] x [0, height].
-- Uses exact swept-segment sampling for angled cylinders so diagonal knee braces are verified accurately.
function Entrance.clearsOpening(p: Piece, halfW: number, height: number): boolean
	if p.kind == "cylinder" and p.from and p.to and p.diameter then
		local r = p.diameter / 2
		local steps = 64
		for i = 0, steps do
			local t = i / steps
			local x = p.from.x + (p.to.x - p.from.x) * t
			local y = p.from.y + (p.to.y - p.from.y) * t
			local dx = math.max(math.abs(x) - halfW, 0)
			local dy = math.max(y - height, -y, 0)
			if dx * dx + dy * dy < r * r then
				return false
			end
		end
		return true
	end
	local x0, x1, y0, y1 = Entrance.bounds(p)
	local overlapX = x0 < halfW and x1 > -halfW
	local overlapY = y0 < height and y1 > 0
	return not (overlapX and overlapY)
end

-- The plaza pieces below are in world coordinates; the arch and sign above are in the arch's local frame.

local FENCE_TOP = 3.2
local RAIL_HEIGHTS = { 1.3, 2.6 }

-- Split-rail fence through `points`: a post at each and two rails between. Not solid, like the boundary fence.
local function railFence(name: string, points: { { x: number, z: number } }): { Piece }
	local out: { Piece } = {}
	for i, q in points do
		local y = Heightmap.height(q.x, q.z)
		local p = box(`{name}Post`, "wood", q.x, y + (FENCE_TOP - 1.5) / 2, q.z, 0.75, FENCE_TOP + 1.5, 0.75)
		p.collide = false
		table.insert(out, p)
		local n = points[i + 1]
		if n then
			local ny = Heightmap.height(n.x, n.z)
			for _, h in RAIL_HEIGHTS do
				local length = math.sqrt((n.x - q.x) ^ 2 + (n.z - q.z) ^ 2)
				local rail = box(
					`{name}Rail`,
					"wood",
					(q.x + n.x) / 2,
					(y + ny) / 2 + h,
					(q.z + n.z) / 2,
					0.4,
					0.4,
					length,
					nil,
					math.atan2(n.x - q.x, n.z - q.z)
				)
				rail.from = { x = q.x, y = y + h, z = q.z }
				rail.to = { x = n.x, y = ny + h, z = n.z }
				rail.collide = false
				table.insert(out, rail)
			end
		end
	end
	return out
end

function Entrance.westWingParts(): { Piece }
	local a, b = Entrance.WEST_WING[1], Entrance.WEST_WING[2]
	return railFence("WestWing", { a, { x = (a.x + b.x) / 2, z = (a.z + b.z) / 2 }, b })
end

-- Low stone ring, mulch bed, boulders and shrubs inside the drop-off loop.
function Entrance.islandParts(): { Piece }
	local cx, cz, r = Entrance.ISLAND.x, Entrance.ISLAND.z, Entrance.ISLAND.radius
	local out: { Piece } = {}
	local sides = 12
	for i = 0, sides - 1 do
		local a = 2 * math.pi * (i + 0.5) / sides
		local apothem = r * math.cos(math.pi / sides)
		local x, z = cx + apothem * math.cos(a), cz + apothem * math.sin(a)
		local length = 2 * r * math.sin(math.pi / sides) + 0.35
		local y = Heightmap.height(x, z)
		table.insert(out, box("IslandCurb", "stone", x, y - 0.1, z, 1.0, 2.8, length, nil, -a))
	end
	local y = Heightmap.height(cx, cz)
	local top = y + 0.85
	local d = r * 2 - 0.8
	local mulch = box("IslandMulch", "mulch", cx, y - 0.275, cz, 2.25, d, d, nil, nil, math.pi / 2)
	mulch.kind = "cylinder"
	table.insert(out, mulch)
	table.insert(out, box("IslandBoulder", "rock", cx, top + 0.55, cz, 1.8, 1.5, 1.6, 0.08, 0.5, 0.05))
	for i, o in
		{ { -0.34, -0.24, 1.3, 0.95, 1.15 }, { 0.36, 0.16, 1.15, 0.85, 1.05 }, { -0.14, 0.36, 1.05, 0.75, 0.95 } }
	do
		local x, z = cx + o[1] * r, cz + o[2] * r
		table.insert(out, box(`IslandRock{i}`, "rock", x, top + o[4] * 0.35, z, o[3], o[4], o[5], nil, i * 0.9))
	end
	for i, o in { { 0.85, -0.75, 2.1 }, { -0.95, 0.35, 1.5 } } do
		local size = o[3]
		local shrub = box(`IslandShrub{i}`, "shrub", cx + o[1], top + size * 0.3, cz + o[2], size, size * 0.85, size)
		shrub.kind = "ball"
		shrub.collide = false
		table.insert(out, shrub)
	end
	return out
end

local PARKING = (function(): Sites.Site
	for _, s in Sites.all() do
		if s.id == "parking_bay" then
			return s
		end
	end
	error("no parking_bay site")
end)()

local CURB = 0.8

local EAST_CURB_IN = 2 -- the bank outside the bay's east edge is higher than the curb
local WALK_GAP = table.freeze({ from = 210, to = 218.5 }) -- where campers walk out east
local HIDEOUT_GAP = table.freeze({ from = 42, to = 48 }) -- in x: where they walk out to the hiding spot behind the bay

-- Low curbs round the parking bay. The west side is open to the drive; the east and south sides have a gap for campers.
function Entrance.curbParts(): { Piece }
	local s = PARKING
	local y = Heightmap.height(s.x, s.z) - 0.15
	local east = s.x + s.w / 2 - EAST_CURB_IN
	local x0, x1 = s.x - s.w / 2 + 1, east + CURB / 2 -- the ground rises past the west edge
	local north, south = s.z - s.d / 2, s.z + s.d / 2
	local function eastCurb(z0: number, z1: number): Piece
		return box("ParkingCurbEast", "stone", east, y, (z0 + z1) / 2, CURB, 2.1, z1 - z0)
	end
	local function southCurb(xa: number, xb: number): Piece
		return box("ParkingCurbSouth", "stone", (xa + xb) / 2, y, south, xb - xa, 2.1, CURB)
	end
	return {
		box("ParkingCurbNorth", "stone", (x0 + x1) / 2, y, north, x1 - x0, 2.1, CURB),
		southCurb(x0, HIDEOUT_GAP.from),
		southCurb(HIDEOUT_GAP.to, x1),
		eastCurb(north + CURB / 2, WALK_GAP.from),
		eastCurb(WALK_GAP.to, south - CURB / 2),
	}
end

Entrance.BAY_PROUD = 0.35 -- how far the bay's gravel stands over the ground

-- Four painted lines making three stalls, from the aisle on the west side to the east curb.
function Entrance.stallParts(): { Piece }
	local s = PARKING
	local y = Heightmap.height(s.x, s.z) + Entrance.BAY_PROUD + 0.03
	local x0, x1 = s.x - s.w / 2 + 6, s.x + s.w / 2 - EAST_CURB_IN - CURB / 2
	local out: { Piece } = {}
	for k = 0, 3 do
		local z = s.z - s.d / 2 + 0.5 + (s.d - 1) * k / 3
		out[k + 1] = box("StallLine", "paint", (x0 + x1) / 2, y, z, x1 - x0, 0.06, 0.5)
		out[k + 1].collide = false
	end
	return out
end

-- The parking sign's post, then a board on each side of it, so both ways read. A board's lettering is on its local +Z face.
function Entrance.baySignParts(): (Piece, { Piece })
	local s = PARKING
	local x, z = s.x - s.w / 2 + 1, s.z + s.d / 2 - 2
	local y = Heightmap.height(x, z)
	local yaw = -math.rad(35)
	local post = box("ParkingSignPost", "wood", x, y + 2.1, z, 0.55, 6.2, 0.55, nil, yaw)
	local boards = {}
	for i, turn in { yaw, yaw + math.pi } do
		local ahead = 0.55 / 2 + 0.25 / 2 + 0.03 -- clear of the post and of the board's thinner trim
		local bx, bz = x + ahead * math.sin(turn), z + ahead * math.cos(turn)
		boards[i] = box("ParkingSignBoard", "log", bx, y + 4.8, bz, 4.4, 1.4, 0.25, nil, turn)
		boards[i].collide = false
	end
	return post, boards
end

local PAD_THICK = 2
local PAD_SAMPLE = 0.5
local PAD_PROUD = 0.06

-- The drop-off pad, tilted to the ground, then its four painted edge stripes.
function Entrance.padParts(): { Piece }
	local at, half = Paths.DROP_OFF, Entrance.PAD_HALF
	-- The slope between the ground under its north and south edges, each taken as a whole: the loop falls away to
	-- either side of here.
	local function across(z: number): number
		local sum, count = 0, 0
		for x = -half, half, PAD_SAMPLE do
			sum += Heightmap.height(at.x + x, z)
			count += 1
		end
		return sum / count
	end
	local north, south = across(at.z - half), across(at.z + half)
	local pitch = math.atan2(north - south, 2 * half)
	-- Then lifted clear of the highest bump anywhere under it.
	local top = -math.huge
	for x = -half, half, PAD_SAMPLE do
		for z = -half, half, PAD_SAMPLE do
			top = math.max(top, Heightmap.height(at.x + x, at.z + z) + z * math.tan(pitch))
		end
	end
	top += PAD_PROUD

	-- `up` is measured from the pad's top along its own up axis, `along` down the slope.
	local function on(
		name: string,
		role: Role,
		x: number,
		up: number,
		along: number,
		sx: number,
		sy: number,
		sz: number
	)
		return box(
			name,
			role,
			at.x + x,
			top + up * math.cos(pitch) - along * math.sin(pitch),
			at.z + up * math.sin(pitch) + along * math.cos(pitch),
			sx,
			sy,
			sz,
			pitch
		)
	end
	local out = { on("DropOff", "pad", 0, -PAD_THICK / 2, 0, 2 * half, PAD_THICK, 2 * half) }
	local edge = half - 0.25
	for _, side in { -1, 1 } do
		table.insert(out, on("DropOffStripe", "amber", 0, 0.02, side * edge, 2 * half, 0.06, 0.5))
		table.insert(out, on("DropOffStripe", "paint", side * edge, 0.02, 0, 0.5, 0.06, 2 * half - 1))
	end
	for i = 2, #out do
		out[i].collide = false
	end
	return out
end

-- World height of the top face of a pitched box such as the pad, over (x, z).
function Entrance.topAt(p: Piece, z: number): number
	local pitch = p.rx or 0
	return p.cy + p.sy / 2 / math.cos(pitch) - (z - p.cz) * math.tan(pitch)
end

-- The boundary fence stops where the bay cuts it, so this carries it round behind the bay to the gatehouse wall.
function Entrance.bayFenceParts(): { Piece }
	return railFence("BayFence", {
		{ x = 55, z = 222 },
		{ x = 54.5, z = 227 },
		{ x = 46, z = 227 },
		{ x = 37.6, z = 227 },
	})
end

-- What trees and bushes must keep off, beyond the sites' own pads.
function Entrance.footprints(): { Rect }
	local out: { Rect } = {}
	for _, group in { Entrance.westWingParts(), Entrance.islandParts(), Entrance.curbParts(), Entrance.bayFenceParts() } do
		for _, p in group do
			local x0, x1, _, _, z0, z1 = Entrance.bounds(p)
			table.insert(out, { x = (x0 + x1) / 2, z = (z0 + z1) / 2, hx = (x1 - x0) / 2, hz = (z1 - z0) / 2 })
		end
	end
	-- The gatehouse with its roof overhang and its counter.
	table.insert(out, { x = Entrance.GATEHOUSE_X, z = Sites.GATE.z, hx = 8, hz = 9 })
	return out
end

return table.freeze(Entrance)
