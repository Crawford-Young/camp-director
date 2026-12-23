--!strict
-- Which sites are bought and what an unbought one shows. A camp starts as its fixed camp (roads, paths, bridges,
-- the green, the office, the washhouse) plus empty lots: every activity site (Sites.ACTIVITIES: the fields, courts and
-- the waterfront's four included), every lodge and small cabin (Sites.CABINS). A lot is a low outline of the building's
-- pad and a for-sale sign standing off the trail: beside a walk-in's door approach point near the lot's level, outside
-- an open-air site's outline at the corner nearest its stop on the trails, or on the shore by a water site's gangway or
-- stair foot (Waterfront.landing), else the dry shore nearest its pad. A water lot draws no outline (`outline` false):
-- its pad lies in the lake.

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
	hx: number, -- the outline's half extents along x and z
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
local SIGN_OUT = 2 -- an open-air site's sign, this far outside its outline's corner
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

local function standable(x: number, z: number): boolean
	if Heightmap.water(x, z) ~= nil or not Boundary.inside(x, z) then
		return false
	end
	for _, site in dataset do
		local hx, hz = Sites.halves(site)
		if math.abs(x - site.x) < hx and math.abs(z - site.z) < hz then
			return false
		end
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

-- The standable candidate with the lowest score, the first listed on a tie (candidates and scores in step): tried in
-- score order, so a wide search stops at the first standable one.
local function pickSign(id: string, candidates: { Sites.Point }, scores: { number }): Sites.Point
	local order: { number } = {}
	for i in candidates do
		table.insert(order, i)
	end
	table.sort(order, function(a: number, b: number): boolean
		if scores[a] ~= scores[b] then
			return scores[a] < scores[b]
		end
		return a < b
	end)
	for _, i in order do
		local c = candidates[i]
		if standable(c.x, c.z) then
			return table.freeze({ x = c.x, z = c.z })
		end
	end
	error(`{id}'s for-sale sign has nowhere to stand`)
end

local function signOf(site: Sites.Site, hx: number, hz: number): Sites.Point
	local candidates: { Sites.Point }, scores: { number } = {}, {}
	local door = approaches[site.id]
	local landing = Waterfront.landing(site.id)
	if site.water and not landing then
		-- Reached only by swimming: the dry shore point nearest the pad, on a 1-stud grid.
		for i = -SHORE_REACH, SHORE_REACH do
			for k = -SHORE_REACH, SHORE_REACH do
				table.insert(candidates, { x = site.x + i, z = site.z + k })
				table.insert(scores, math.sqrt(i * i + k * k))
			end
		end
	elseif door or landing then
		-- The spot nearest the approach point (the stub runs out of the door through it), or the land end of a water
		-- site's gangway or stair, that is off every trail; a walk-in's near its lot's level, not down the slope beside a
		-- terrace.
		local a = if door then door.approach else landing :: Sites.Point
		for i = -SIGN_REACH, SIGN_REACH do
			for k = -SIGN_REACH, SIGN_REACH do
				local dx, dz = i * SIGN_STEP, k * SIGN_STEP
				table.insert(candidates, { x = a.x + dx, z = a.z + dz })
				local off = if door then math.abs(Heightmap.height(a.x + dx, a.z + dz) - site.y) else 0
				table.insert(scores, math.sqrt(dx * dx + dz * dz) + math.max(off - SIGN_LEVEL, 0) * SIGN_CLIMB)
			end
		end
	else
		-- Just outside a corner of the outline, the corner nearest the site's own stop on the trails.
		local stop = Routes.stop(site.id)
		for _, cx in { -1, 1 } do
			for _, cz in { -1, 1 } do
				local c = { x = site.x + cx * (hx + SIGN_OUT), z = site.z + cz * (hz + SIGN_OUT) }
				table.insert(candidates, c)
				table.insert(scores, math.sqrt((c.x - stop.x) ^ 2 + (c.z - stop.z) ^ 2))
			end
		end
	end
	return pickSign(site.id, candidates, scores)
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
