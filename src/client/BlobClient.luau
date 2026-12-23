--!strict
-- Client impulse receiver for Kettle Lake Water Blob launches (refs #9).
-- Player characters are client-network-owned, so BlobService validates triggers on the server and fires
-- Remotes.BlobLaunch. Launches use PlatformStand for the flight arc so Roblox's Humanoid air-brake cannot
-- cancel horizontal velocity back to zero mid-air, with guaranteed water/timeout recovery.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BlobPhysics = require(Shared:WaitForChild("BlobPhysics") :: ModuleScript)
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Sounds = require(Shared:WaitForChild("Sounds") :: ModuleScript)

local LANDED_Y = Heightmap.LAKE_WATER_Y + BlobPhysics.WADE
-- Long enough for the splash to play out before it is removed, even if it is slow to load.
local SPLASH_SECONDS = 10

local BlobClient = {}

local started = false
local flightToken = 0
local flightConn: RBXScriptConnection? = nil

-- The rider's own splash. Only they hear it: the server doesn't see where a flight ends.
local function splash(root: BasePart)
	local sound = Instance.new("Sound")
	sound.SoundId = Sounds.SPLASH.id
	sound.Volume = Sounds.SPLASH.volume
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = Sounds.SPLASH.near
	sound.RollOffMaxDistance = Sounds.SPLASH.far
	sound.Parent = root
	sound:Play()
	Debris:AddItem(sound, SPLASH_SECONDS)
end

function BlobClient.start()
	if started then
		return
	end
	started = true

	local player = Players.LocalPlayer
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild("BlobLaunch") :: RemoteEvent

	remote.OnClientEvent:Connect(function(action: unknown, velocity: unknown)
		if (action ~= "launch" and action ~= "bounce") or typeof(velocity) ~= "Vector3" then
			return
		end
		if velocity.Magnitude > BlobPhysics.MAX_LAUNCH_SPEED then
			return
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if not (humanoid and humanoid.Health > 0 and hrp and hrp:IsA("BasePart")) then
			return
		end
		humanoid.Sit = false
		if action == "launch" then
			if flightConn then
				flightConn:Disconnect()
				flightConn = nil
			end
			flightToken += 1
			local myToken = flightToken
			local startedAt = os.clock()

			humanoid.PlatformStand = true
			hrp.AssemblyLinearVelocity = velocity
			hrp.AssemblyAngularVelocity = Vector3.new(-3.2, 0, 0)

			flightConn = RunService.Heartbeat:Connect(function()
				if flightToken ~= myToken then
					return
				end
				local elapsed = os.clock() - startedAt
				local deadOrGone = character.Parent == nil or humanoid.Health <= 0
				local landed = elapsed >= 0.25
					and (
						hrp.Position.Y <= LANDED_Y
						or humanoid:GetState() == Enum.HumanoidStateType.Swimming
						or elapsed >= 2.2
					)
				if deadOrGone or landed then
					if flightConn then
						flightConn:Disconnect()
						flightConn = nil
					end
					if hrp.Parent then
						hrp.AssemblyAngularVelocity = Vector3.zero
						-- A flight also ends when it takes too long or comes down on land.
						local at = hrp.Position
						if not deadOrGone and BlobPhysics.inWater(at.X, at.Y, at.Z) then
							splash(hrp)
						end
					end
					if humanoid.Parent then
						humanoid.PlatformStand = false
						if not deadOrGone and hrp.Position.Y > LANDED_Y then
							humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
						end
					end
				end
			end)
		else
			humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
			local cur = hrp.AssemblyLinearVelocity
			hrp.AssemblyLinearVelocity = Vector3.new(cur.X, velocity.Y, cur.Z)
		end
	end)
end

return BlobClient
