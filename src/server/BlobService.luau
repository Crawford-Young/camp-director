--!strict
-- Server controller for interactive Kettle Lake Water Blob launches (refs #9).
-- Watches Camp.Sites for `water_blob` (handles DebugFullCamp, Season 4 purchase, and New Season rebuilds),
-- detects pre-impact fall speeds on Heartbeat before Roblox's solver zeroes Y velocity, sends launch/bounce
-- impulses to client-network-owned characters via Remotes.BlobLaunch, and plays spring squash-and-stretch
-- plus splash particle bursts on both ends.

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

local function attach(model: Model)
	if model:GetAttribute("BlobAttached") == true then
		return
	end
	model:SetAttribute("BlobAttached", true)

	local blobPart = model:WaitForChild("Blob", 5)
	if not (blobPart and blobPart:IsA("BasePart")) then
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
	promptAnchor.CFrame =
		CFrame.new(BlobPhysics.LAUNCH_ANCHOR.x, BlobPhysics.LAUNCH_ANCHOR.y + 1.5, BlobPhysics.LAUNCH_ANCHOR.z)
	promptAnchor.Parent = model

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LaunchPrompt"
	prompt.ActionText = "Launch!"
	prompt.ObjectText = "Water Blob"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptAnchor

	local lastTrigger = -math.huge
	local animStarted = -math.huge
	local animPower = 0
	local animating = false
	local peakFall: { [Player]: number } = {}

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
		launchRemote:FireClient(player, "launch", Vector3.new(vel.vx, vel.vy, vel.vz), power)
	end

	local conns: { RBXScriptConnection } = {}

	table.insert(
		conns,
		prompt.Triggered:Connect(function(player: Player)
			local now = os.clock()
			if not BlobPhysics.canTrigger(lastTrigger, now) then
				return
			end
			local character = player.Character
			local hrp = character and character:FindFirstChild("HumanoidRootPart")
			if not (hrp and hrp:IsA("BasePart")) then
				return
			end
			local pos = hrp.Position
			if (pos - promptAnchor.Position).Magnitude > 14 then
				return
			end
			local z = BlobPhysics.zone(pos.X, pos.Y, pos.Z)
			local nearTip = z == "launch"
				or (
					math.abs(pos.X - blob.cx) <= blob.sx / 2 + 2
					and pos.Z >= blob.zMin - 2
					and pos.Z <= BlobPhysics.LAUNCH_Z_MAX + 2
				)
			if not nearTip then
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
			peakFall[player] = nil
		end)
	)

	table.insert(
		conns,
		RunService.Heartbeat:Connect(function(dt: number)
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
					for _, t in targets do
						if t.part.Parent then
							local yOffset = (scaleY - 1) * t.baseSize.Y * 0.35
							t.part.Size = Vector3.new(t.baseSize.X, t.baseSize.Y * scaleY, t.baseSize.Z)
							t.part.CFrame = t.baseCFrame * CFrame.new(0, yOffset, 0) * CFrame.Angles(pitchRad, 0, 0)
						end
					end
					syncPads()
				end
			end

			local jumpTriggered = false
			local jumper: Player? = nil
			local impactSpeed = 0

			for _, player in Players:GetPlayers() do
				local character = player.Character
				local hrp = character and character:FindFirstChild("HumanoidRootPart")
				if not (hrp and hrp:IsA("BasePart")) then
					peakFall[player] = nil
					continue
				end
				local pos = hrp.Position
				local horizDist = math.sqrt((pos.X - blob.cx) ^ 2 + (pos.Z - blob.cz) ^ 2)
				if horizDist <= 35 then
					local vy = hrp.AssemblyLinearVelocity.Y
					if pos.Y > blob.top + 1.5 and vy < 0 then
						local down = -vy
						if down > (peakFall[player] or 0) then
							peakFall[player] = down
						end
					end
					local z = BlobPhysics.zone(pos.X, pos.Y, pos.Z)
					local recorded = peakFall[player] or 0
					if
						not jumpTriggered
						and z == "jump"
						and pos.Y <= blob.top + 5.0
						and BlobPhysics.triggers(recorded)
						and BlobPhysics.canTrigger(lastTrigger, now)
					then
						jumpTriggered = true
						jumper = player
						impactSpeed = recorded
					elseif pos.Y <= blob.top + 1.5 and math.abs(vy) < 4 then
						peakFall[player] = math.max(0, recorded - dt * 120)
					end
				else
					peakFall[player] = 0
				end
			end

			if jumpTriggered and jumper then
				local power = BlobPhysics.power(impactSpeed)
				local bounceY = BlobPhysics.jumperBounce(impactSpeed)
				lastTrigger = now
				peakFall[jumper] = 0
				for _, other in Players:GetPlayers() do
					if other ~= jumper then
						local otherChar = other.Character
						local otherHrp = otherChar and otherChar:FindFirstChild("HumanoidRootPart")
						if otherHrp and otherHrp:IsA("BasePart") then
							local p = otherHrp.Position
							if BlobPhysics.zone(p.X, p.Y, p.Z) == "launch" then
								launchPlayer(other, p, power)
							end
						end
					end
				end
				launchRemote:FireClient(jumper, "bounce", Vector3.new(0, bounceY, 0), power)
				playBounceAnimation(power)
			end
		end)
	)

	-- Keep late-loading BlobMesh (e.g. PR #39) animated in sync with the base Box.
	table.insert(
		conns,
		model.ChildAdded:Connect(function(child: Instance)
			if child.Name == "BlobMesh" and child:IsA("BasePart") then
				table.insert(targets, { part = child, baseSize = child.Size, baseCFrame = child.CFrame })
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
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local existing = remotes:FindFirstChild("BlobLaunch")
	if existing and existing:IsA("RemoteEvent") then
		launchRemote = existing
	else
		launchRemote = Instance.new("RemoteEvent")
		launchRemote.Name = "BlobLaunch"
		launchRemote.Parent = remotes
	end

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
