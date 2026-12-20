--!strict
-- Pure geometry for the Camp Entrance archway, carved signboard, and arrival plaza connectors matching
-- docs/games/camp-director/assets/concept-art/02-entrance-arch-gatehouse.png. All arch and sign pieces are in the
-- arch's local frame: origin on the ground at Sites.GATE (0, y, 235), +Z facing County Road, -Z facing camp.
-- CampBuilder places each piece as a Roblox Part; tests/Entrance.spec.luau checks clearances and grounding.

local Entrance = {}

export type Kind = "box" | "cylinder" | "wedge"
export type Role = "stone" | "stoneCap" | "log" | "logEnd" | "roof" | "trim" | "wall" | "metal"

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
}

Entrance.CLEAR_WIDTH = 28 -- clear road gap between pier caps is 28.2 (strictly >= 26)
Entrance.CLEAR_HEIGHT = 17 -- lower crossbeam underside is 17.6 (strictly >= 16)
Entrance.PIER_X = 17.0
-- East pier outer face is 19.9; gatehouse (depth 10 + 2 walls = 12, half 6) door wall stands at 25.0 (5.1 clear),
-- and its roof overhang (-2 -> 23.0) clears the arch roof (+21.6) by 1.4.
Entrance.GATEHOUSE_X = 31.0

Entrance.SIGN_Y = 21.4
Entrance.SIGN_SIZE = table.freeze({ x = 24.0, y = 2.9, z = 0.75 })

-- West split-rail connector from the west pier straight to the boundary fence midpoint post at (-29, 222).
Entrance.WEST_WING = table.freeze({
	table.freeze({ x = -19.7, z = 235 }),
	table.freeze({ x = -29, z = 222 }),
})

-- Drop-off turnaround loop planter island centre and outer ring radius (clears the loop's lampPost at 3.08, 213.62).
Entrance.ISLAND = table.freeze({ x = 0, z = 208, radius = 3.0 })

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

return table.freeze(Entrance)
