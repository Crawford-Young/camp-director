--!strict
-- The test panel's server side (Shared.TestChecks lists what it can do; the client's TestPanel draws it), for checking
-- the game by hand in Studio. It works only there: every request is refused on a live server, which doesn't make the
-- remote either. Its first use puts every player on a copy of their save (CampService), so nothing it does is kept.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local TestChecks = require(Shared:WaitForChild("TestChecks") :: ModuleScript)
local Treads = require(Shared:WaitForChild("Treads") :: ModuleScript)

local CampBuilder = require(script.Parent:WaitForChild("CampBuilder") :: ModuleScript)
local CampService = require(script.Parent:WaitForChild("CampService") :: ModuleScript)
local DayClock = require(script.Parent:WaitForChild("DayClock") :: ModuleScript)
local Furnishings = require(script.Parent:WaitForChild("Furnishings") :: ModuleScript)

local STAND = 4 -- how high over the floor a player is put down
local WINDOW = 20 -- seconds the server's step figures look back over

local TestPanel = {}

-- The panel's remote, made on a Studio server alone.
local remote: RemoteEvent? = nil

local function go(player: Player, at: TestChecks.Go)
	if at.needs and not CampService.testOwns(at.needs) then
		CampService.testCamp("full")
	end
	local floor = at.y or Treads.height(at.x, at.z)
	local to = if floor then Vector3.new(at.x, floor + STAND, at.z) else CampBuilder.ground(at, STAND)
	-- Far places aren't on the player's machine yet (StreamingEnabled): ask for this one first, so there's a floor.
	pcall(function()
		player:RequestStreamAroundAsync(to, 5)
	end)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return
	end
	Furnishings.getUp(player)
	if humanoid.SeatPart then
		humanoid.Sit = false -- a seat would hold on to them
		task.wait(0.2)
	end
	character:PivotTo(CFrame.lookAt(to, Vector3.new(at.look.x, to.Y, at.look.z)))
end

-- Does what the button called `id` says, for the player who pressed it.
function TestPanel.request(player: Player, id: unknown)
	if not RunService:IsStudio() then
		return
	end
	local button = TestChecks.button(id)
	if not button then
		return
	end
	CampService.leaveSaves()
	local action = button.action
	if action.kind == "camp" then
		CampService.testCamp(action.camp)
		if action.stand then
			go(player, action.stand)
		end
	elseif action.kind == "time" then
		DayClock.skip(action.block)
	elseif action.kind == "fight" then
		CampService.testFight(player)
	elseif action.kind == "stray" then
		CampService.testStray(player)
	elseif action.kind == "shop" then
		CampService.testCamp(action.camp)
		if remote then
			remote:FireClient(player, "outfits") -- their HUD opens it
		end
	else
		go(player, action)
	end
end

-- Shows the server's step on the remote, once a second over the last WINDOW: steps a second (Hz), the slowest one
-- (WorstMs), and how many campers are walking.
local function watchSteps(on: RemoteEvent)
	local seconds: { { steps: number, time: number, worst: number } } = {}
	local now = { steps = 0, time = 0, worst = 0 }
	RunService.Heartbeat:Connect(function(dt: number)
		now.steps += 1
		now.time += dt
		now.worst = math.max(now.worst, dt)
		if now.time < 1 then
			return
		end
		table.insert(seconds, now)
		now = { steps = 0, time = 0, worst = 0 }
		if #seconds > WINDOW then
			table.remove(seconds, 1)
		end
		local steps, time, worst = 0, 0, 0
		for _, second in seconds do
			steps += second.steps
			time += second.time
			worst = math.max(worst, second.worst)
		end
		on:SetAttribute("Hz", math.round(steps / time * 10) / 10)
		on:SetAttribute("WorstMs", math.round(worst * 1000))
		on:SetAttribute("Walking", CampService.testWalking())
	end)
end

function TestPanel.start()
	if not RunService:IsStudio() then
		return
	end
	local made = Instance.new("RemoteEvent")
	made.Name = "TestPanel"
	made.OnServerEvent:Connect(TestPanel.request)
	made.Parent = ReplicatedStorage:WaitForChild("Remotes")
	remote = made
	watchSteps(made)
end

return TestPanel
