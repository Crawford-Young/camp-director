--!strict
-- Pure launch physics and bounce deformation math for player-interactive Kettle Lake Water Blob gameplay
-- (refs #9). All blob coordinates derive directly from Shared.Waterfront and Shared.Heightmap so Lune tests
-- trajectories against the exact lake bed and Waterfront structures without Roblox services.

local Heightmap = require("./Heightmap")
local Waterfront = require("./Waterfront")

export type Zone = "jump" | "launch" | "middle"
export type Velocity = { vx: number, vy: number, vz: number }
-- A root's height at a time.
export type Seen = { at: number, y: number }
export type Bounds = {
	cx: number,
	cy: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	top: number,
	xMin: number,
	xMax: number,
	zMin: number,
	zMax: number,
}

local BlobPhysics = {}

BlobPhysics.GRAVITY = 196.2
-- Studs a player has to have come down onto the blob: more than a jump on the spot rises (7.2), less than the step off
-- the LaunchPlatform (10.5).
BlobPhysics.MIN_DROP = 9
BlobPhysics.FALL_SECONDS = 0.5 -- a fall off the platform takes 0.33, off the top of a jump there 0.42
BlobPhysics.STAND = 3 -- a standing character's root over its feet
BlobPhysics.WADE = 2.5 -- a root this far over the water, or less, has its feet in it
BlobPhysics.TOUCH = 5 -- a root this far or less over the top has landed (or is about to)
-- Impact speeds the launch power runs between, 0 to 1. Stepping off the LaunchPlatform is about 64.
BlobPhysics.MIN_IMPACT_SPEED = 22
BlobPhysics.MAX_IMPACT_SPEED = 78
BlobPhysics.SOLO_POWER = 0.72 -- power used when a solo player triggers the Launch! ProximityPrompt
BlobPhysics.COOLDOWN = 1.35
BlobPhysics.ANIM_DURATION = 1.2
BlobPhysics.MAX_LAUNCH_SPEED = 160 -- client sanity clamp on RemoteEvent vectors

local blobPart: Waterfront.Part? = nil
for _, q in Waterfront.partsOf("water_blob") do
	if q.name == "Blob" then
		blobPart = q
		break
	end
end
assert(blobPart, "BlobPhysics: Waterfront has no Blob part")

local entryPoint: Waterfront.Entry? = nil
for _, e in Waterfront.ENTRIES do
	if e.name == "blob launch" then
		entryPoint = e
		break
	end
end
assert(entryPoint, "BlobPhysics: Waterfront.ENTRIES has no 'blob launch'")

local bp = blobPart :: Waterfront.Part
local ep = entryPoint :: Waterfront.Entry

local blob: Bounds = table.freeze({
	cx = bp.cx,
	cy = bp.cy,
	cz = bp.cz,
	sx = bp.sx,
	sy = bp.sy,
	sz = bp.sz,
	top = bp.cy + bp.sy / 2,
	xMin = bp.cx - bp.sx / 2,
	xMax = bp.cx + bp.sx / 2,
	zMin = bp.cz - bp.sz / 2,
	zMax = bp.cz + bp.sz / 2,
})

BlobPhysics.BLOB = blob

-- The end under the LaunchPlatform, as far out as the fastest walker's running jump lands (18; z in [-53, -34]), and
-- the 14 of the far end (z in [-78, -64]).
BlobPhysics.JUMP_Z_MIN = blob.zMax - 19
BlobPhysics.LAUNCH_Z_MAX = blob.zMin + 14

BlobPhysics.JUMP_ANCHOR = table.freeze({
	x = blob.cx,
	y = blob.top,
	z = blob.zMax - 8,
})
BlobPhysics.LAUNCH_ANCHOR = table.freeze({
	x = blob.cx,
	y = blob.top,
	z = (blob.zMin + BlobPhysics.LAUNCH_Z_MAX) / 2,
})

-- Which zone of the blob a character whose root is at (x, y, z) is on or just over, or nil when off the blob. Under its
-- top is off it: that is a swimmer alongside. So is past its sides: that is someone on the swim deck against it.
function BlobPhysics.zone(x: number, y: number, z: number): Zone?
	if
		math.abs(x - blob.cx) > blob.sx / 2
		or z < blob.zMin - 1.0
		or z > blob.zMax + 1.0
		or y < blob.top
		or y > blob.top + 8.0
	then
		return nil
	end
	if z >= BlobPhysics.JUMP_Z_MIN then
		return "jump"
	elseif z <= BlobPhysics.LAUNCH_Z_MAX then
		return "launch"
	end
	return "middle"
end

-- Follows one player's fall: `seen` is their root's recent heights, kept between calls, and (x, y, z) where it is at
-- `now`. On the step they come down in the jump zone from MIN_DROP or more, returns the speed they hit it at. Heights
-- and not speeds, because a standing player's speed is 0 and the server sees a falling one's only now and then: the top
-- of a fall is where they are slowest. Only FALL_SECONDS back, so walking down the tower's stairs to the
-- landing isn't a fall; leaping onto the blob from partway up them can be.
function BlobPhysics.fall(seen: { Seen }, now: number, x: number, y: number, z: number): number?
	local zone = BlobPhysics.zone(x, y, z)
	if y >= blob.top and (zone == nil or y > blob.top + BlobPhysics.TOUCH) then
		while seen[1] and now - seen[1].at > BlobPhysics.FALL_SECONDS do
			table.remove(seen, 1)
		end
		table.insert(seen, { at = now, y = y })
		return nil
	end
	-- On the blob, or in the water beside it.
	local peak = y
	for _, s in seen do
		if now - s.at <= BlobPhysics.FALL_SECONDS then
			peak = math.max(peak, s.y)
		end
	end
	table.clear(seen)
	local drop = peak - (blob.top + BlobPhysics.STAND)
	if zone == "jump" and drop >= BlobPhysics.MIN_DROP then
		return math.sqrt(2 * BlobPhysics.GRAVITY * drop)
	end
	return nil
end

-- Normalised impact strength in [0, 1]; 0 below MIN_IMPACT_SPEED.
function BlobPhysics.power(fallSpeed: number): number
	return math.clamp(
		(fallSpeed - BlobPhysics.MIN_IMPACT_SPEED) / (BlobPhysics.MAX_IMPACT_SPEED - BlobPhysics.MIN_IMPACT_SPEED),
		0,
		1
	)
end

-- Ballistic launch velocity and total airtime for a rider launched off the south end toward Kettle Lake deep water.
function BlobPhysics.launchVelocity(
	riderX: number,
	riderY: number,
	riderZ: number,
	power: number,
	gravity: number?
): (Velocity, number)
	local g = gravity or BlobPhysics.GRAVITY
	local p = math.clamp(power, 0, 1)
	local apexRise = 18 + 20 * p -- 18..38 studs above the rider's launch height
	local targetX = blob.cx + math.clamp((riderX - blob.cx) * 0.35, -3.5, 3.5)
	-- Spread landing along [-83, -89]: strictly past blob (-78) and well clear of waterslide chute (-101).
	local targetZ = ep.z - (p - 0.5) * 6.0
	local vy = math.sqrt(2 * g * apexRise)
	local tUp = vy / g
	local tDown = math.sqrt(2 * math.max(0.1, (riderY + apexRise) - Heightmap.LAKE_WATER_Y) / g)
	local airtime = tUp + tDown
	return {
		vx = (targetX - riderX) / airtime,
		vy = vy,
		vz = (targetZ - riderZ) / airtime,
	}, airtime
end

-- Whether a launched rider whose root is at (x, y, z) has come down in water, up to their knees or deeper. Someone on
-- a deck, on the blob or on low dry ground has not.
function BlobPhysics.inWater(x: number, y: number, z: number): boolean
	local water = Heightmap.water(x, z)
	return water ~= nil and y <= water + BlobPhysics.WADE
end

-- Upward rebound velocity for the player who jumped onto the north impact zone.
function BlobPhysics.jumperBounce(fallSpeed: number): number
	return math.min(fallSpeed * 0.42, 42)
end

function BlobPhysics.canTrigger(lastTime: number, now: number): boolean
	return (now - lastTime) >= BlobPhysics.COOLDOWN - 1e-9
end

-- Damped spring squash-and-stretch (scaleY, pitchRad) at elapsed time `t` seconds after impact.
function BlobPhysics.deformation(t: number, power: number): (number, number)
	if t < 0 or t >= BlobPhysics.ANIM_DURATION then
		return 1, 0
	end
	local p = math.clamp(power, 0, 1)
	local env = math.exp(-4.5 * t) * (0.45 + 0.55 * p)
	local scaleY = 1 - 0.34 * env * math.sin(math.pi * 2.2 * t + 0.35)
	local pitchRad = math.rad(9) * env * math.sin(math.pi * 2.2 * t)
	return scaleY, pitchRad
end

return table.freeze(BlobPhysics)
