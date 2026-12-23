--!strict
local BlobPhysics = require("../src/shared/BlobPhysics")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Speed = require("../src/shared/Speed")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

describe("BlobPhysics zones", function()
	local blob = BlobPhysics.BLOB

	it("classifies jump, launch, middle and off-blob positions accurately", function()
		expect(BlobPhysics.zone(BlobPhysics.JUMP_ANCHOR.x, BlobPhysics.JUMP_ANCHOR.y, BlobPhysics.JUMP_ANCHOR.z)).toBe(
			"jump"
		)
		expect(BlobPhysics.zone(BlobPhysics.LAUNCH_ANCHOR.x, BlobPhysics.LAUNCH_ANCHOR.y, BlobPhysics.LAUNCH_ANCHOR.z)).toBe(
			"launch"
		)
		expect(BlobPhysics.zone(blob.cx, blob.top, blob.cz)).toBe("middle")
		-- Off the sides, ends, underwater, or high overhead.
		expect(BlobPhysics.zone(blob.xMax + 3, blob.top, blob.cz)).toBe(nil)
		expect(BlobPhysics.zone(blob.cx, blob.top, blob.zMin - 3)).toBe(nil)
		expect(BlobPhysics.zone(blob.cx, blob.top - 0.1, blob.cz)).toBe(nil) -- a swimmer alongside
		expect(BlobPhysics.zone(blob.cx, blob.top + 10, blob.cz)).toBe(nil)
	end)

	it("places the jump anchor directly below/beside the LaunchPlatform north edge", function()
		local plat: Waterfront.Part? = nil
		for _, q in Waterfront.partsOf("water_blob") do
			if q.name == "LaunchPlatform" then
				plat = q
				break
			end
		end
		expect(plat ~= nil).toBe(true)
		local p = plat :: Waterfront.Part
		expect(math.abs(BlobPhysics.JUMP_ANCHOR.x - p.cx) <= p.sx / 2).toBe(true)
		local platNorthZ = p.cz - p.sz / 2
		expect(BlobPhysics.JUMP_ANCHOR.z < platNorthZ).toBe(true)
		expect(platNorthZ - BlobPhysics.JUMP_ANCHOR.z <= 12).toBe(true)
	end)
end)

describe("BlobPhysics impact, cooldown and bounce", function()
	it("scales tower drops strongly in [0, 1]", function()
		expect(BlobPhysics.power(12)).toBe(0)
		local towerPower = BlobPhysics.power(64)
		expect(towerPower > 0.6 and towerPower <= 1).toBe(true)
		expect(BlobPhysics.power(120)).toBe(1)
	end)

	it("gates rapid re-triggers with COOLDOWN and clamps jumper rebound bounce", function()
		expect(BlobPhysics.canTrigger(10, 10)).toBe(false)
		expect(BlobPhysics.canTrigger(10, 10 + BlobPhysics.COOLDOWN - 0.01)).toBe(false)
		expect(BlobPhysics.canTrigger(10, 10 + BlobPhysics.COOLDOWN)).toBe(true)

		for _, s in { 60, 64, 84, 120 } do
			local b = BlobPhysics.jumperBounce(s)
			expect(b >= 24 and b <= 42).toBe(true)
		end
	end)
end)

