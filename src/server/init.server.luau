--!strict
-- Placeholder loop: leaderstats Cash that grows by Economy.incomePerSecond.
-- Upgrades, rebirths, saving and monetization come with the first-playable issue.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy") :: ModuleScript)

local TICK_SECONDS = 1

local function onPlayerAdded(player: Player)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"

	local cash = Instance.new("NumberValue")
	cash.Name = "Cash"
	cash.Value = 0
	cash.Parent = leaderstats

	leaderstats.Parent = player
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

while true do
	task.wait(TICK_SECONDS)
	local income = Economy.incomePerSecond(Economy.DEFAULT, 0, 0) * TICK_SECONDS
	for _, player in Players:GetPlayers() do
		local leaderstats = player:FindFirstChild("leaderstats")
		local cash = leaderstats and leaderstats:FindFirstChild("Cash")
		if cash and cash:IsA("NumberValue") then
			cash.Value += income
		end
	end
end
