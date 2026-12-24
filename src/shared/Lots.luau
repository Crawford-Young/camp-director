--!strict
-- Which sites are bought and what an unbought one shows. A camp starts as its fixed camp (roads, paths, bridges,
-- the green, the office, the washhouse) plus empty lots: every activity site (Sites.ACTIVITIES: the fields, courts and
-- the waterfront's four included), every lodge and small cabin (Sites.CABINS). A lot is a low outline just inside the
-- building's pad and a for-sale sign standing off the trail: beside a walk-in's door approach point near the lot's
-- level, outside an open-air site's pad where that comes nearest its stop on the trails, or on the shore by a water
-- site's gangway or stair foot (Waterfront.landing), else the dry shore nearest its pad. A water lot draws no outline
-- (`outline` false): its pad lies in the lake.

local Boundary = require("./Boundary")
local Format = require("./Format")
local Heightmap = require("./Heightmap")
local Paths = require("./Paths")
local Routes = require("./Routes")
local Scale = require("./Scale")
local Sites = require("./Sites")
local Waterfront = require("./Waterfront")

export type Lot = {
	id: string,
	x: number,
	z: number,
	y: number,
	hx: number, -- the pad's half extents along x and z; its outline is drawn just inside
	hz: number,
	outline: boolean, -- whether the outline is drawn: false for a water lot, whose pad lies in the lake
	sign: Sites.Point,
	text: string,
}

local Lots = {}

-- A walk-in's sign stands on the SIGN_STEP grid round its door approach point, at most SIGN_REACH steps each way.
local SIGN_STEP = 0.5
local SIGN_REACH = 20
-- How far a walk-in's sign may stand above or below its lot, and what a stud beyond that costs in studs of distance.
local SIGN_LEVEL, SIGN_CLIMB = 2, 2
local SIGN_OUT = 2 -- an open-air site's sign, this far outside its outline
local SIGN_ROOM = 5 -- an open-air site's sign stands this far off every other site's pad, not squeezed between two
-- What a stud from the camp's middle costs an open-air site's sign: enough to pick between ends about as near its stop.
local SIGN_FAR = 0.05
local SIGN_CLEAR = 1 -- a sign stands at least this far past every built trail's edge
local SHORE_REACH = 120 -- a swim-up water site's sign, at most this far from its pad

local byId: { [string]: Sites.Site } = {}
local dataset: { Sites.Site } = {}
for _, site in Sites.all() do
	byId[site.id] = site
	if site.w > 0 then
		table.insert(dataset, site)
	end
end

local isLot: { [string]: boolean } = {}
for _, group in { Sites.ACTIVITIES, Sites.CABINS } :: { { [any]: Sites.Point } } do
	for _, p in group do
		for _, site in dataset do
			if site.x == p.x and site.z == p.z then
				isLot[site.id] = true
			end
		end
	end
end

local purchasable: { string } = {}
for _, site in dataset do
	if isLot[site.id] then
		table.insert(purchasable, site.id)
	end
end
Lots.PURCHASABLE = table.freeze(purchasable)

local approaches: { [string]: Paths.Door } = {}
for _, door in Paths.DOORS do
	approaches[door.id] = door
end

local signs: { [string]: Sites.Point } = {}

function Lots.isLot(id: string): boolean
	return isLot[id] == true
end

-- How far (x, z) stands past the nearest built trail's edge.
local function clearance(x: number, z: number): number
	local best = math.huge
	for _, s in Paths.BUILT do
		best = math.min(best, Paths.pointToSegment(x, z, s.a, s.b) - s.width / 2)
	end
	return best
end

-- Whether (x, z) lies within `room` of a site's pad, `but` left out.
local function onSite(x: number, z: number, room: number, but: string?): boolean
	for _, site in dataset do
		local hx, hz = Sites.halves(site)
		if site.id ~= but and math.abs(x - site.x) < hx + room and math.abs(z - site.z) < hz + room then
			return true
		end
	end
	return false
end

local function standable(x: number, z: number): boolean
	if Heightmap.water(x, z) ~= nil or not Boundary.inside(x, z) or onSite(x, z, 0) then
		return false
	end
	-- Off every waterfront piece, bought or not: nothing stands where one will be built.
	for _, q in Waterfront.PARTS do
		local dx = math.max(math.abs(x - q.cx) - q.sx / 2, 0)
		local dz = math.max(math.abs(z - q.cz) - q.sz / 2, 0)
		if dx * dx + dz * dz < SIGN_CLEAR * SIGN_CLEAR then
			return false
		end
	end
	return clearance(x, z) >= SIGN_CLEAR
end

-- Where `site`'s for-sale sign stands: of the spots tried, the standable one with the lowest score, the first on a tie.
local function signOf(site: Sites.Site, hx: number, hz: number): Sites.Point
	local best: Sites.Point? = nil
	local lowest = math.huge
	local function try(x: number, z: number, score: number)
		if score < lowest and standable(x, z) then
			best, lowest = { x = x, z = z }, score
		end
	end
	-- The spots on a `step` grid round (ax, az), `reach` steps each way, scored by distance plus `extra`: ring by ring
	-- outward, stopping at the first ring too far to beat the best so far.
	local function around(ax: number, az: number, step: number, reach: number, extra: ((number, number) -> number)?)
		for ring = 0, reach do
			if ring * step >= lowest then
				return
			end
			for i = -ring, ring do
				for k = -ring, ring, if math.abs(i) == ring then 1 else 2 * ring do
					local x, z = ax + i * step, az + k * step
					local distance = step * math.sqrt(i * i + k * k)
					if distance < lowest then
						try(x, z, distance + if extra then extra(x, z) else 0)
					end
				end
			end
		end
	end
	local door = approaches[site.id]
	local landing = Waterfront.landing(site.id)
	if site.water and not landing then
		-- Reached only by swimming: the dry shore point nearest the pad.
		around(site.x, site.z, 1, SHORE_REACH)
	elseif landing then
		-- Beside the land end of a water site's gangway or stair.
		around(landing.x, landing.z, SIGN_STEP, SIGN_REACH)
	elseif door then
		-- Beside the approach point (the stub runs out of the door through it), near its lot's level, not down the slope
		-- beside a terrace.
		around(door.approach.x, door.approach.z, SIGN_STEP, SIGN_REACH, function(x: number, z: number): number
			return math.max(math.abs(Heightmap.height(x, z) - site.y) - SIGN_LEVEL, 0) * SIGN_CLIMB
		end)
	else
		-- Just outside the outline, where that comes nearest the site's own stop on the trails. Where a trail runs right
		-- through (the basketball pavilion), both ends are about as near: the one nearer the camp's middle, where buyers
		-- come from.
		local stop = Routes.stop(site.id)
		local ox, oz = hx + SIGN_OUT, hz + SIGN_OUT
		local function edge(x: number, z: number)
			if onSite(x, z, SIGN_ROOM, site.id) then
				return
			end
			try(x, z, math.sqrt((x - stop.x) ^ 2 + (z - stop.z) ^ 2) + SIGN_FAR * math.sqrt(x * x + z * z))
		end
		for side = -1, 1, 2 do
			for x = site.x - ox, site.x + ox, SIGN_STEP do
				edge(x, site.z + side * oz)
			end
			for z = site.z - oz, site.z + oz, SIGN_STEP do
				edge(site.x + side * ox, z)
			end
		end
	end
	return table.freeze(assert(best, `{site.id}'s for-sale sign has nowhere to stand`))
end

-- What an unbought site shows. `price` is what buying it costs now, nil when the game sells it no way yet.
function Lots.lot(id: string, price: number?): Lot
	assert(isLot[id], `{id} is not a lot`)
	local site = byId[id]
	local hx, hz = Sites.halves(site)
	if string.match(id, "^lodge_") then
		hx, hz = Scale.LODGE_PAD.width / 2, Scale.LODGE_PAD.depth / 2
	elseif string.match(id, "^cabin_") then
		hx, hz = Scale.SMALL_CABIN_PAD.width / 2, Scale.SMALL_CABIN_PAD.depth / 2
	end
	-- The sign's search is the costly part and never changes: worked out once per site.
	local sign = signs[id]
	if not sign then
		sign = signOf(site, hx, hz)
		signs[id] = sign
	end
	local text = `{site.name}\nFor sale`
	if price then
		text ..= ` {Format.cash(price)}`
	end
	return table.freeze({
		id = id,
		x = site.x,
		z = site.z,
		y = site.y,
		hx = hx,
		hz = hz,
		outline = not site.water,
		sign = sign,
		text = text,
	})
end

return table.freeze(Lots)