describe("BlobPhysics.fall", function()
	local top, jump, launch = BlobPhysics.BLOB.top, BlobPhysics.JUMP_ANCHOR, BlobPhysics.LAUNCH_ANCHOR
	local G, STAND = BlobPhysics.GRAVITY, BlobPhysics.STAND
	local PLATFORM, PLATFORM_EDGE = 0, 0 -- the LaunchPlatform's top, and its side over the blob
	for _, q in Waterfront.partsOf("water_blob") do
		if q.name == "LaunchPlatform" then
			PLATFORM, PLATFORM_EDGE = q.cy + q.sy / 2, q.cz - q.sz / 2
		end
	end

	-- Every hit as a root goes through `ys` over (x, z), one height every `every` s, then stands on the blob for 5 s.
	local function hits(ys: { number }, x: number, z: number, every: number): { number }
		local seen: { BlobPhysics.Seen }, found: { number }, now = {}, {}, 0
		local function see(y: number)
			local hit = BlobPhysics.fall(seen, now, x, y, z)
			if hit then
				table.insert(found, hit)
			end
			now += every
		end
		for _, y in ys do
			see(y)
		end
		for _ = 1, math.ceil(5 / every) do
			see(top + STAND)
		end
		return found
	end
	-- A root's heights from feet at `from`, jumping `rise` first, down to standing on the blob, seen every `every` s.
	local function drop(from: number, rise: number, every: number): { number }
		local ys, t, v = {}, 0, math.sqrt(2 * G * rise)
		while true do
			local y = from + STAND + v * t - G * t * t / 2
			if t > 0 and y <= top + STAND then
				return ys
			end
			table.insert(ys, y)
			t += every
		end
	end
	local FRAME = 1 / 60

	it("hits once for a step or a jump off the LaunchPlatform, however rarely the server sees it", function()
		for _, every in { 1 / 60, 1 / 20, 1 / 10 } do
			for _, rise in { 0, 7.2 } do
				local found = hits(drop(PLATFORM, rise, every), jump.x, jump.z, every)
				expect(#found).toBe(1)
				expect(found[1] > 63 and found[1] < 84).toBe(true)
			end
		end
		expect(math.abs(hits(drop(PLATFORM, 0, FRAME), jump.x, jump.z, FRAME)[1] - math.sqrt(2 * G * 10.5)) < 1e-6).toBe(
			true
		)
	end)

	it("hits for a running jump off the LaunchPlatform's edge, at every walking speed", function()
		for _, pace in { Speed.walkSpeed(Speed.DEFAULT, false, false), Speed.walkSpeed(Speed.DEFAULT, true, true) } do
			local seen: { BlobPhysics.Seen }, found = {}, 0
			local v, t = math.sqrt(2 * G * 7.2), 0
			while found == 0 and t < 1 do
				local y = math.max(PLATFORM + STAND + v * t - G * t * t / 2, top + STAND)
				found += if BlobPhysics.fall(seen, t, jump.x, y, PLATFORM_EDGE - pace * t) then 1 else 0
				t += FRAME
			end
			expect(found).toBe(1)
		end
	end)

	it("never hits for a jump on the spot, the rebound, or someone standing there", function()
		expect(hits({}, jump.x, jump.z, FRAME)).toEqual({})
		expect(hits(drop(top, 7.2, FRAME), jump.x, jump.z, FRAME)).toEqual({})
		local rebound = BlobPhysics.jumperBounce(BlobPhysics.MAX_IMPACT_SPEED) ^ 2 / (2 * G)
		expect(hits(drop(top, rebound, FRAME), jump.x, jump.z, FRAME)).toEqual({})
	end)

	it("never hits off the jump zone, and a landing or a dip in the lake uses the fall up", function()
		expect(hits(drop(PLATFORM, 7.2, FRAME), launch.x, launch.z, FRAME)).toEqual({})
		expect(hits(drop(PLATFORM, 7.2, FRAME), BlobPhysics.BLOB.xMax + 3, jump.z, FRAME)).toEqual({})
		-- Came down in the lake or on the middle of the blob, then climbed or walked into the jump zone.
		for _, at in { { y = top - 1, z = jump.z }, { y = top + STAND, z = BlobPhysics.BLOB.cz } } do
			local seen = { { at = 0, y = PLATFORM + 10 } }
			expect(BlobPhysics.fall(seen, 0.1, jump.x, at.y, at.z)).toBe(nil)
			expect(BlobPhysics.fall(seen, 0.2, jump.x, top + STAND, jump.z)).toBe(nil)
		end
	end)

	it("never hits for walking down the tower's stairs and stepping across from the landing", function()
		-- The highest step, landing or platform under z on the stairs.
		local function under(z: number): number
			local feet = 0
			for _, q in Waterfront.partsOf("water_blob") do
				local onWay = q.name == "Step" or q.name == "Landing" or q.name == "LaunchPlatform"
				if onWay and math.abs(z - q.cz) <= q.sz / 2 + 0.01 then
					feet = math.max(feet, q.cy + q.sy / 2)
				end
			end
			return feet
		end
		local speed = Speed.walkSpeed(Speed.DEFAULT, true, true)
		for _, pace in { 16, speed } do
			local ys, z = {}, PLATFORM_EDGE + 3
			while z > jump.z - 7 do
				table.insert(ys, under(z) + STAND)
				z -= pace * FRAME
			end
			local landing = under(z)
			expect(landing > top + 3 and landing < top + 5).toBe(true)
			for _, y in drop(landing, 0, FRAME) do
				table.insert(ys, y)
			end
			expect(hits(ys, jump.x, z, FRAME)).toEqual({})
		end
	end)
end)

describe("BlobPhysics trajectories", function()
	local blob = BlobPhysics.BLOB
	local solidOthers: { Waterfront.Part } = {}
	for _, q in Waterfront.PARTS do
		if q.solid and q.name ~= "Blob" then
			table.insert(solidOthers, q)
		end
	end

	-- The waterslide's chute, as points along its middle.
	local chute: { { x: number, y: number, z: number } } = {}
	for _, bar in Waterfront.CHUTE.bars do
		for k = 0, 10 do
			local f = k / 10
			table.insert(chute, {
				x = bar.a.x + (bar.b.x - bar.a.x) * f,
				y = bar.a.y + (bar.b.y - bar.a.y) * f,
				z = bar.a.z + (bar.b.z - bar.a.z) * f,
			})
		end
	end

	it("lands every launch position and power level cleanly in deep lake water, clear of all structures", function()
		local g = BlobPhysics.GRAVITY
		local W = Heightmap.LAKE_WATER_Y
		-- Out to the launch zone's edges.
		for _, dx in { -8, -5, 0, 5, 8 } do
			for _, dz in { -8, -4, 0, 4, 7 } do
				local rx = BlobPhysics.LAUNCH_ANCHOR.x + dx
				local ry = blob.top + 3 -- player HRP height standing on blob
				local rz = BlobPhysics.LAUNCH_ANCHOR.z + dz
				for _, power in { 0, 0.25, 0.5, BlobPhysics.SOLO_POWER, 1.0 } do
					local vel, airtime = BlobPhysics.launchVelocity(rx, ry, rz, power, g)
					expect(airtime > 0.5 and airtime < 2.0).toBe(true)
					local apexRise = (vel.vy * vel.vy) / (2 * g)
					expect(apexRise >= 18 - 1e-6 and apexRise <= 45 + 1e-6).toBe(true)

					-- Verify exact landing position is past the blob in deep Kettle Lake water.
					local lx = rx + vel.vx * airtime
					local lz = rz + vel.vz * airtime
					if lz >= blob.zMin - 2 then
						error(`launch ({rx}, {rz}, p={power}) landed too close to blob at z={lz}`)
					end
					if Heightmap.water(lx, lz) ~= W or Heightmap.height(lx, lz) > W - 8 then
						error(`launch ({rx}, {rz}, p={power}) missed deep water at ({lx}, {lz})`)
					end
					expect(BlobPhysics.inWater(lx, W, lz)).toBe(true)

					for _, c in chute do
						expect(math.sqrt((lx - c.x) ^ 2 + (lz - c.z) ^ 2) > 10).toBe(true)
					end

					-- Sweep mid-flight points against every non-Blob solid Waterfront part.
					for k = 1, 19 do
						local t = airtime * (k / 20)
						local px = rx + vel.vx * t
						local py = ry + vel.vy * t - 0.5 * g * t * t
						local pz = rz + vel.vz * t
						for _, q in solidOthers do
							if
								math.abs(px - q.cx) < q.sx / 2
								and math.abs(py - q.cy) < q.sy / 2
								and math.abs(pz - q.cz) < q.sz / 2
							then
								error(`launch ({rx}, {rz}, p={power}) hit {q.piece}.{q.name} at ({px}, {py}, {pz})`)
							end
						end
					end
				end
			end
		end
	end)
end)

describe("BlobPhysics.inWater", function()
	local W, STAND = Heightmap.LAKE_WATER_Y, BlobPhysics.STAND
	local out = BlobPhysics.BLOB.zMin - 8

	it("is true once a rider's feet are in the lake, not while they are still over it", function()
		expect(BlobPhysics.inWater(BlobPhysics.BLOB.cx, W + STAND - 0.6, out)).toBe(true)
		expect(BlobPhysics.inWater(BlobPhysics.BLOB.cx, W - 2, out)).toBe(true)
		expect(BlobPhysics.inWater(BlobPhysics.BLOB.cx, W + STAND, out)).toBe(false)
		expect(BlobPhysics.inWater(BlobPhysics.BLOB.cx, W + 30, out)).toBe(false)
	end)

	it("is false for someone standing on the blob or a deck over the lake", function()
		local tops = 0
		for _, q in Waterfront.PARTS do
			local top = q.cy + q.sy / 2
			if q.solid and top > W then
				tops += 1
				expect(`{q.piece}.{q.name} {BlobPhysics.inWater(q.cx, top + STAND, q.cz)}`).toBe(
					`{q.piece}.{q.name} false`
				)
			end
		end
		expect(tops > 5).toBe(true)
	end)

	it("is false on dry ground, however low", function()
		local low = 0
		for x = -300, 300, 5 do
			for z = -300, 300, 5 do
				if Heightmap.water(x, z) == nil then
					local y = Heightmap.height(x, z) + STAND
					low += if y <= W + BlobPhysics.WADE then 1 else 0
					expect(BlobPhysics.inWater(x, y, z)).toBe(false)
				end
			end
		end
		expect(low > 0).toBe(true)
	end)
end)

describe("BlobPhysics deformation", function()
	it("squashes early, stays bounded, and settles to (1, 0) at ANIM_DURATION", function()
		local minScale = math.huge
		local maxScale = -math.huge
		for i = 0, 24 do
			local t = (i / 24) * (BlobPhysics.ANIM_DURATION - 0.01)
			local scaleY, pitch = BlobPhysics.deformation(t, 1.0)
			minScale = math.min(minScale, scaleY)
			maxScale = math.max(maxScale, scaleY)
			expect(scaleY >= 0.55 and scaleY <= 1.35).toBe(true)
			expect(math.abs(pitch) <= math.rad(12)).toBe(true)
		end
		expect(minScale < 0.9).toBe(true)
		expect(maxScale > 1.0).toBe(true)
		local sBefore, pBefore = BlobPhysics.deformation(-0.1, 1.0)
		expect(sBefore).toBe(1)
		expect(pBefore).toBe(0)
		local sEnd, pEnd = BlobPhysics.deformation(BlobPhysics.ANIM_DURATION, 1.0)
		expect(sEnd).toBe(1)
		expect(pEnd).toBe(0)
	end)
end)
