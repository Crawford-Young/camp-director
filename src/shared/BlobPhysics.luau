--!strict
-- Pure launch physics and bounce deformation math for player-interactive Kettle Lake Water Blob gameplay
-- (refs #9). All blob coordinates derive directly from Shared.Waterfront and Shared.Heightmap so Lune tests
-- trajectories against the exact lake bed and Waterfront structures without Roblox services.

local Heightmap = require("./Heightmap")
local Waterfront = require("./Waterfront")

export type Zone = "jump" | "launch" | "middle"
export type Velocity = { vx: number, vy: number, vz: number }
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
BlobPhysics.MIN_IMPACT_SPEED = 22 -- walking/hopping won't fire; jumping off LaunchPlatform (~64 studs/s) triggers hard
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
BlobPhysics.ENTRY = table.freeze({ x = ep.x, z = ep.z })

-- North 16x16 impact pad under LaunchPlatform (z in [-50, -34]) and south 16x14 launch tip (z in [-78, -64]).
BlobPhysics.JUMP_Z_MIN = blob.zMax - 16
BlobPhysics.LAUNCH_Z_MAX = blob.zMin + 14

BlobPhysics.JUMP_ANCHOR = table.freeze({
	x = blob.cx,
	y = blob.top,
	z = (BlobPhysics.JUMP_Z_MIN + blob.zMax) / 2,
})
BlobPhysics.LAUNCH_ANCHOR = table.freeze({
	x = blob.cx,
	y = blob.top,
	z = (blob.zMin + BlobPhysics.LAUNCH_Z_MAX) / 2,
})

-- Which zone of the blob (x, y, z) sits inside, or nil when off the blob.
function BlobPhysics.zone(x: number, y: number, z: number): Zone?
	if
		math.abs(x - blob.cx) > blob.sx / 2 + 1.0
		or z < blob.zMin - 1.0
		or z > blob.zMax + 1.0
		or y < blob.top - 3.5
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

function BlobPhysics.triggers(fallSpeed: number): boolean
	return fallSpeed >= BlobPhysics.MIN_IMPACT_SPEED
end

-- Normalised impact strength in [0, 1]; 0 below MIN_IMPACT_SPEED.
function BlobPhysics.power(fallSpeed: number): number
	if fallSpeed < BlobPhysics.MIN_IMPACT_SPEED then
		return 0
	end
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

-- Upward rebound velocity for the player who jumped onto the north impact zone.
function BlobPhysics.jumperBounce(fallSpeed: number): number
	return math.clamp(fallSpeed * 0.42, 24, 42)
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
