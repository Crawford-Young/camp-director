--!strict
local BlobPhysics = require("../src/shared/BlobPhysics")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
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
		expect(BlobPhysics.zone(blob.cx, blob.top - 5, blob.cz)).toBe(nil)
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
	it("ignores low speeds and scales tower drops strongly in [0, 1]", function()
		expect(BlobPhysics.triggers(0)).toBe(false)
		expect(BlobPhysics.triggers(12)).toBe(false)
		expect(BlobPhysics.triggers(BlobPhysics.MIN_IMPACT_SPEED - 0.1)).toBe(false)
		expect(BlobPhysics.power(12)).toBe(0)

		expect(BlobPhysics.triggers(BlobPhysics.MIN_IMPACT_SPEED)).toBe(true)
		expect(BlobPhysics.triggers(64)).toBe(true)
		local towerPower = BlobPhysics.power(64)
		expect(towerPower > 0.6 and towerPower <= 1).toBe(true)
		expect(BlobPhysics.power(120)).toBe(1)
	end)

	it("gates rapid re-triggers with COOLDOWN and clamps jumper rebound bounce", function()
		expect(BlobPhysics.canTrigger(10, 10)).toBe(false)
		expect(BlobPhysics.canTrigger(10, 10 + BlobPhysics.COOLDOWN - 0.01)).toBe(false)
		expect(BlobPhysics.canTrigger(10, 10 + BlobPhysics.COOLDOWN)).toBe(true)

		for _, s in { 22, 45, 64, 120 } do
			local b = BlobPhysics.jumperBounce(s)
			expect(b >= 24 and b <= 42).toBe(true)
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

	it("lands every launch position and power level cleanly in deep lake water, clear of all structures", function()
		local g = BlobPhysics.GRAVITY
		local W = Heightmap.LAKE_WATER_Y
		for _, dx in { -5, 0, 5 } do
			for _, dz in { -4, 0, 4 } do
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
