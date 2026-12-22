--!strict
-- The HUD: cash, income, rating, the camper list (missing campers first), a shop (the director's
-- only; a visitor sees whose camp they are visiting), notices, and the Head Counselor tracker beam.
-- It only displays server state and asks the server to act.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Fights = require(Shared:WaitForChild("Fights") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local Outfits = require(Shared:WaitForChild("Outfits") :: ModuleScript)
local PassCheck = require(Shared:WaitForChild("PassCheck") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local Seasons = require(Shared:WaitForChild("Seasons") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)
local Speed = require(Shared:WaitForChild("Speed") :: ModuleScript)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Buy = Remotes:WaitForChild("Buy") :: RemoteEvent
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent

local player = Players.LocalPlayer
local config = Economy.DEFAULT

local CREAM = Color3.fromRGB(255, 248, 231)
local INK = Color3.fromRGB(51, 40, 30)
local GREEN = Color3.fromRGB(39, 174, 96)
local RED = Color3.fromRGB(231, 76, 60)
local GOLD = Color3.fromRGB(241, 196, 15)
local ROBUX_BLUE = Color3.fromRGB(0, 162, 255)
local MUTED = Color3.fromRGB(150, 140, 128)

-- Building blocks ----------------------------------------------------------------------------

local function round(parent: GuiObject, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function pad(parent: GuiObject, pixels: number)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, pixels)
	padding.PaddingBottom = UDim.new(0, pixels)
	padding.PaddingLeft = UDim.new(0, pixels)
	padding.PaddingRight = UDim.new(0, pixels)
	padding.Parent = parent
end

local function list(parent: GuiObject, spacing: number)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, spacing)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = parent
	return layout
end

local function panel(name: string, parent: Instance): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = CREAM
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	round(frame, 12)
	pad(frame, 10)
	frame.Parent = parent
	return frame
end

local function text(parent: Instance, height: number, size: number, order: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, height)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextSize = size
	label.TextColor3 = INK
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.LayoutOrder = order
	label.Text = ""
	label.Parent = parent
	return label
end

local function button(parent: Instance, label: string, color: Color3, order: number, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 38)
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Font = Enum.Font.FredokaOne
	b.TextSize = 18
	b.TextColor3 = Color3.new(1, 1, 1)
	b.AutoButtonColor = true
	b.LayoutOrder = order
	b.Text = label
	round(b, 8)
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

local function attribute(name: string, default: number): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" then value else default
end

local function starText(stars: number): string
	local full = math.floor(stars)
	local half = stars - full >= 0.5
	return string.rep("★", full)
		.. (if half then "½" else "")
		.. string.rep("☆", 5 - full - (if half then 1 else 0))
end

-- Layout -------------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "CampHud"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local stats = panel("Stats", gui)
stats.Position = UDim2.fromOffset(12, 12)
stats.Size = UDim2.fromOffset(250, 186)
list(stats, 2)
local cashLabel = text(stats, 36, 32, 1)
local incomeLabel = text(stats, 22, 18, 2)
local starsLabel = text(stats, 26, 22, 3)
starsLabel.TextColor3 = Color3.fromRGB(196, 140, 0)
local campersLabel = text(stats, 22, 18, 4)
local seasonLabel = text(stats, 22, 16, 5)
local timeLabel = text(stats, 20, 16, 6)
local savingLabel = text(stats, 20, 14, 7)
savingLabel.TextColor3 = RED

local roster = panel("Campers", gui)
roster.AnchorPoint = Vector2.new(1, 0)
roster.Position = UDim2.new(1, -12, 0, 12)
roster.Size = UDim2.fromOffset(240, 300)
local rosterTitle = text(roster, 24, 20, 0)
rosterTitle.Text = "Campers"
local rows = Instance.new("ScrollingFrame")
rows.Position = UDim2.fromOffset(0, 28)
rows.Size = UDim2.new(1, 0, 1, -28)
rows.BackgroundTransparency = 1
rows.BorderSizePixel = 0
rows.ScrollBarThickness = 6
rows.AutomaticCanvasSize = Enum.AutomaticSize.Y
rows.CanvasSize = UDim2.new()
rows.Parent = roster
list(rows, 2)

local shop = panel("Shop", gui)
shop.AnchorPoint = Vector2.new(0.5, 1)
shop.Position = UDim2.new(0.5, 0, 1, -64)
shop.Size = UDim2.fromOffset(300, 380)
shop.Visible = false
local shopRows = Instance.new("ScrollingFrame")
shopRows.Size = UDim2.fromScale(1, 1)
shopRows.BackgroundTransparency = 1
shopRows.BorderSizePixel = 0
shopRows.ScrollBarThickness = 6
shopRows.AutomaticCanvasSize = Enum.AutomaticSize.Y
shopRows.CanvasSize = UDim2.new()
shopRows.Parent = shop
list(shopRows, 6)

local shopToggle = Instance.new("TextButton")
shopToggle.AnchorPoint = Vector2.new(0.5, 1)
shopToggle.Position = UDim2.new(0.5, 0, 1, -12)
shopToggle.Size = UDim2.fromOffset(160, 44)
shopToggle.BackgroundColor3 = GREEN
shopToggle.Font = Enum.Font.FredokaOne
shopToggle.TextSize = 24
shopToggle.TextColor3 = Color3.new(1, 1, 1)
shopToggle.Text = "Shop"
round(shopToggle, 10)
shopToggle.Parent = gui

-- Visitors can't buy: this banner takes the shop button's place.
local visitingLabel = Instance.new("TextLabel")
visitingLabel.AnchorPoint = Vector2.new(0.5, 1)
visitingLabel.Position = UDim2.new(0.5, 0, 1, -12)
visitingLabel.Size = UDim2.fromOffset(320, 44)
visitingLabel.BackgroundColor3 = CREAM
visitingLabel.BackgroundTransparency = 0.08
visitingLabel.Font = Enum.Font.FredokaOne
visitingLabel.TextSize = 20
visitingLabel.TextColor3 = INK
visitingLabel.Visible = false
round(visitingLabel, 10)
visitingLabel.Parent = gui

local toast = Instance.new("TextLabel")
toast.AnchorPoint = Vector2.new(0.5, 0)
toast.Position = UDim2.new(0.5, 0, 0, 12)
toast.Size = UDim2.fromOffset(460, 40)
-- A long notice (what a new season opens) wraps and the toast grows down to fit it.
toast.AutomaticSize = Enum.AutomaticSize.Y
toast.TextWrapped = true
pad(toast, 8)
toast.BackgroundColor3 = INK
toast.BackgroundTransparency = 0.15
toast.Font = Enum.Font.FredokaOne
toast.TextSize = 20
toast.TextColor3 = Color3.new(1, 1, 1)
toast.Visible = false
round(toast, 10)
toast.Parent = gui

-- Notices ------------------------------------------------------------------------------------

local toastSerial = 0
Notify.OnClientEvent:Connect(function(message: unknown)
	if type(message) ~= "string" then
		return
	end
	toastSerial += 1
	local mine = toastSerial
	toast.Text = message
	toast.Visible = true
	task.delay(3, function()
		if toastSerial == mine then
			toast.Visible = false
		end
	end)
end)

-- Shop ---------------------------------------------------------------------------------------

local function ownedActivities(): { [string]: boolean }
	local owned = {}
	local raw = player:GetAttribute("Activities")
	if type(raw) == "string" then
		for id in string.gmatch(raw, "[^,]+") do
			owned[id] = true
		end
	end
	return owned
end

-- The level of each owned cabin slot, in slot order.
local function cabinLevels(): { number }
	local levels = {}
	local raw = player:GetAttribute("CabinLevels")
	if type(raw) == "string" then
		for level in string.gmatch(raw, "%d+") do
			table.insert(levels, tonumber(level) :: number)
		end
	end
	return levels
end

local packButton: TextButton? = nil
-- New Season wipes the camp, so the shop button needs a second tap within 4 seconds.
local rebirthArmedAt = -math.huge

-- Outfits: owned ids from the server's Outfits attribute (free and season-earned ones included).
local function ownedOutfits(): { [string]: boolean }
	local owned = {}
	local raw = player:GetAttribute("Outfits")
	if type(raw) == "string" then
		for id in string.gmatch(raw, "[^,]+") do
			owned[id] = true
		end
	end
	return owned
end

local function rgb(colour: { number }): Color3
	return Color3.fromRGB(colour[1], colour[2], colour[3])
end

-- The outfit shown on the preview rig (the hovered or tapped row; the worn one until then) and its viewport.
local previewId: string? = nil
local preview: ViewportFrame? = nil
-- Robux prices by game pass id, fetched once.
local robuxPrices: { [number]: number } = {}

-- Puts a clone of the server's preview rig for `id` (ReplicatedStorage.OutfitPreviews) in the viewport, facing it.
local function showPreview(id: string)
	previewId = id
	local frame = preview
	if not frame or not frame.Parent then
		return
	end
	for _, child in frame:GetChildren() do
		if child:IsA("Model") or child:IsA("Camera") then
			child:Destroy()
		end
	end
	local folder = ReplicatedStorage:FindFirstChild("OutfitPreviews")
	local source = folder and folder:FindFirstChild(id)
	if not (source and source:IsA("Model")) then
		return
	end
	local model = source:Clone()
	model.Parent = frame
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	local box, size = model:GetBoundingBox()
	local root = model.PrimaryPart
	local front = if root then root.CFrame.LookVector else -Vector3.zAxis
	local distance = size.Y / 2 / math.tan(math.rad(camera.FieldOfView / 2)) * 1.15
	camera.CFrame = CFrame.lookAt(box.Position + front * distance, box.Position)
	camera.Parent = frame
	frame.CurrentCamera = camera
end

-- Shows a game pass's price on its button once MarketplaceService answers, asking again after a failed call for as long
-- as the button is there.
local function showRobuxPrice(passId: number, b: TextButton)
	local known = robuxPrices[passId]
	if known then
		b.Text = `R$ {known}`
		return
	end
	b.Text = "Robux"
	task.spawn(function()
		local failures = 0
		local ok, info: any
		repeat
			if failures > 0 then
				task.wait(PassCheck.delay(failures))
			end
			ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(passId, Enum.InfoType.GamePass)
			end)
			failures += 1
		until ok or not b.Parent
		local price = ok and type(info) == "table" and info.PriceInRobux
		if type(price) == "number" then
			robuxPrices[passId] = price
			if b.Parent then
				b.Text = `R$ {price}`
			end
		end
	end)
