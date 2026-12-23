--!strict
-- Game passes and the Cash Pack developer product. Ownership is always Roblox's answer, never the word of a purchase
-- prompt or the client; passes show up as player attributes (Products.passAttributes) that CampService reads: true or
-- false once Roblox has answered, nil until then.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local Outfits = require(Shared:WaitForChild("Outfits") :: ModuleScript)
local PassCheck = require(Shared:WaitForChild("PassCheck") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local ReceiptLedger = require(Shared:WaitForChild("ReceiptLedger") :: ModuleScript)

local CampService = require(script.Parent:WaitForChild("CampService") :: ModuleScript)
local DataService = require(script.Parent:WaitForChild("DataService") :: ModuleScript)

local PASS_ATTRIBUTES: { [string]: string } = Products.passAttributes
local WARN_AT = 3 -- failed checks of one pass before a warning
local CONFIRM_ANSWERS = 8 -- "not owned" answers before a purchase isn't believed: 2 minutes of asking (PassCheck.delay)

local MarketService = {}

-- Purchase IDs being granted right now, so a second ProcessReceipt call for the same purchase
-- (Roblox may retry while the first is still saving) waits instead of granting twice.
local inFlight: { [string]: boolean } = {}

-- Passes whose purchase is being confirmed, by player.
local confirming: { [Player]: { [string]: boolean } } = {}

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

-- Gives the pass `key` to a player whose purchase prompt closed as bought, once Roblox says they own it. The prompt's
-- own word isn't enough: it may come from their client. Roblox can take a moment to know, so "not owned" is asked again
-- for a while. Yields.
local function confirmPass(player: Player, key: string, passId: number)
	local pending = confirming[player] or {}
	if pending[key] then
		return
	end
	confirming[player] = pending
	pending[key] = true
	local denied = 0
	local owns = PassCheck.run({
		ask = function(): boolean
			if not MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId) then
				denied += 1
				error("not owned yet")
			end
			return true
		end,
		wanted = function(): boolean
			return player.Parent ~= nil and denied < CONFIRM_ANSWERS
		end,
		wait = function(seconds: number)
			if denied < CONFIRM_ANSWERS then
				task.wait(seconds)
			end
		end,
		failed = function(failures: number, message: string)
			if failures == 1 then
				CampService.notify(player, "Roblox is confirming your purchase: it starts working in a moment")
			elseif failures == WARN_AT then
				warn(`[MarketService] pass {passId} bought by {player.UserId} isn't confirmed, still asking: {message}`)
			end
		end,
	})
	pending[key] = nil
	if next(pending) == nil then
		confirming[player] = nil
	end
	if player.Parent == nil then
		return
	elseif not owns then
		CampService.notify(player, "Roblox hasn't confirmed that purchase. If you bought it, it works when you rejoin")
		return
	end
	player:SetAttribute(PASS_ATTRIBUTES[key], true)
	local outfit = Outfits.forPass(key)
	if outfit then
		CampService.outfitBought(player, outfit)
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
		amount = CampService.cashPackAmount(player)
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
				confirmPass(player, key, passId)
			end
		end
	)
end

return MarketService
