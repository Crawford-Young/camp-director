--!nocheck
-- Runs the real server code (src/server, on the stand-ins in tests/roblox.luau) with players on the water blob, and
-- checks who BlobService launches and when. The test moves the players itself: it can't show the flight, which is the
-- client's (BlobClient) and Roblox's physics.

local BlobPhysics = require("../src/shared/BlobPhysics")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Waterfront = require("../src/shared/Waterfront")
local lune = require("@lune/roblox")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FRAME = 1 / 32
local DIRECTOR = 11
local STAND = BlobPhysics.STAND
local top, jump, launch = BlobPhysics.BLOB.top, BlobPhysics.JUMP_ANCHOR, BlobPhysics.LAUNCH_ANCHOR

-- Ann's camp owns every building of its season, and has the cash for the next one.
local profile = SaveData.default(Economy.rebirthCost(Economy.DEFAULT, 4) + 1000, 1)
profile.rebirths = 4
profile.cabinLevels = table.create(10, 1)
for _, activity in Economy.ACTIVITIES do
	table.insert(profile.activities, activity.id)
end

describe("players on the water blob", function()
	local world = Roblox.new(1, { [`player_{DIRECTOR}`] = profile })
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") do
		assert(#world.errors == 0 and world.now < 60, `the server didn't start: {world.errors[1]}`)
		world.step(FRAME)
	end
	local ann = world.join("Ann", DIRECTOR)
	world.step(1) -- the first whose save has loaded directs
	local ben = world.join("Ben", 22)
	local sites = world.workspace.Camp.Sites

	local function run(seconds: number)
		local ends = world.now + seconds
		while world.now < ends do
			world.step(FRAME)
		end
	end
	local function put(player: any, at: { x: number, z: number }, y: number)
		player.Character:PivotTo(lune.CFrame.new(at.x, y, at.z))
	end
	-- Everyone launched while `f` runs, as "name action".
	local function during(f: () -> ()): { string }
		local before = #world.launched
		f()
		local list = {}
		for i = before + 1, #world.launched do
			table.insert(list, `{world.launched[i].player.Name} {world.launched[i].action}`)
		end
		return list
	end
	local function away(player: any)
		put(player, { x = 60, z = 60 }, 40)
	end
	-- `player` steps off something `height` over the blob onto its jump zone, then stands there `after` seconds.
	local function dropOnto(player: any, height: number, after: number)
		local y, v = top + STAND + height, 0
		while y > top + STAND do
			put(player, jump, y)
			world.step(FRAME)
			v += BlobPhysics.GRAVITY * FRAME
			y -= v * FRAME
		end
		put(player, jump, top + STAND)
		run(after)
	end
	local function promptOf(model: any): any
		return model.LaunchPromptAnchor.LaunchPrompt
	end

	away(ann)
	away(ben)
	while not (sites:FindFirstChild("water_blob") and sites.water_blob:FindFirstChild("Blob")) do
		assert(world.now < 120, "the camp has no blob")
		world.step(FRAME)
	end
	run(3) -- the blob's mesh loads
	local model = sites.water_blob

	it("launches whoever is on the tip when someone jumps from the tower, once", function()
		put(ben, launch, top + STAND)
		expect(during(function()
			dropOnto(ann, 10.5, 10)
		end)).toEqual({ "Ben launch", "Ann bounce" })
		-- Ben's launch is the one worked out for where they stood and how fast Ann hit.
		local speed = math.sqrt(2 * BlobPhysics.GRAVITY * 10.5)
		local v = BlobPhysics.launchVelocity(launch.x, top + STAND, launch.z, BlobPhysics.power(speed))
		local sent, bounce = world.launched[#world.launched - 1].velocity, world.launched[#world.launched].velocity
		expect((sent - lune.Vector3.new(v.vx, v.vy, v.vz)).Magnitude < 0.01).toBe(true)
		expect((bounce - lune.Vector3.new(0, BlobPhysics.jumperBounce(speed), 0)).Magnitude < 0.01).toBe(true)
	end)

	it("does nothing for a landing within the cooldown of the last launch", function()
		put(ben, launch, top + STAND)
		expect(during(function()
			dropOnto(ann, 10.5, 0.5)
			dropOnto(ann, 10.5, 3)
			dropOnto(ann, 10.5, 3)
		end)).toEqual({ "Ben launch", "Ann bounce", "Ben launch", "Ann bounce" })
	end)

	it("launches nobody for a hop, or for someone who only stands or walks there", function()
		put(ben, launch, top + STAND)
		expect(during(function()
			dropOnto(ann, 7.2, 5)
			for z = jump.z, launch.z, -0.5 do
				put(ann, { x = jump.x, z = z }, top + STAND)
				world.step(FRAME)
			end
		end)).toEqual({})
	end)

	it("launches nobody off the tip: on the middle, in the water beside it, or away", function()
		for _, at in { { BlobPhysics.BLOB.cz, STAND }, { launch.z, -4 }, { 60, STAND } } do
			put(ben, { x = launch.x, z = at[1] }, top + at[2])
			expect(during(function()
				dropOnto(ann, 10.5, 3)
			end)).toEqual({ "Ann bounce" })
		end
	end)

	it("launches nobody from the swim deck against its side, where feet are under its top", function()
		local deck
		for _, q in Waterfront.partsOf("water_blob") do
			deck = if q.name == "SwimDeck" then q else deck
		end
		local x, y = deck.cx + deck.sx / 2 - 0.5, deck.cy + deck.sy / 2 + STAND
		expect(x + 0.5 == BlobPhysics.BLOB.xMin and y > top).toBe(true)
		put(ben, { x = x, z = deck.cz }, y)
		expect(during(function()
			dropOnto(ann, 10.5, 3)
			local anchor = promptOf(model).Parent
			local where = anchor.CFrame
			anchor.CFrame = lune.CFrame.new(x, y, deck.cz) -- press() puts the player there
			world.press(ben, promptOf(model))
			anchor.CFrame = where
			run(2)
		end)).toEqual({ "Ann bounce" })
	end)

	it("launches the one who presses the prompt from the tip, never faster than the cooldown", function()
		away(ann)
		local prompt = promptOf(model)
		expect(during(function()
			world.press(ben, prompt)
			world.press(ben, prompt)
			run(BlobPhysics.COOLDOWN)
			world.press(ben, prompt)
			run(3)
		end)).toEqual({ "Ben launch", "Ben launch" })
	end)

	it("shows the prompt all over its pad, not to a swimmer or from the deck, and refuses a swimmer", function()
		local prompt = promptOf(model)
		local blob = BlobPhysics.BLOB
		local function shownAt(x: number, y: number, z: number): boolean
			return (prompt.Parent.Position - lune.Vector3.new(x, y, z)).Magnitude <= prompt.MaxActivationDistance
		end
		local pad = model.LaunchZonePad
		for _, dx in { -pad.Size.X / 2, 0, pad.Size.X / 2 } do
			for _, dz in { -pad.Size.Z / 2, 0, pad.Size.Z / 2 } do
				expect(shownAt(pad.Position.X + dx, top + STAND, pad.Position.Z + dz)).toBe(true)
			end
		end
		-- A swimmer's root is at the water, a stud or more off the blob's side.
		local water = top - 3.5
		for _, at in { { blob.xMin - 1, launch.z }, { blob.xMax + 1, launch.z }, { launch.x, blob.zMin - 1 } } do
			expect(shownAt(at[1], water, at[2])).toBe(false)
		end
		for _, q in Waterfront.partsOf("water_blob") do
			if q.name == "SwimDeck" then
				for z = q.cz - q.sz / 2, q.cz + q.sz / 2, 0.5 do
					expect(shownAt(q.cx + q.sx / 2, q.cy + q.sy / 2 + STAND, z)).toBe(false)
				end
			end
		end
		local where = prompt.Parent.CFrame
		expect(during(function()
			prompt.Parent.CFrame = lune.CFrame.new(launch.x, water, launch.z) -- press() puts the player there
			world.press(ben, prompt)
			prompt.Parent.CFrame = where
			run(2)
		end)).toEqual({})
	end)

	it("squashes the blob, tilts its box and mesh as one, and puts both back", function()
		local box, mesh = model.Blob, model.BlobMesh
		local boxAt, meshAt = box.CFrame, mesh.CFrame
		local height = box.Size.Y
		away(ben)
		local least, tilted, apart = height, 0, 0
		put(ann, jump, top + STAND + 10.5)
		world.step(FRAME)
		put(ann, jump, top + STAND)
		for _ = 1, 32 do
			world.step(FRAME)
			least = math.min(least, box.Size.Y)
			tilted = math.max(tilted, 1 - box.CFrame.UpVector.Y)
			apart = math.max(apart, (box.CFrame.UpVector - mesh.CFrame.UpVector).Magnitude)
		end
		expect(least < height - 0.3).toBe(true)
		expect(tilted > 1e-4).toBe(true)
		expect(apart < 1e-4).toBe(true)
		run(2)
		expect(box.Size.Y).toBe(height)
		expect((box.Position - boxAt.Position).Magnitude < 1e-4).toBe(true)
		expect((mesh.Position - meshAt.Position).Magnitude < 1e-4).toBe(true)
		expect(mesh.CFrame.UpVector.Y > 1 - 1e-6).toBe(true)
	end)

	it("lets a camper ride it while players use it, and neither disturbs the other", function()
		-- A camper on its turn is past the shore end of the blob, over it.
		local function rider(): any
			for _, camper in world.workspace.Camp.Campers:GetChildren() do
				local at = camper.HumanoidRootPart.Position
				if math.abs(at.X - launch.x) < 1 and at.Z < jump.z and at.Z > launch.z and at.Y > top then
					return camper
				end
			end
			return nil
		end
		away(ann)
		put(ben, launch, top + STAND)
		local found
		expect(during(function()
			local ends = world.now + 1500
			while not found and world.now < ends do
				world.step(FRAME)
				found = rider()
			end
		end)).toEqual({}) -- a camper coming down on it launches no one
		expect(found ~= nil).toBe(true)
		local hits = during(function()
			put(ann, jump, top + STAND + 10.5)
			world.step(FRAME)
			put(ann, jump, top + STAND)
			world.step(FRAME)
		end)
		expect(hits).toEqual({ "Ben launch", "Ann bounce" })
		away(ann)
		away(ben)
		-- It still flies off the end and swims back to its waiting spot.
		local furthest, back = 0, false
		local ends = world.now + 60
		while not back and world.now < ends do
			world.step(FRAME)
			local at = found.HumanoidRootPart.Position
			furthest = math.min(furthest, at.Z)
			back = furthest < BlobPhysics.BLOB.zMin - 4 and at.X < BlobPhysics.BLOB.xMin and at.Y > top - 3.5
		end
		expect(back).toBe(true)
	end)

	it("leaves out the dead, on the tip, on the prompt and coming down", function()
		put(ben, launch, top + STAND)
		ben.Character.Humanoid.Health = 0
		expect(during(function()
			dropOnto(ann, 10.5, 2)
			world.press(ben, promptOf(model))
		end)).toEqual({ "Ann bounce" })
		ben.Character.Humanoid.Health = 100
		ann.Character.Humanoid.Health = 0
		expect(during(function()
			dropOnto(ann, 10.5, 2)
		end)).toEqual({})
		ann.Character.Humanoid.Health = 100
	end)

	it("carries on when someone on it leaves the game", function()
		put(ben, launch, top + STAND)
		run(0.1)
		world.leave(ben)
		expect(during(function()
			dropOnto(ann, 10.5, 2)
		end)).toEqual({ "Ann bounce" })
		ben = world.join("Ben", 22)
		run(1)
	end)

	it("goes with a camp that closes, and works in the next one that has it", function()
		world.leave(ann) -- Ben directs his own new camp, without a blob
		run(3)
		expect(model.Parent).toBe(nil)
		put(ben, launch, top + STAND)
		run(1)
		world.leave(ben)
		run(3)
		ann = world.join("Ann", DIRECTOR)
		run(3)
		ben = world.join("Ben", 22)
		run(1)
		expect(sites.water_blob ~= model).toBe(true)
		model = sites.water_blob
		put(ben, launch, top + STAND)
		expect(during(function()
			dropOnto(ann, 10.5, 2)
		end)).toEqual({ "Ben launch", "Ann bounce" })
	end)

	it("launches nobody once a new season takes it away, even in mid-squash, and stops watching", function()
		local frames, leaving =
			world.game:GetService("RunService").Heartbeat, world.game:GetService("Players").PlayerRemoving
		local frameHandlers, leavingHandlers = #frames.handlers, #leaving.handlers
		put(ben, launch, top + STAND)
		expect(during(function()
			world.press(ben, promptOf(model))
			world.ask(ann, "rebirth")
			run(2)
			put(ben, launch, top + STAND)
			dropOnto(ann, 10.5, 2)
		end)).toEqual({ "Ben launch" })
		expect(model.Parent).toBe(nil)
		expect(#frames.handlers).toBe(frameHandlers - 1)
		expect(#leaving.handlers).toBe(leavingHandlers - 1)
	end)

	it("plays without a script error", function()
		expect(world.errors).toEqual({})
		expect(world.warnings).toEqual({})
	end)
end)
