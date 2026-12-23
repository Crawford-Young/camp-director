--!strict
-- Runs the server's camp day (Shared.CampDay) from the first sunrise when the server starts, director or not: the sky,
-- the time and block every player's HUD shows (workspace attribute CampTime), and, after dark, the trail lamps and a
-- flashlight on every player, on the server so everyone sees each other's. It rings the bell at every new block.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CampDay = require(Shared:WaitForChild("CampDay") :: ModuleScript)
local Skies = require(Shared:WaitForChild("Skies") :: ModuleScript)
local Timetable = require(Shared:WaitForChild("Timetable") :: ModuleScript)

local Audio = require(script.Parent:WaitForChild("Audio") :: ModuleScript)
local Sky = require(script.Parent:WaitForChild("Sky") :: ModuleScript)

-- Seconds between sky steps: the sun moves about a third of a degree a second by day.
local STEP = 0.1
local LAMP_TAG = "TrailLamp" -- CampBuilder tags each lamp post's light

local DayClock = {}

local started = os.clock()
local lit = false

-- The camp day now.
function DayClock.now(): CampDay.Now
	return CampDay.at(CampDay.DEFAULT, os.clock() - started)
end

local function light(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root or root:FindFirstChild("Flashlight") then
		return
	end
	local beam = Instance.new("SpotLight")
	beam.Name = "Flashlight"
	beam.Face = Enum.NormalId.Front
	beam.Angle = 70
	beam.Range = 50
	beam.Brightness = 3
	beam.Color = Color3.fromRGB(255, 244, 214)
	beam.Shadows = false
	beam.Enabled = lit
	beam.Parent = root
end

local function equip(player: Player)
	player.CharacterAdded:Connect(light)
	if player.Character then
		task.spawn(light, player.Character)
	end
end

local function lightLamp(lamp: Instance)
	(lamp :: Light).Enabled = lit
end

local function setLit(on: boolean)
	lit = on
	for _, lamp in CollectionService:GetTagged(LAMP_TAG) do
		lightLamp(lamp)
	end
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		local beam = root and root:FindFirstChild("Flashlight")
		if beam and beam:IsA("SpotLight") then
			beam.Enabled = on
		end
	end
end

-- Studio only, the test panel's: moves the day on to the next bell, or to the start of the block called `block`.
function DayClock.skip(block: string?)
	if RunService:IsStudio() then
		started -= CampDay.untilBlock(CampDay.DEFAULT, os.clock() - started, block)
	end
end

-- Starts the clock. Studio only: workspace attribute DebugDaySeconds = n before Play starts it n seconds into the day
-- (540 is sunset, 600 lights out; a day is 720).
function DayClock.start()
	local ahead = workspace:GetAttribute("DebugDaySeconds")
	started = os.clock() - (if RunService:IsStudio() and type(ahead) == "number" and ahead >= 0 then ahead else 0)
	-- The world may be built after the clock starts.
	CollectionService:GetInstanceAddedSignal(LAMP_TAG):Connect(lightLamp)
	Players.PlayerAdded:Connect(equip)
	for _, player in Players:GetPlayers() do
		equip(player)
	end
	task.spawn(function()
		local block = DayClock.now().block.id
		while true do
			local now = DayClock.now()
			if now.block.id ~= block then
				block = now.block.id
				Audio.bell()
			end
			Sky.set(now.clock)
			workspace:SetAttribute("CampTime", Timetable.text(now))
			local dark = Skies.lampsLit(now.clock)
			if dark ~= lit then
				setLit(dark)
			end
			task.wait(STEP)
		end
	end)
end

return DayClock
