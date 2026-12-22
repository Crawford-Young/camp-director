--!strict
-- Game passes and the developer products (the Cash Pack and the Robux outfits of Shared.Outfits). Ownership is
-- checked here, never trusted from the client; passes show up as player attributes ("Cash2x", "HeadCounselor") that
-- CampService reads.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local Outfits = require(Shared:WaitForChild("Outfits") :: ModuleScript)
local PassCheck = require(Shared:WaitForChild("PassCheck") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local ReceiptLedger = require(Shared:WaitForChild("ReceiptLedger") :: ModuleScript)

local CampService = require(script.Parent:WaitForChild("CampService") :: ModuleScript)
local DataService = require(script.Parent:WaitForChild("DataService") :: ModuleScript)

local PASS_ATTRIBUTES: { [string]: string } = {
	cash2x = "Cash2x",
	headCounselor = "HeadCounselor",
}
local WARN_AT = 3 -- failed checks of one pass before a warning

local MarketService = {}

-- Purchase IDs being granted right now, so a second ProcessReceipt call for the same purchase
-- (Roblox may retry while the first is still saving) waits instead of granting twice.
local inFlight: { [string]: boolean } = {}

-- Sets the pass's attribute if the player owns it, retrying a failed check until Roblox answers, the player leaves
-- or the pass is bought this session. Yields.
local function checkPass(player: Player, attribute: string, passId: number)
	local owns = PassCheck.run({
		ask = function(): boolean
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
		end,
		wanted = function(): boolean
			return player.Parent ~= nil and not player:GetAttribute(attribute)
		end,
		wait = task.wait,
		failed = function(failures: number, message: string)
			if failures == WARN_AT then
				warn(`[MarketService] pass {passId} check failing for {player.UserId}, still retrying: {message}`)
			end
		end,
	})
	if owns then
		player:SetAttribute(attribute, true)
	end
end

-- Checks every pass at once, so one that keeps failing doesn't hold up the others.
function MarketService.checkPasses(player: Player)
	for key, passId in Products.gamePasses do
		if Products.isEnabled(passId) then
			task.spawn(checkPass, player, PASS_ATTRIBUTES[key], passId)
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

	-- An outfit product grants (and puts on) its outfit, never cash.
	local outfit = Outfits.get(Outfits.forProduct(productKey))
	if not outfit and productKey ~= "cashPack" then
		warn(`[MarketService] nothing grants product {productKey}; add it to processReceipt`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	inFlight[purchaseId] = true
	local amount = 0
	local ok, saved = pcall(function()
		if outfit then
			return DataService.saveWith(player, function(profile)
				profile.outfits = Outfits.grant(profile.outfits, outfit.id)
				profile.outfit = outfit.id
				profile.receipts = ReceiptLedger.record(profile.receipts, purchaseId)
			end)
		end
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
	if outfit then
		CampService.outfitsChanged(player)
		CampService.notify(player, `{outfit.name}: your counselors wear it now`)
	else
		CampService.notify(player, `Cash Pack: +{Format.cash(amount)}`)
	end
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
