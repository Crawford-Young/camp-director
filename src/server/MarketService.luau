--!strict
-- Game passes and the Cash Pack developer product. Ownership is checked here, never trusted from
-- the client; passes show up as player attributes (Products.passAttributes) that CampService reads: true or
-- false once Roblox has answered, nil until then.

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

local PASS_ATTRIBUTES: { [string]: string } = Products.passAttributes
local WARN_AT = 3 -- failed checks of one pass before a warning

local MarketService = {}

-- Purchase IDs being granted right now, so a second ProcessReceipt call for the same purchase
-- (Roblox may retry while the first is still saving) waits instead of granting twice.
local inFlight: { [string]: boolean } = {}

-- Sets the pass's attribute to whether the player owns it, retrying a failed check until Roblox answers, the player
-- leaves or the pass is bought this session. Yields.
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
	-- A buy that landed while the check was out wins over its "not owned".
	if owns ~= nil and player:GetAttribute(attribute) ~= true then
		player:SetAttribute(attribute, owns)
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
				local outfit = Outfits.forPass(key)
				if outfit then
					CampService.outfitBought(player, outfit)
				end
			end
		end
	)
end

return MarketService
