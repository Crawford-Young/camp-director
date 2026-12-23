--!strict
-- Server entry: builds the world, then for each joining player loads their profile, checks their
-- game passes and joins them to the camp (the first one ready directs it, the rest are staff). Game rules
-- live in ReplicatedStorage.Shared.

local Players = game:GetService("Players")

local BlobService = require(script:WaitForChild("BlobService") :: ModuleScript)
local CampService = require(script:WaitForChild("CampService") :: ModuleScript)
local DayClock = require(script:WaitForChild("DayClock") :: ModuleScript)
local DataService = require(script:WaitForChild("DataService") :: ModuleScript)
local MarketService = require(script:WaitForChild("MarketService") :: ModuleScript)
local TestPanel = require(script:WaitForChild("TestPanel") :: ModuleScript)

CampService.onRebirth = DataService.saveNow
-- Yields while the world is built; players who join meanwhile are picked up by the loop below.
CampService.start()
BlobService.start()
DayClock.start()
DataService.start()
MarketService.start()
TestPanel.start()

local function onPlayerAdded(player: Player)
	task.spawn(MarketService.checkPasses, player)
	local session = DataService.open(player)
	if session and player.Parent then
		CampService.open(player, session.profile, session.persistent)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
