--!strict
-- A camper's trip on a water toy (camp-director#9): the way out to it, and its turns there. A turn is one timed run
-- from the rider's waiting spot up to the launch, through the toy's ToyMotion and back out of the water to that spot.
-- The high dive and the blob stand in open water and the creek's mouth cuts the slide's tower off from the trails, so
-- the way to each is a lane: a swim from the nearest shore a camper can walk to. It starts from shore, not from the
-- swim dock, which is a lot of its own and may not be built. Pure.

local Heightmap = require("./Heightmap")
local Scale = require("./Scale")
local ToyMotion = require("./ToyMotion")
local Waterfront = require("./Waterfront")

export type Point = { x: number, z: number }
type Point3 = Waterfront.Point3
-- Where the rider is: walking (stairs, decks, shore), swimming, or carried by the toy.
export type On = "foot" | "water" | "toy"
-- A straight stretch of a turn and its seconds. `surface`: its height is the water's or the ground's (surface below),
-- not the line's. `on` is "toy" for a stretch in the air, else worked out from where the rider is.
type Leg = { a: Point3, b: Point3, seconds: number, surface: boolean, on: On? }
-- Seconds from the start of a turn: at the foot of the climb, onto the toy, launched, in the water, back at its spot.
export type Turn = {
	motion: ToyMotion.Motion,
	up: { Leg },
	back: { Leg },
	foot: number,
	board: number,
	launch: number,
	splash: number,
	seconds: number,
}

local ToyTrip = {}

local TREAD = Scale.STEP_TREAD
local config = ToyMotion.DEFAULT
local EPS = 1e-6
local LANE_HALF = 1.5 -- studs off a lane's line that still count as on it
local DOCK_LANE_X = -104.5 -- down the dock's outer arm, clear of the low dive's step
local DOCK_ARM_X = -97 -- the outer arm's inner edge
local DIVE_GATE_Z = -69.5 -- where the high dive's landings open onto its platforms
local LEG_ASIDE = 1.65 -- off a board's middle, where a tower leg stands in the second board's opening
local BOARD = 10 -- studs a board reaches out, with a step before it
local BLOB_EDGE_Z = -34 -- the launch platform's edge over the blob
-- The drop from there onto the blob: studs out, and the straight stretches its fall is drawn in.
local HOP, HOP_LEGS = 3.5, 6

