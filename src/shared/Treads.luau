--!strict
-- The built surfaces a trail runs over: every stairs leg of Paths.BUILT as a flight of steps, and the footbridge's deck
-- over the creek. CampBuilder builds its parts from these shapes, a walker stands on them by Treads.height, and gets
-- on and off them at their ends (Treads.overSide).

local Greybox = require("./Greybox")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Scale = require("./Scale")
local Sites = require("./Sites")

type Point = Sites.Point
-- One step or landing: its middle `cz` and depth `sz` in studs along the flight from its low end, and its top's
-- height.
export type Tread = { name: string, cz: number, sz: number, top: number }
-- A flight climbs from the ground at `low` (height yLow) to the ground at `high` (yHigh); `index` is its leg in
-- Paths.BUILT.
export type Flight = {
	index: number,
	low: Point,
	high: Point,
	yLow: number,
	yHigh: number,
	width: number,
	treads: { Tread },
}
export type End = { x: number, y: number, z: number }
-- A bridge's deck: the middle of its top edge over each bank, and its width. It laps DECK_LAP on to each bank past
-- that.
export type Deck = { id: string, from: End, to: End, width: number }

local Treads = {}

Treads.DECK_LIFT = 0.3 -- a deck's top above the ground it starts from: a step any character takes
Treads.DECK_LAP = 0.5
local DECK_CLEAR = 0.5 -- the least a deck's ends start above the water, where a bank is lower than that

-- The shapes ----------------------------------------------------------------------------------------------------------

-- A stairs leg as a Greybox flight from its lower end's ground to its upper end's, with a top landing carrying on to
-- the upper end when the steps are shorter than the leg.
local function flightOf(index: number, s: Paths.Segment): Flight
	local low, high = s.a, s.b
	local yLow, yHigh = Heightmap.height(s.a.x, s.a.z), Heightmap.height(s.b.x, s.b.z)
	if yHigh < yLow then
		low, high, yLow, yHigh = s.b, s.a, yHigh, yLow
	end
	local length = math.sqrt((high.x - low.x) ^ 2 + (high.z - low.z) ^ 2)
	local boxes, run = Greybox.stairs(yHigh - yLow, s.width)
	local treads: { Tread } = {}
	for _, b in boxes do
		table.insert(treads, table.freeze({ name = b.name, cz = b.cz, sz = b.sz, top = yLow + b.cy + b.sy / 2 }))
	end
	if run < length then
		table.insert(
			treads,
			table.freeze({ name = "TopLanding", cz = (run + length) / 2, sz = length - run, top = yHigh })
		)
	end
	return table.freeze({
		index = index,
		low = low,
		high = high,
		yLow = yLow,
		yHigh = yHigh,
		width = s.width,
		treads = table.freeze(treads),
	})
end

local FOOT_STEP = 1 -- studs between the places looked at
local FOOT_DEEP = 1
-- How low a step or landing of `f` reaches: FOOT_DEEP into the lowest ground under the whole of its foot, not only
-- under its middle, or under the flight's low end where that is lower still.
function Treads.bottom(f: Flight, t: Tread): number
	local dx, dz = f.high.x - f.low.x, f.high.z - f.low.z
	local length = math.sqrt(dx * dx + dz * dz)
	local ux, uz = dx / length, dz / length
	local lowest = f.yLow
	local rows, across = math.ceil(t.sz / FOOT_STEP), math.ceil(f.width / FOOT_STEP)
	for i = 0, rows do
		local along = t.cz + t.sz * (i / rows - 0.5)
		for k = 0, across do
			local side = f.width * (k / across - 0.5)
			local x, z = f.low.x + ux * along - uz * side, f.low.z + uz * along + ux * side
			lowest = math.min(lowest, Heightmap.height(x, z), Heightmap.drawn(x, z))
		end
	end
	return lowest - FOOT_DEEP
end

-- A bridge site's deck along x across its span (w), site.d wide, each end on the bank above the water.
local function deckOf(site: Sites.Site): Deck
	local surface = Heightmap.water(site.x, site.z) or Heightmap.height(site.x, site.z)
	local function bank(x: number): End
		local y = math.max(Heightmap.height(x, site.z), surface + DECK_CLEAR) + Treads.DECK_LIFT
		return table.freeze({ x = x, y = y, z = site.z })
	end
	return table.freeze({
		id = site.id,
		from = bank(site.x - site.w / 2),
		to = bank(site.x + site.w / 2),
		width = site.d,
	})
end

local flights: { Flight } = {}
for index, s in Paths.BUILT do
	if s.kind == "stairs" then
		table.insert(flights, flightOf(index, s))
	end
end
Treads.FLIGHTS = table.freeze(flights)

local decks: { [string]: Deck } = {}
for _, site in Sites.all() do
	if site.kind == "bridge" then
		decks[site.id] = deckOf(site)
	end
end
Treads.DECKS = table.freeze(decks) -- by site id

-- Standing on them ----------------------------------------------------------------------------------------------------

-- A level-sided strip of ground plan and the line a walker's feet follow along it: heights `y` at `along` studs from
-- (x, z) in the direction (ux, uz), straight between them. The box bounds it.
type Knot = { along: number, y: number }
type Strip = {
	x: number,
	z: number,
	ux: number,
	uz: number,
	half: number,
	knots: { Knot },
	railed: boolean,
	xMin: number,
	xMax: number,
	zMin: number,
	zMax: number,
}

