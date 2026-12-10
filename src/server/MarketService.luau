--!strict
-- Game passes and the Cash Pack developer product. Ownership is checked here, never trusted from
-- the client; passes show up as player attributes ("Cash2x", "HeadCounselor") that CampService reads.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local ReceiptLedger = require(Shared:WaitForChild("ReceiptLedger") :: ModuleScript)

local CampService = require(script.Parent:WaitForChild("CampService") :: ModuleScript)
local DataService = require(script.Parent:WaitForChild("DataService") :: ModuleScript)

local PASS_ATTRIBUTES: { [string]: string } = {
	cash2x = "Cash2x",
	headCounselor = "HeadCounselor",
}
local RETRIES = 3

local MarketService = {}

-- Purchase IDs being granted right now, so a second ProcessReceipt call for the same purchase
-- (Roblox may retry while the first is still saving) waits instead of granting twice.
local inFlight: { [string]: boolean } = {}

local function ownsPass(player: Player, passId: number): boolean?
	for attempt = 1, RETRIES do
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
		end)
		if ok then
			return owns
		end
		if attempt < RETRIES then
			task.wait(attempt)
		else
			warn(`[MarketService] pass {passId} check failed for {player.UserId}: {owns}`)
		end
	end
	return nil
end

function MarketService.checkPasses(player: Player)
	for key, passId in Products.gamePasses do
		if Products.isEnabled(passId) and ownsPass(player, passId) then
			player:SetAttribute(PASS_ATTRIBUTES[key], true)
		end
	end
end

local function processReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local purchaseId = tostring(receipt.PurchaseId)
	local productKey = Products.productKey(receipt.ProductId)
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local session = player and DataService.get(player)

	if inFlight[purchaseId] then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local ready = player ~= nil and session ~= nil and session.persistent and CampService.isReady(player)
	local decision = ReceiptLedger.decide(if session then session.profile.receipts else {}, purchaseId, ready)
	if decision == "alreadyGranted" then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	elseif decision == "notReady" or productKey == nil or player == nil then
		if productKey == nil then
			warn(`[MarketService] unknown product {receipt.ProductId}; add it to Products.luau`)
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	inFlight[purchaseId] = true
	local amount = 0
	local ok, saved = pcall(function()
		amount = Economy.cashPackAmount(Economy.DEFAULT, CampService.incomePerMinute(player))
		return DataService.saveWith(player, function(profile)
			profile.cash += amount
			profile.receipts = ReceiptLedger.record(profile.receipts, purchaseId)
		end)
	end)
	inFlight[purchaseId] = nil

	if not ok then
		warn(`[MarketService] granting {purchaseId} failed: {saved}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not saved then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	CampService.notify(player, `Cash Pack: +{Format.cash(amount)}`)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MarketService.start()
	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(
		function(player: Player, passId: number, purchased: boolean)
			local key = Products.passKey(passId)
			if purchased and key then
				player:SetAttribute(PASS_ATTRIBUTES[key], true)
			end
		end
	)
end

return MarketService
