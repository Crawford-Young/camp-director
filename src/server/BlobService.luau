--!strict
-- Server controller for interactive Kettle Lake Water Blob launches (refs #9).
-- Watches Camp.Sites for `water_blob` (handles DebugFullCamp, Season 4 purchase, and New Season rebuilds),
-- follows each player's fall on Heartbeat (BlobPhysics.fall), sends launch/bounce impulses to client-network-owned
-- characters via Remotes.BlobLaunch, and plays spring squash-and-stretch plus splash particle bursts on both ends.
-- Nothing listens to that remote here: a launch comes only from where the server sees the players. Roblox lets a client
-- move its own character, so a cheater can still fake a fall; that launches only whoever stands on the tip, at most once
-- a COOLDOWN. Campers' rides (ToyTrip) are theirs alone: no player moves a camper, and no camper launches a player.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BlobPhysics = require(Shared:WaitForChild("BlobPhysics") :: ModuleScript)

local BlobService = {}

local SPLASH_COLOR = Color3.fromRGB(220, 245, 255)
local JUMP_PAD_COLOR = Color3.fromRGB(226, 76, 62)
local LAUNCH_PAD_COLOR = Color3.fromRGB(252, 238, 130)

local launchRemote: RemoteEvent

local function makeSplash(parent: Instance, name: string, pos: Vector3): ParticleEmitter
	local anchor = Instance.new("Part")
	anchor.Name = name
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(8, 0.5, 8)
	anchor.CFrame = CFrame.new(pos)
	anchor.Parent = parent

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Splash"
	emitter.Enabled = false
	emitter.Rate = 0
	emitter.Color = ColorSequence.new(SPLASH_COLOR)
	emitter.LightEmission = 0.2
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(1, 2.8),
	})
	emitter.Lifetime = NumberRange.new(0.45, 0.9)
	emitter.Speed = NumberRange.new(14, 28)
	emitter.SpreadAngle = Vector2.new(38, 38)
	emitter.Acceleration = Vector3.new(0, -45, 0)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Parent = anchor
	return emitter
end

local function makeZonePad(parent: Instance, name: string, pos: Vector3, size: Vector3, color: Color3): Part
	local pad = Instance.new("Part")
	pad.Name = name
	pad.Anchored = true
	pad.CanCollide = false
	pad.CanTouch = false
	pad.CanQuery = false
	pad.Material = Enum.Material.SmoothPlastic
	pad.Color = color
	pad.Transparency = 0.25
	pad.Size = size
	pad.CFrame = CFrame.new(pos)
	pad.TopSurface = Enum.SurfaceType.Smooth
	pad.BottomSurface = Enum.SurfaceType.Smooth
	pad.Parent = parent
	return pad
end

type AnimTarget = { part: BasePart, baseSize: Vector3, baseCFrame: CFrame }

-- The prompt hangs PROMPT_RISE over a standing player's root, and reaches far enough for one anywhere on the launch pad,
-- but not for a swimmer beside it or someone on the swim deck, who can't be launched.
local PROMPT_REACH = 10
local PROMPT_RISE = 4

-- Where the player's character is, while it lives.
local function whereIs(player: Player): Vector3?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then root.Position else nil
end