local EDGE = 1e-6 -- a point on a strip's very edge is on it

local function strip(a: Point, b: Point, width: number, knots: { Knot }, railed: boolean): Strip
	local length = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
	local ux, uz = (b.x - a.x) / length, (b.z - a.z) / length
	local half = width / 2 + EDGE
	local hx, hz = math.abs(uz) * half + EDGE, math.abs(ux) * half + EDGE
	return {
		x = a.x,
		z = a.z,
		ux = ux,
		uz = uz,
		half = half,
		knots = knots,
		railed = railed,
		xMin = math.min(a.x, b.x) - hx,
		xMax = math.max(a.x, b.x) + hx,
		zMin = math.min(a.z, b.z) - hz,
		zMax = math.max(a.z, b.z) + hz,
	}
end

-- A flight's line: from the ground at its foot to the middle of the first step, on through the middle of every other,
-- and level along each landing until half a step's tread before the next step.
local function climb(f: Flight): Strip
	local knots: { Knot } = { { along = 0, y = f.yLow } }
	for _, t in f.treads do
		local inset = math.max(t.sz - Scale.STEP_TREAD, 0) / 2
		table.insert(knots, { along = t.cz - inset, y = t.top })
		if inset > 0 then
			table.insert(knots, { along = t.cz + inset, y = t.top })
		end
	end
	local last = f.treads[#f.treads]
	table.insert(knots, { along = last.cz + last.sz / 2, y = f.yHigh })
	return strip(f.low, f.high, f.width, knots, false)
end

-- A deck's line: its top, laps included.
local function cross(d: Deck): Strip
	local a, b = d.from, d.to
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local lap = Treads.DECK_LAP / math.sqrt(dx * dx + dy * dy + dz * dz)
	local from = { x = a.x - dx * lap, z = a.z - dz * lap }
	local to = { x = b.x + dx * lap, z = b.z + dz * lap }
	local length = math.sqrt(dx * dx + dz * dz) * (1 + 2 * lap)
	return strip(from, to, d.width, { { along = 0, y = a.y - dy * lap }, { along = length, y = b.y + dy * lap } }, true)
end

local strips: { Strip } = {}
for _, f in flights do
	table.insert(strips, climb(f))
end
for _, d in decks do
	table.insert(strips, cross(d))
end

-- The height of a strip's line `along` studs from its start.
local function lineAt(s: Strip, along: number): number
	local knots = s.knots
	local k = 2
	while k < #knots and along > knots[k].along do
		k += 1
	end
	local a, b = knots[k - 1], knots[k]
	return a.y + (b.y - a.y) * math.clamp((along - a.along) / (b.along - a.along), 0, 1)
end

-- The height a walker's feet are at on the flight or deck over (x, z), at most half a riser off a step's top (a whole
-- one at the foot of a flight); nil where there is none and the walker stands on the ground.
function Treads.height(x: number, z: number): number?
	for _, s in strips do
		if x >= s.xMin and x <= s.xMax and z >= s.zMin and z <= s.zMax then
			local dx, dz = x - s.x, z - s.z
			local along, side = dx * s.ux + dz * s.uz, math.abs(dx * s.uz - dz * s.ux)
			if side <= s.half and along >= -EDGE and along <= s.knots[#s.knots].along + EDGE then
				return lineAt(s, along)
			end
		end
	end
	return nil
end

-- The most a walker steps up or down over the side of a flight, on to the ground from its edge to BESIDE studs out.
local SIDE_STEP = 1
local BESIDE = 1

-- Whether the ground beside a flight or deck, at `along` past its side `edge`, is within that step of its line.
local function levelBeside(s: Strip, along: number, edge: number): boolean
	local y = lineAt(s, along)
	for _, out in { edge, edge + math.sign(edge) * BESIDE } do
		local ground = Heightmap.height(s.x + s.ux * along + s.uz * out, s.z + s.uz * along - s.ux * out)
		if math.abs(y - ground) > SIDE_STEP then
			return false
		end
	end
	return true
end

-- Whether the straight walk from (ax, az) to (bx, bz) goes over the side of a flight more than a step above or below
-- the ground there, or through a rail of the bridge.
function Treads.overSide(ax: number, az: number, bx: number, bz: number): boolean
	for _, s in strips do
		if
			math.max(ax, bx) >= s.xMin
			and math.min(ax, bx) <= s.xMax
			and math.max(az, bz) >= s.zMin
			and math.min(az, bz) <= s.zMax
		then
			local fromAlong, fromSide = (ax - s.x) * s.ux + (az - s.z) * s.uz, (ax - s.x) * s.uz - (az - s.z) * s.ux
			local toAlong, toSide = (bx - s.x) * s.ux + (bz - s.z) * s.uz, (bx - s.x) * s.uz - (bz - s.z) * s.ux
			for _, edge in { -s.half, s.half } do
				if (fromSide > edge) ~= (toSide > edge) then
					local along = fromAlong + (toAlong - fromAlong) * (edge - fromSide) / (toSide - fromSide)
					if
						along >= 0
						and along <= s.knots[#s.knots].along
						and (s.railed or not levelBeside(s, along, edge))
					then
						return true
					end
				end
			end
		end
	end
	return false
end

return table.freeze(Treads)