end

local function rebuildShop()
	for _, child in shopRows:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local levels = cabinLevels()
	local cabins = #levels
	local counselors = attribute("Counselors", 0)
	local rebirths = attribute("Rebirths", 0)
	local order = 0
	local function add(label: string, color: Color3, onClick: () -> ()): TextButton
		order += 1
		return button(shopRows, label, color, order, onClick)
	end

	-- The season: its name, what of its tier is still unbought, what the next opens (the server's SeasonPlan).
	local plan = player:GetAttribute("SeasonPlan")
	if type(plan) == "string" and plan ~= "" then
		order += 1
		local label = text(shopRows, 0, 15, order)
		label.AutomaticSize = Enum.AutomaticSize.Y
		label.TextWrapped = true
		label.Text = plan
	end

	-- Only what this season can buy is listed: anything locked to a later season is hidden.
	if Economy.canAddCabin(config, cabins, rebirths) then
		local name, more = Seasons.siteName(Seasons.CABIN_SLOTS[cabins + 1]), Economy.beds(config, cabins + 1, 1)
		add(`{name} (+{more} campers)  {Format.cash(Economy.cabinCost(config, cabins))}`, GREEN, function()
			Buy:FireServer("cabin")
		end)
	end
	for slot, level in levels do
		if Economy.canUpgrade(config, levels, slot, rebirths) then
			local more = Economy.beds(config, slot, level + 1) - Economy.beds(config, slot, level)
			add(
				`{Seasons.siteName(Seasons.CABIN_SLOTS[slot])} level {level + 1} (+{more} campers)  {Format.cash(
					Economy.upgradeCost(config, level)
				)}`,
				GREEN,
				function()
					Buy:FireServer("upgrade", slot)
				end
			)
		end
	end
	if
		Economy.canHire(
			config,
			counselors,
			Economy.capacity(config, levels),
			player:GetAttribute("HeadCounselor") == true
		)
	then
		add(
			`Counselor (watches {config.counselorSupervises})  {Format.cash(
				Economy.counselorCost(config, counselors, rebirths)
			)}`,
			GREEN,
			function()
				Buy:FireServer("counselor")
			end
		)
	end
	local owned = ownedActivities()
	for _, activity in Economy.ACTIVITIES do
		if not owned[activity.id] and Seasons.open(Sites.activitySite(activity.id) :: string, rebirths) then
			add(`{activity.name} ({activity.need})  {Format.cash(activity.cost)}`, GREEN, function()
				Buy:FireServer("activity", activity.id)
			end)
		end
	end
	local shoes = Speed.DEFAULT
	local _, refusal = Speed.canBuyShoes(
		shoes,
		attribute("Cash", 0),
		player:GetAttribute("TrailRunner") == true,
		player:GetAttribute("TrailShoes") == true
	)
	if refusal == nil or refusal == "cash" then
		add(
			`Trail Shoes: walk {math.round(shoes.shoesBonus * 100)}% faster  {Format.cash(shoes.shoesCost)}`,
			GREEN,
			function()
				Buy:FireServer("shoes")
			end
		)
	end
	local season: TextButton
	season = add(`New Season  {Format.cash(Economy.rebirthCost(config, rebirths))}`, GOLD, function()
		if os.clock() - rebirthArmedAt < 4 then
			rebirthArmedAt = -math.huge
			Buy:FireServer("rebirth")
		else
			rebirthArmedAt = os.clock()
			season.Text = `Tap again: resets your camp for +{math.round(config.rebirthBonus * 100)}% income`
		end
	end)

	local passes = Products.gamePasses
	if Products.isEnabled(passes.cash2x) and player:GetAttribute("Cash2x") ~= true then
		add("2x Cash (game pass)", ROBUX_BLUE, function()
			MarketplaceService:PromptGamePassPurchase(player, passes.cash2x)
		end)
	end
	if Products.isEnabled(passes.headCounselor) and player:GetAttribute("HeadCounselor") ~= true then
		add("Head Counselor + tracker (game pass)", ROBUX_BLUE, function()
			MarketplaceService:PromptGamePassPurchase(player, passes.headCounselor)
		end)
	end
	if Products.canOffer(passes.trailRunner, player:GetAttribute("TrailRunner")) then
		add(`Trail Runner: walk {math.round(shoes.passBonus * 100)}% faster (game pass)`, ROBUX_BLUE, function()
			MarketplaceService:PromptGamePassPurchase(player, passes.trailRunner)
		end)
	end
	local pack = Products.developerProducts.cashPack
	packButton = nil
	if Products.isEnabled(pack) then
		local amount = Economy.cashPackAmount(config, attribute("IncomePerMinute", 0))
		packButton = add(`Cash Pack: {Format.cash(amount)}`, ROBUX_BLUE, function()
			MarketplaceService:PromptProductPurchase(player, pack)
		end)
	end

	-- Outfits, in catalog order, over a preview rig of the hovered (or tapped) one. Every outfit is a direct
	-- purchase with its price shown; a Robux one is hidden until its game pass exists, and not for sale until Roblox
	-- has said the player doesn't own it.
	order += 1
	local heading = text(shopRows, 24, 20, order)
	heading.Text = "Counselor outfits"
	order += 1
	local viewport = Instance.new("ViewportFrame")
	viewport.Size = UDim2.new(1, 0, 0, 150)
	viewport.BackgroundColor3 = Color3.fromRGB(236, 226, 204)
	viewport.BorderSizePixel = 0
	viewport.LayoutOrder = order
	round(viewport, 8)
	viewport.Parent = shopRows
	preview = viewport
	local wardrobe = ownedOutfits()
	local wornAttribute = player:GetAttribute("Outfit")
	local worn = if type(wornAttribute) == "string" then wornAttribute else Outfits.DEFAULT
	local passIds = Products.gamePasses :: { [string]: number }
	local passAttributes = Products.passAttributes :: { [string]: string }
	for _, outfit in Outfits.CATALOG do
		local how = outfit.how
		local state = Outfits.state(wardrobe, worn, outfit.id)
		local passId = if how.kind == "robux" then passIds[how.pass] or 0 else 0
		local offered = how.kind == "robux" and Products.canOffer(passId, player:GetAttribute(passAttributes[how.pass]))
		if state == nil or (state == "robux" and not Products.isEnabled(passId)) then
			continue
		end
		order += 1
		local row = Instance.new("TextButton")
		row.Size = UDim2.new(1, 0, 0, 38)
		row.BackgroundTransparency = 1
		row.AutoButtonColor = false
		row.Text = ""
		row.LayoutOrder = order
		row.Parent = shopRows
		row.MouseEnter:Connect(function()
			showPreview(outfit.id)
		end)
		row.Activated:Connect(function()
			showPreview(outfit.id)
		end)
		for i, colour in { outfit.shirt, outfit.shorts } do
			local swatch = Instance.new("Frame")
			swatch.Position = UDim2.fromOffset((i - 1) * 14, 4)
			swatch.Size = UDim2.fromOffset(14, 30)
			swatch.BackgroundColor3 = rgb(colour)
			swatch.BorderSizePixel = 0
			swatch.Parent = row
		end
		local name = text(row, 38, 16, 0)
		name.Position = UDim2.fromOffset(34, 0)
		name.Size = UDim2.new(1, -34 - 96, 1, 0)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		name.Text = outfit.name
		local label, color, onClick = "", MUTED, function() end
		if state == "wearing" then
			label = "Wearing"
		elseif state == "wear" then
			label, color = "Wear", GREEN
			onClick = function()
				showPreview(outfit.id)
				Buy:FireServer("wear", outfit.id)
			end
		elseif state == "cash" and how.kind == "cash" then
			label, color = Format.cash(how.price), GREEN
			onClick = function()
				showPreview(outfit.id)
				Buy:FireServer("outfit", outfit.id)
			end
		elseif state == "season" and how.kind == "season" then
			label = `Season {how.season}`
		elseif state == "robux" and not offered then
			label = "Checking"
		elseif state == "robux" then
			color = ROBUX_BLUE
			onClick = function()
				showPreview(outfit.id)
				MarketplaceService:PromptGamePassPurchase(player, passId)
			end
		end
		local action = button(row, label, color, 0, onClick)
		action.AnchorPoint = Vector2.new(1, 0)
		action.Position = UDim2.fromScale(1, 0)
		action.Size = UDim2.new(0, 92, 1, 0)
		action.TextSize = 16
		action.AutoButtonColor = color ~= MUTED
		if state == "robux" and offered then
			showRobuxPrice(passId, action)
		end
	end
	showPreview(previewId or worn)
end

shopToggle.Activated:Connect(function()
	shop.Visible = not shop.Visible
	if shop.Visible then
		rebuildShop()
	end
end)

for _, name in
	{
		"CabinLevels",
		"Counselors",
		"Rebirths",
		"Activities",
		"Cash2x",
		"HeadCounselor",
		"OutfitCampChef",
		"OutfitHeadGold",
		"TrailRunner",
		"TrailShoes",
		"SeasonPlan",
		"Outfit",
		"Outfits",
	}
do
	player:GetAttributeChangedSignal(name):Connect(function()
		if shop.Visible then
			rebuildShop()
		end
	end)
end

-- Role: the director buys, a visitor sees whose camp this is. Promotion flips it live.
local function applyRole()
	local visiting = player:GetAttribute("Role") == "visitor"
	if visiting then
		shop.Visible = false
		local director = player:GetAttribute("Director")
		local whose = if type(director) == "string" and director ~= "" then `{director}'s camp` else "the camp"
		visitingLabel.Text = `Visiting {whose}`
	end
	shopToggle.Visible = not visiting
	visitingLabel.Visible = visiting
end

player:GetAttributeChangedSignal("Role"):Connect(applyRole)
player:GetAttributeChangedSignal("Director"):Connect(applyRole)
applyRole()

-- Camper list and tracker --------------------------------------------------------------------

local function campersFolder(): Instance?
	local camp = Workspace:FindFirstChild("Camp")
	return camp and camp:FindFirstChild("Campers") or nil
end

local function refreshRoster(folder: Instance?)
	for _, child in rows:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	if not folder then
		return
	end
	for _, camper in folder:GetChildren() do
		local missing = camper:GetAttribute("Missing") == true
		local status = camper:GetAttribute("Status")
		-- Mood and fights (Shared.Fights): fighting campers list right after the missing ones, flagged the same way.
		local mood = camper:GetAttribute("Mood")
		local state = camper:GetAttribute("FightState")
		local fightState: Fights.FightState? = if state == "fighting" or state == "coolingOff" then state else nil
		local fighting = fightState == "fighting"
		local feeling = Fights.label(if type(mood) == "number" then mood else Fights.START, fightState)
		-- The need it is lowest on, once that is low (Timetable.feeling): hungry, tired or bored.
		local lacking = camper:GetAttribute("Feeling")
		local row = text(rows, 20, 15, if missing then 0 elseif fighting then 1 else 2)
		row.TextColor3 = if missing or fighting then RED else INK
		-- The mood comes before the status: the row is cut off at the end, and a status can be longer than it.
		local mark = if missing or fighting then "! " else ""
		local lack = if type(lacking) == "string" then `, {lacking}` else ""
		row.Text = `{mark}{camper.Name} ({feeling}{lack}): {if type(status) == "string" then status else ""}`
		row.TextTruncate = Enum.TextTruncate.AtEnd
	end
end

-- Head Counselor: a beam from the player to the nearest missing camper. The beam and its two
-- attachments are rebuilt whenever either end changes, because the server destroys camper bodies
-- (and respawns destroy characters) and a destroyed instance can't be re-parented.
local tracker: { beam: Beam, from: BasePart, to: BasePart }? = nil

local function dropTracker()
	if tracker then
		tracker.beam.Attachment0:Destroy()
		tracker.beam.Attachment1:Destroy()
		tracker.beam:Destroy()
		tracker = nil
	end
end

local function refreshTracker(folder: Instance?)
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if player:GetAttribute("HeadCounselor") ~= true or not folder or not (hrp and hrp:IsA("BasePart")) then
		dropTracker()
		return
	end
	local nearest: BasePart? = nil
	local best = math.huge
	for _, camper in folder:GetChildren() do
		local body = camper:FindFirstChild("Body")
		if camper:GetAttribute("Missing") == true and body and body:IsA("BasePart") then
			local distance = (body.Position - hrp.Position).Magnitude
			if distance < best then
				best, nearest = distance, body
			end
		end
	end
	if not nearest then
		dropTracker()
		return
	end
	if tracker and tracker.from == hrp and tracker.to == nearest and tracker.beam.Parent then
		return
	end
	dropTracker()
	local from = Instance.new("Attachment")
	from.Parent = hrp
	local to = Instance.new("Attachment")
	to.Parent = nearest
	local beam = Instance.new("Beam")
	beam.Color = ColorSequence.new(GOLD)
	beam.Width0 = 0.4
	beam.Width1 = 0.4
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Attachment0 = from
	beam.Attachment1 = to
	beam.Parent = hrp
	tracker = { beam = beam, from = hrp, to = nearest }
end

-- Main loop ----------------------------------------------------------------------------------

while true do
	local cash = attribute("Cash", 0)
	cashLabel.Text = Format.cash(cash)
	incomeLabel.Text = `+{Format.cash(attribute("IncomePerMinute", 0))} / min`
	local stars = attribute("Stars", 0)
	starsLabel.Text = `{starText(stars)}  {stars}`
	local missing = attribute("Missing", 0)
	-- Campers waiting in their cars for a bed; the line has room for one count, and a missing camper comes first.
	local waiting = attribute("Waiting", 0)
	campersLabel.Text = `Campers {attribute("Campers", 0)}/{attribute("Capacity", 0)}`
		.. (if missing > 0 then `  ·  {missing} missing!` elseif waiting > 0 then `  ·  {waiting} waiting` else "")
	campersLabel.TextColor3 = if missing > 0 then RED else INK
	local rebirths = attribute("Rebirths", 0)
	seasonLabel.Text = `Season {rebirths + 1}  ·  income x{Economy.incomeMultiplier(
		config,
		rebirths,
		player:GetAttribute("Cash2x") == true
	)}`
	-- The camp's time and block of the day, the same for everyone (server DayClock).
	local campTime = Workspace:GetAttribute("CampTime")
	timeLabel.Text = if type(campTime) == "string" then campTime else ""
	savingLabel.Text = if player:GetAttribute("Saving") == false then "Progress is not saving" else ""

	local folder = campersFolder()
	local ok, err = pcall(function()
		refreshRoster(folder)
		refreshTracker(folder)
	end)
	if not ok then
		tracker = nil
		warn(`[CampHud] refresh failed: {err}`)
	end
	if packButton and packButton.Parent then
		packButton.Text = `Cash Pack: {Format.cash(Economy.cashPackAmount(config, attribute("IncomePerMinute", 0)))}`
	end
	task.wait(0.5)
end