-- Makes a built blob work. CampBuilder parents a site once its parts stand, so a model without a Blob is the lot's sign.
local function attach(model: Model)
	local blobPart = model:FindFirstChild("Blob")
	if model.Parent == nil or not (blobPart and blobPart:IsA("BasePart")) then
		return
	end

	local targets: { AnimTarget } = {
		{ part = blobPart, baseSize = blobPart.Size, baseCFrame = blobPart.CFrame },
	}
	local meshPart = model:FindFirstChild("BlobMesh")
	if meshPart and meshPart:IsA("BasePart") then
		table.insert(targets, { part = meshPart, baseSize = meshPart.Size, baseCFrame = meshPart.CFrame })
	end

	local blob = BlobPhysics.BLOB
	-- Keep the flat zone pads invisible once the curved BlobMesh (already painted with red ends) loads.
	local padTransparency = if meshPart and meshPart:IsA("BasePart") then 1 else 0.25
	local jumpPad = makeZonePad(
		model,
		"JumpZonePad",
		Vector3.new(BlobPhysics.JUMP_ANCHOR.x, blob.top + 0.08, BlobPhysics.JUMP_ANCHOR.z),
		Vector3.new(blob.sx - 2, 0.12, 12),
		JUMP_PAD_COLOR
	)
	local launchPad = makeZonePad(
		model,
		"LaunchZonePad",
		Vector3.new(BlobPhysics.LAUNCH_ANCHOR.x, blob.top + 0.08, BlobPhysics.LAUNCH_ANCHOR.z),
		Vector3.new(blob.sx - 2, 0.12, 10),
		LAUNCH_PAD_COLOR
	)
	jumpPad.Transparency = padTransparency
	launchPad.Transparency = padTransparency
	local jumpZOffset = BlobPhysics.JUMP_ANCHOR.z - blob.cz
	local launchZOffset = BlobPhysics.LAUNCH_ANCHOR.z - blob.cz

	local function syncPads()
		if blobPart.Parent then
			local topOffset = blobPart.Size.Y / 2 + 0.06
			if jumpPad.Parent then
				jumpPad.CFrame = blobPart.CFrame * CFrame.new(0, topOffset, jumpZOffset)
			end
			if launchPad.Parent then
				launchPad.CFrame = blobPart.CFrame * CFrame.new(0, topOffset, launchZOffset)
			end
		end
	end

	local jumpSplash = makeSplash(
		model,
		"JumpSplash",
		Vector3.new(BlobPhysics.JUMP_ANCHOR.x, blob.top + 0.2, BlobPhysics.JUMP_ANCHOR.z)
	)
	local launchSplash = makeSplash(
		model,
		"LaunchSplash",
		Vector3.new(BlobPhysics.LAUNCH_ANCHOR.x, blob.top + 0.2, BlobPhysics.LAUNCH_ANCHOR.z)
	)

	local promptAnchor = Instance.new("Part")
	promptAnchor.Name = "LaunchPromptAnchor"
	promptAnchor.Anchored = true
	promptAnchor.CanCollide = false
	promptAnchor.CanTouch = false
	promptAnchor.CanQuery = false
	promptAnchor.Transparency = 1
	promptAnchor.Size = Vector3.one
	promptAnchor.CFrame = CFrame.new(
		BlobPhysics.LAUNCH_ANCHOR.x,
		BlobPhysics.LAUNCH_ANCHOR.y + BlobPhysics.STAND + PROMPT_RISE,
		BlobPhysics.LAUNCH_ANCHOR.z
	)
	promptAnchor.Parent = model

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LaunchPrompt"
	prompt.ActionText = "Launch!"
	prompt.ObjectText = "Water Blob"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptAnchor

	local lastTrigger = -math.huge
	local animStarted = -math.huge
	local animPower = 0
	local animating = false
	local falls: { [Player]: { BlobPhysics.Seen } } = {} -- BlobPhysics.fall

	local function playBounceAnimation(power: number)
		animStarted = os.clock()
		animPower = power
		animating = true
		local count = math.round(14 + 22 * math.clamp(power, 0, 1))
		jumpSplash:Emit(count)
		launchSplash:Emit(count)
	end

	local function restoreTargets()
		for _, t in targets do
			if t.part.Parent then
				t.part.Size = t.baseSize
				t.part.CFrame = t.baseCFrame
			end
		end
		syncPads()
	end

	local function launchPlayer(player: Player, pos: Vector3, power: number)
		local vel = BlobPhysics.launchVelocity(pos.X, pos.Y, pos.Z, power)
		launchRemote:FireClient(player, "launch", Vector3.new(vel.vx, vel.vy, vel.vz))
	end

	local conns: { RBXScriptConnection } = {}

	table.insert(
		conns,
		prompt.Triggered:Connect(function(player: Player)
			local now = os.clock()
			if not BlobPhysics.canTrigger(lastTrigger, now) then
				return
			end
			local pos = whereIs(player)
			if not pos or BlobPhysics.zone(pos.X, pos.Y, pos.Z) ~= "launch" then
				return
			end
			lastTrigger = now
			launchPlayer(player, pos, BlobPhysics.SOLO_POWER)
			playBounceAnimation(BlobPhysics.SOLO_POWER)
		end)
	)

	table.insert(
		conns,
		Players.PlayerRemoving:Connect(function(player: Player)
			falls[player] = nil
		end)
	)

	table.insert(
		conns,
		RunService.Heartbeat:Connect(function()
			if model.Parent == nil then
				return
			end
			local now = os.clock()

			if animating then
				local elapsed = now - animStarted
				if elapsed >= BlobPhysics.ANIM_DURATION then
					restoreTargets()
					animating = false
				else
					local scaleY, pitchRad = BlobPhysics.deformation(elapsed, animPower)
					-- One move for the box and the mesh over it: the mesh is turned a quarter, so its own axes aren't
					-- the box's.
					local rest = targets[1].baseCFrame
					local move = rest
						* CFrame.new(0, (scaleY - 1) * blob.sy * 0.35, 0)
						* CFrame.Angles(pitchRad, 0, 0)
						* rest:Inverse()
					for _, t in targets do
						if t.part.Parent then
							t.part.Size = Vector3.new(t.baseSize.X, t.baseSize.Y * scaleY, t.baseSize.Z)
							t.part.CFrame = move * t.baseCFrame
						end
					end
					syncPads()
				end
			end

			local jumper: Player? = nil
			local impactSpeed = 0

			for _, player in Players:GetPlayers() do
				local pos = whereIs(player)
				if not pos or math.sqrt((pos.X - blob.cx) ^ 2 + (pos.Z - blob.cz) ^ 2) > 35 then
					falls[player] = nil
					continue
				end
				local seen = falls[player] or {}
				falls[player] = seen
				local hit = BlobPhysics.fall(seen, now, pos.X, pos.Y, pos.Z)
				if hit and not jumper and BlobPhysics.canTrigger(lastTrigger, now) then
					jumper = player
					impactSpeed = hit
				end
			end

			if jumper then
				local power = BlobPhysics.power(impactSpeed)
				local bounceY = BlobPhysics.jumperBounce(impactSpeed)
				lastTrigger = now
				for _, other in Players:GetPlayers() do
					local p = if other ~= jumper then whereIs(other) else nil
					if p and BlobPhysics.zone(p.X, p.Y, p.Z) == "launch" then
						launchPlayer(other, p, power)
					end
				end
				launchRemote:FireClient(jumper, "bounce", Vector3.new(0, bounceY, 0))
				playBounceAnimation(power)
			end
		end)
	)

	-- The mesh loads after the box (Art): it moves with it from then on and hides the flat zone pads.
	table.insert(
		conns,
		model.ChildAdded:Connect(function(child: Instance)
			if child.Name == "BlobMesh" and child:IsA("BasePart") then
				table.insert(targets, { part = child, baseSize = child.Size, baseCFrame = child.CFrame })
				jumpPad.Transparency = 1
				launchPad.Transparency = 1
			end
		end)
	)

	table.insert(
		conns,
		model.Destroying:Connect(function()
			for _, c in conns do
				c:Disconnect()
			end
		end)
	)
end

function BlobService.start()
	launchRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BlobLaunch") :: RemoteEvent -- CampService

	task.spawn(function()
		local camp = Workspace:WaitForChild("Camp")
		local sites = camp:WaitForChild("Sites")
		local current = sites:FindFirstChild("water_blob")
		if current and current:IsA("Model") then
			attach(current)
		end
		sites.ChildAdded:Connect(function(child: Instance)
			if child.Name == "water_blob" and child:IsA("Model") then
				task.defer(attach, child)
			end
		end)
	end)
end

return BlobService