local function dist(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

-- Shore, across the water, then the foot of the site's ladder and its deck (the slide: the creek mouth's far bank and
-- round to the stair's foot landing). The lake lane keeps south of the dock's arms and north of its raft.
local SHORE = { x = -42, z = -94 } -- in line with the trail by the dock's gangway, clear of the gangway
local LANES: { [string]: { Point } } = {
	high_dive = { SHORE, { x = -170, z = -94 }, { x = -170, z = -74.5 }, { x = -170, z = -70 } },
	water_blob = { SHORE, { x = -140, z = -94 }, { x = -140, z = -75.5 }, { x = -140, z = -71.5 } },
	waterslide = {
		{ x = -49, z = -116 },
		{ x = -72, z = -125 },
		{ x = -76, z = -130 },
		{ x = -82, z = -150 },
		{ x = -87, z = -154 },
	},
}
for _, lane in LANES do
	table.freeze(lane)
end

-- From each toy's splash back to its deck or landing.
local OUT: { [string]: { Point } } = {
	waterfront_dock = { { x = -94.5, z = -66 }, { x = -98, z = -66 } },
	high_dive = { { x = -160, z = -76 }, LANES.high_dive[3], LANES.high_dive[4] },
	water_blob = { { x = -139, z = -82 }, LANES.water_blob[3], LANES.water_blob[4] },
	waterslide = { LANES.waterslide[3], LANES.waterslide[4], LANES.waterslide[5] },
}

-- The points a camper goes through from shore to the site's waiting deck; empty for a site it walks to.
function ToyTrip.lane(site: string): { Point }
	return LANES[site] or {}
end

-- A camper's feet at (x, z) off every deck: `dip` under the surface, on the bottom where that is nearer, on dry ground.
local function surface(x: number, z: number): number
	local ground, water = Heightmap.height(x, z), Heightmap.water(x, z)
	return if water then math.max(water - config.dip, ground) else ground
end

-- The leg of the lane nearest (x, z), by the index of its far end, and how far off it is.
local function nearest(lane: { Point }, x: number, z: number): (number, number)
	local leg, off = 0, math.huge
	for i = 2, #lane do
		local a, b = lane[i - 1], lane[i]
		local dx, dz = b.x - a.x, b.z - a.z
		local t = math.clamp(((x - a.x) * dx + (z - a.z) * dz) / (dx * dx + dz * dz), 0, 1)
		local d = dist(x, z, a.x + dx * t, a.z + dz * t)
		if d < off - EPS then
			leg, off = i, d
		end
	end
	return leg, off
end

local function onDeck(site: string, x: number, z: number): boolean
	for _, q in Waterfront.PARTS do
		if q.site == site and q.deck and math.abs(x - q.cx) <= q.sx / 2 and math.abs(z - q.cz) <= q.sz / 2 then
			return true
		end
	end
	return false
end

-- A camper's feet at (x, z) on the site's lane; nil off it. The site's decks are Spots.floor's.
function ToyTrip.height(site: string, x: number, z: number): number?
	local _, off = nearest(ToyTrip.lane(site), x, z)
	return if off <= LANE_HALF then surface(x, z) else nil
end

-- Whether (x, z) is on the way out to a toy, not yet on its deck.
function ToyTrip.onLane(x: number, z: number): boolean
	for site in LANES do
		if ToyTrip.height(site, x, z) and not onDeck(site, x, z) then
			return true
		end
	end
	return false
end

-- The points back to shore from (x, z) on the site's lane or deck.
function ToyTrip.wayBack(site: string, x: number, z: number): { Point }
	local lane = ToyTrip.lane(site)
	local out = {}
	for i = if onDeck(site, x, z) then #lane else nearest(lane, x, z) - 1, 1, -1 do
		table.insert(out, lane[i])
	end
	return out
end

-- Whether a camper standing at x on the site's deck waits for a turn: everyone at a toy, and those on the arm of the
-- swim dock that has the low dive.
function ToyTrip.queues(site: string, x: number): boolean
	return LANES[site] ~= nil or (site == "waterfront_dock" and x <= DOCK_ARM_X)
end

-- The turn on the site's `ride`-th motion (ToyMotion.BY_SITE) of a rider waiting at `spot`, moving at `speed` studs
-- per second on foot and in the water.
function ToyTrip.turn(site: string, spot: { x: number, y: number?, z: number }, ride: number, speed: number): Turn
	local motion = ToyMotion.BY_SITE[site][ride]
	local start = ToyMotion.position(config, motion, 0)
	local home = { x = spot.x, y = spot.y or surface(spot.x, spot.z), z = spot.z }
	local at: Point3 = home
	local clock = 0
	local legs: { Leg } = {}
	local function go(x: number, y: number, z: number, onSurface: boolean?)
		local b = { x = x, y = y, z = z }
		local seconds = math.max(dist(at.x, at.z, x, z), math.abs(y - at.y)) / speed
		if seconds > 0 then
			table.insert(legs, { a = at, b = b, seconds = seconds, surface = onSurface == true })
		end
		at = b
		clock += seconds
	end

	-- On the high dive's deck a rider walks to and from the open south end, never under the stairs' low landings.
	local aisle = math.min(home.x, start.x - BOARD - 4)
	if site == "high_dive" then
		go(aisle, home.y, DIVE_GATE_Z)
	end
	local foot = nil
	for _, f in Waterfront.FLIGHTS do
		local top = f.y0 + f.steps * f.rise
		-- A blob's rider climbs over it, to drop onto it.
		if f.site == site and (motion.kind == "blob" or top <= start.y + EPS) then
			-- Over the steps' edges: from a tread before the first to the last, never inside one.
			go(f.x - f.dx * TREAD, f.y0, f.z - f.dz * TREAD)
			foot = foot or clock
			go(f.x + f.dx * (f.steps - 1) * TREAD, top, f.z + f.dz * (f.steps - 1) * TREAD)
		end
	end
	if site == "waterfront_dock" then
		go(DOCK_LANE_X, home.y, home.z)
		go(DOCK_LANE_X, home.y, start.z)
		foot = clock
		go(start.x - 13, start.y - 0.5, start.z) -- onto its step
		go(start.x - BOARD, start.y, start.z)
	elseif site == "high_dive" then
		local mid = start.x - BOARD - 4 -- up the middle of the platform behind the boards
		go(at.x, at.y, DIVE_GATE_Z)
		go(mid, at.y, DIVE_GATE_Z)
		go(mid, at.y, start.z - LEG_ASIDE)
		go(start.x - BOARD, start.y, start.z - LEG_ASIDE)
	elseif motion.kind == "blob" then
		go(at.x, at.y, BLOB_EDGE_Z + 3)
		go(start.x, at.y, BLOB_EDGE_Z + 3)
		go(start.x, at.y, BLOB_EDGE_Z)
	end
	local board = clock
	if site == "high_dive" then
		go(start.x - BOARD + 3, start.y, start.z - LEG_ASIDE)
	end
	if motion.kind == "blob" then
		local top = at.y
		local seconds = math.sqrt(2 * (top - start.y) / config.gravity)
		for k = 1, HOP_LEGS do
			local u = k / HOP_LEGS
			local b = { x = start.x, y = top - (top - start.y) * u * u, z = BLOB_EDGE_Z - HOP * u }
			table.insert(legs, { a = at, b = b, seconds = seconds / HOP_LEGS, surface = false, on = "toy" })
			at = b
		end
		clock += seconds
	end
	go(start.x, start.y, start.z)

	local launch = clock
	local splash = launch + ToyMotion.duration(config, motion)
	local up = legs
	legs, clock = {}, splash
	at = ToyMotion.position(config, motion, splash - launch)
	local out = OUT[site]
	for i = 1, #out - 1 do
		go(out[i].x, surface(out[i].x, out[i].z), out[i].z, true)
	end
	go(at.x, home.y, at.z) -- up the ladder
	go(out[#out].x, home.y, out[#out].z)
	if site == "high_dive" then
		go(aisle, home.y, DIVE_GATE_Z)
	elseif site == "waterfront_dock" then
		go(DOCK_LANE_X, home.y, at.z)
		go(DOCK_LANE_X, home.y, home.z)
	end
	go(home.x, home.y, home.z)
	return {
		motion = motion,
		up = up,
		back = legs,
		foot = foot :: number,
		board = board,
		launch = launch,
		splash = splash,
		seconds = clock,
	}
end

-- Where the rider's feet are `t` seconds into the turn, held to its end, and what carries it.
function ToyTrip.at(turn: Turn, t: number): (Point3, On)
	t = math.clamp(t, 0, turn.seconds)
	local legs = turn.up
	if t >= turn.splash then
		legs, t = turn.back, t - turn.splash
	elseif t >= turn.launch then
		return ToyMotion.position(config, turn.motion, t - turn.launch), "toy"
	end
	for i, leg in legs do
		if t < leg.seconds or i == #legs then
			local u = math.min(t / leg.seconds, 1)
			local a, b = leg.a, leg.b
			local x, z = a.x + (b.x - a.x) * u, a.z + (b.z - a.z) * u
			local y = if leg.surface then surface(x, z) else a.y + (b.y - a.y) * u
			return { x = x, y = y, z = z },
				leg.on or (if y < (Heightmap.water(x, z) or -math.huge) then "water" else "foot")
		end
		t -= leg.seconds
	end
	error("a turn has legs")
end

-- Seconds after a turn sets off that the next rider may stand at the foot of the same climb: a toy's whole use, from
-- stepping onto it to the splash, later. Riders climb at one speed, so they stay that far apart all the way up and the
-- toy is clear when the next one gets to it.
function ToyTrip.clears(turn: Turn): number
	return turn.foot + turn.splash - turn.board
end

return table.freeze(ToyTrip)
