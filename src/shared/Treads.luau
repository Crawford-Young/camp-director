--!strict
-- The built surfaces a trail runs over: every stairs leg of Paths.BUILT as a flight of steps, and the footbridge's deck
-- over the creek. CampBuilder builds its parts from these shapes and a walker stands on them by Treads.height, so
-- nobody walks inside a staircase or along the creek's bed.

local Greybox = require("./Greybox")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Scale = require("./Scale")
local Sites = require("./Sites")

type Point = Sites.Point
-- One step or landing: its middle `cz` and depth `sz` in studs along the flight from its low end, and its top's height.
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
-- A bridge's deck: the middle of its top edge over each bank, and its width. It laps DECK_LAP on to each bank past that.
export type Deck = { id: string, from: End, to: End, width: number }

local Treads = {}

Treads.DECK_LIFT = 0.3 -- a deck's top above the ground it starts from: a step any character takes
Treads.DECK_LAP = 0.5
local DECK_CLEAR = 0.5 -- the least a deck's ends start above the water, where a bank is lower than that

-- The shapes ----------------------------------------------------------------------------------------------------------

-- A stairs leg as a Greybox flight from its lower end's ground to its upper end's, with a top landing carrying on to the
-- upper end when the steps are shorter than the leg.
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
	xMin: number,
	xMax: number,
	zMin: number,
	zMax: number,
}

local EDGE = 1e-6 -- a point on a strip's very edge is on it

local function strip(a: Point, b: Point, width: number, knots: { Knot }): Strip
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
	return strip(f.low, f.high, f.width, knots)
end

-- A deck's line: its top, laps included.
local function cross(d: Deck): Strip
	local a, b = d.from, d.to
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local lap = Treads.DECK_LAP / math.sqrt(dx * dx + dy * dy + dz * dz)
	local from = { x = a.x - dx * lap, z = a.z - dz * lap }
	local to = { x = b.x + dx * lap, z = b.z + dz * lap }
	local length = math.sqrt(dx * dx + dz * dz) * (1 + 2 * lap)
	return strip(from, to, d.width, { { along = 0, y = a.y - dy * lap }, { along = length, y = b.y + dy * lap } })
end

local strips: { Strip } = {}
for _, f in flights do
	table.insert(strips, climb(f))
end
for _, d in decks do
	table.insert(strips, cross(d))
end

-- The height a walker's feet are at on the flight or deck over (x, z), at most half a riser off a step's top (a whole
-- one at the foot of a flight); nil where there is none and the walker stands on the ground.
function Treads.height(x: number, z: number): number?
	for _, s in strips do
		if x >= s.xMin and x <= s.xMax and z >= s.zMin and z <= s.zMax then
			local dx, dz = x - s.x, z - s.z
			local along, side = dx * s.ux + dz * s.uz, math.abs(dx * s.uz - dz * s.ux)
			local knots = s.knots
			if side <= s.half and along >= -EDGE and along <= knots[#knots].along + EDGE then
				local k = 2
				while k < #knots and along > knots[k].along do
					k += 1
				end
				local a, b = knots[k - 1], knots[k]
				return a.y + (b.y - a.y) * math.clamp((along - a.along) / (b.along - a.along), 0, 1)
			end
		end
	end
	return nil
end

return table.freeze(Treads)
