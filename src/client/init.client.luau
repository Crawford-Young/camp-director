--!strict
-- The HUD: cash, income, rating, the camp's team, the camper list (missing campers first), a shop, notices, and the
-- Head Counselor tracker beam. Staff also see their own pay, and buy for the camp only while the director lets them.
-- The shop's outfits have a card with a turning counselor in the picked one. A button mutes the game's sounds for this
-- player alone.
-- It only displays server state (the camp's in CampState, the player's own in their attributes) and asks the server to
-- act.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Fights = require(Shared:WaitForChild("Fights") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local HudLayout = require(Shared:WaitForChild("HudLayout") :: ModuleScript)
local Outfits = require(Shared:WaitForChild("Outfits") :: ModuleScript)
local PassCheck = require(Shared:WaitForChild("PassCheck") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local Seasons = require(Shared:WaitForChild("Seasons") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)
local Speed = require(Shared:WaitForChild("Speed") :: ModuleScript)

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Buy = Remotes:WaitForChild("Buy") :: RemoteEvent
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent

-- The running camp's figures and team, as attributes (CampService).
local CampState = ReplicatedStorage:WaitForChild("CampState")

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

local function panel(name: string, parent: Instance, padding: number?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = CREAM
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	round(frame, 12)
	pad(frame, padding or 10)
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

-- A number of the camp's or the player's own, 0 until the server has set it.
local function number(of: Instance, name: string): number
	local value = of:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

-- The Cash Pack button, with what it pays once the player's save is open.
local function packText(): string
	local amount = number(player, "CashPack")
	return if amount > 0 then `Cash Pack: {Format.cash(amount)}` else "Cash Pack"
end

local function isDirector(): boolean
	return player:GetAttribute("Role") == "director"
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

-- The left column: the camp's figures over its team, each as tall as its lines.
local column = Instance.new("Frame")
column.Name = "Left"
column.AutomaticSize = Enum.AutomaticSize.Y
column.BackgroundTransparency = 1
column.Parent = gui
list(column, 8)

local stats = panel("Stats", column)
stats.LayoutOrder = 1
stats.Size = UDim2.fromScale(1, 0)
stats.AutomaticSize = Enum.AutomaticSize.Y
list(stats, 2)
local cashLabel = text(stats, 36, 32, 1)
local incomeLabel = text(stats, 22, 18, 2)
local starsLabel = text(stats, 26, 22, 3)
starsLabel.TextColor3 = Color3.fromRGB(196, 140, 0)
local campersLabel = text(stats, 22, 18, 4)
local seasonLabel = text(stats, 22, 16, 5)
local timeLabel = text(stats, 20, 16, 6)
-- Staff only: the player's own cash and pay, saved for their own camp.
local ownLabel = text(stats, 22, 16, 7)
ownLabel.TextColor3 = GREEN
local savingLabel = text(stats, 20, 14, 8)
savingLabel.TextColor3 = RED
savingLabel.Text = "Progress is not saving"

local team = panel("Team", column)
team.LayoutOrder = 2
team.Size = UDim2.fromScale(1, 0)
team.AutomaticSize = Enum.AutomaticSize.Y
list(team, 4)
local roleLabel = text(team, 0, 18, 1)
local staffLabel = text(team, 0, 15, 2)
for _, label in { roleLabel, staffLabel } do
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.TextWrapped = true
end
-- The director's switch; the server checks who pressed it.
local staffSpend = button(team, "", MUTED, 3, function()
	Buy:FireServer("staffSpend", CampState:GetAttribute("StaffCanSpend") ~= true)
end)
staffSpend.Size = UDim2.new(1, 0, 0, 32)
staffSpend.TextSize = 16

local roster = panel("Campers", gui)
-- The list folds down to its title, so it needn't cover what stands behind it, and is only as tall as its rows.
local rosterOpen = true
local rows = Instance.new("ScrollingFrame")
local rosterTitle = Instance.new("TextButton")
rosterTitle.Name = "Fold"
rosterTitle.Size = UDim2.new(1, 0, 0, HudLayout.ROSTER_TITLE)
rosterTitle.BackgroundTransparency = 1
rosterTitle.Font = Enum.Font.FredokaOne
rosterTitle.TextSize = 20
rosterTitle.TextColor3 = INK
rosterTitle.TextXAlignment = Enum.TextXAlignment.Left
rosterTitle.Parent = roster
-- Puts a piece where HudLayout has it for this screen.
local function place(piece: GuiObject, rect: HudLayout.Rect)
	piece.Position = UDim2.fromOffset(rect.x, rect.y)
	piece.Size = UDim2.fromOffset(rect.width, rect.height)
end

-- Roblox shows its touch controls while touch is the input in use.
local function touching(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

local function fitRoster(count: number)
	local open = rosterOpen and count > 0
	rosterTitle.Text = if rosterOpen then "Campers  –" else "Campers  +"
	rows.Visible = open
	local screen = gui.AbsoluteSize
	place(roster, HudLayout.roster(screen.X, screen.Y, touching(), if open then count else 0))
end
local rosterCount = 0
rosterTitle.Activated:Connect(function()
	rosterOpen = not rosterOpen
	fitRoster(rosterCount)
end)
rows.Position = UDim2.fromOffset(0, HudLayout.ROSTER_TITLE)
rows.Size = UDim2.new(1, 0, 1, -HudLayout.ROSTER_TITLE)
rows.BackgroundTransparency = 1
rows.BorderSizePixel = 0
rows.ScrollBarThickness = 6
rows.AutomaticCanvasSize = Enum.AutomaticSize.Y
rows.CanvasSize = UDim2.new()
rows.Parent = roster
list(rows, HudLayout.ROSTER_GAP)

local shop = panel("Shop", gui)
shop.Visible = false
shop.ZIndex = 2 -- over the camper list, which the shop's outfits can reach
shop.BackgroundTransparency = 0 -- so nothing under it reads through
local shopRows = Instance.new("ScrollingFrame")
shopRows.Size = UDim2.fromScale(1, 1)
shopRows.BackgroundTransparency = 1
shopRows.BorderSizePixel = 0
shopRows.ScrollBarThickness = 6
shopRows.AutomaticCanvasSize = Enum.AutomaticSize.Y
shopRows.CanvasSize = UDim2.new()
shopRows.Parent = shop
list(shopRows, 6)

-- The picked outfit's counselor and button, pinned beside the shop's outfits (HudLayout.wardrobe).
local card = panel("OutfitCard", gui, 0)
card.Visible = false
card.ZIndex = 2
card.BackgroundTransparency = 0
local figure = Instance.new("ViewportFrame")
figure.Name = "Figure"
figure.BackgroundColor3 = Color3.fromRGB(236, 226, 204)
figure.BorderSizePixel = 0
round(figure, 8)
figure.Parent = card
local function cardLine(name: string, size: number): TextLabel
	local label = text(card, 0, size, 0)
	label.Name = name
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Center
	return label
end
local cardName = cardLine("OutfitName", 15)
local cardHow = cardLine("How", 12) -- one line in the narrowest card

local shopToggle = Instance.new("TextButton")
shopToggle.BackgroundColor3 = GREEN
shopToggle.Font = Enum.Font.FredokaOne
shopToggle.TextSize = 24
shopToggle.TextColor3 = Color3.new(1, 1, 1)
shopToggle.Text = "Shop"
round(shopToggle, 10)
shopToggle.Parent = gui

local toast = Instance.new("TextLabel")
-- A long notice (what a new season opens) wraps and the toast grows down to fit it.
toast.AutomaticSize = Enum.AutomaticSize.Y
toast.TextWrapped = true
toast.ZIndex = 3 -- over the shop, and the test panel, which is at the top on a low screen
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
	local raw = CampState:GetAttribute("Activities")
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
	local raw = CampState:GetAttribute("CabinLevels")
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

-- Outfits: owned ids from CampState's Outfits (free and season-earned ones included).
local function ownedOutfits(): { [string]: boolean }
	local owned = {}
	local raw = CampState:GetAttribute("Outfits")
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

-- Robux prices by game pass id, fetched once.
local robuxPrices: { [number]: number } = {}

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

type Add = (label: string, color: Color3, onClick: () -> ()) -> TextButton

-- What the camp can buy now. Each button names the one thing it shows (a slot, a level, a number), so a second tap on
-- it buys nothing more. Anything locked to a later season is hidden.
local function addCampRows(add: Add)
	local levels = cabinLevels()
	local cabins = #levels
	if cabins == 0 then
		return -- no camp is open yet
	end
	local counselors = number(CampState, "Counselors")
	local rebirths = number(CampState, "Rebirths")
	if Economy.canAddCabin(config, cabins, rebirths) then
		local name, more = Seasons.siteName(Seasons.CABIN_SLOTS[cabins + 1]), Economy.beds(config, cabins + 1, 1)
		add(`{name} (+{more} campers)  {Format.cash(Economy.cabinCost(config, cabins))}`, GREEN, function()
			Buy:FireServer("cabin", cabins + 1)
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
					Buy:FireServer("upgrade", slot, level + 1)
				end
			)
		end
	end
	if CampState:GetAttribute("CanHire") == true then
		add(
			`Counselor (watches {config.counselorSupervises})  {Format.cash(
				Economy.counselorCost(config, counselors, rebirths)
			)}`,
			GREEN,
			function()
				Buy:FireServer("counselor", counselors + 1)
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
end

-- The New Season, the director's alone.
local function addSeasonRow(add: Add)
	local rebirths = number(CampState, "Rebirths")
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
end

-- What is the player's own, whatever their role: Trail Shoes, game passes and the Cash Pack.
local function addOwnRows(add: Add)
	local shoes = Speed.DEFAULT
	local _, refusal = Speed.canBuyShoes(
		shoes,
		if isDirector() then number(CampState, "Cash") else number(player, "OwnCash"),
		player:GetAttribute("TrailRunner") == true,
		player:GetAttribute("TrailShoes") == true
	)
	-- None are for sale until Roblox has said whether the player owns the faster pass.
	local checking = Products.isEnabled(Products.gamePasses.trailRunner) and player:GetAttribute("TrailRunner") == nil
	if not checking and (refusal == nil or refusal == "cash") then
		add(
			`Trail Shoes: walk {math.round(shoes.shoesBonus * 100)}% faster  {Format.cash(shoes.shoesCost)}`,
			GREEN,
			function()
				Buy:FireServer("shoes")
			end
		)
	end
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
	if Products.isEnabled(pack) then
		packButton = add(packText(), ROBUX_BLUE, function()
			MarketplaceService:PromptProductPurchase(player, pack)
		end)
	end
end

-- The counselors' wardrobe -----------------------------------------------------------------

-- Which of the shop's two pages is up: what the camp and player can buy, or the counselors' outfits.
local shopPage: "camp" | "outfits" = "camp"
-- The outfit tapped; the worn one shows until then.
local picked: string? = nil
-- A page's buy buttons do nothing just after it is turned to: a double tap on the button that turned to it lands on them.
local OPENING = 0.4
local armed = false
local openings = 0
-- Where the ordinary page was scrolled to, kept while the shop is closed or on the outfits.
local campScroll = Vector2.new()
-- The camp's cash on the outfits page, which covers the HUD's own on a small screen.
local pageCash: TextLabel? = nil

local function wornId(): string
	local worn = CampState:GetAttribute("Outfit")
	return if type(worn) == "string" then worn else Outfits.DEFAULT
end

-- The state of `outfit`'s row; nil for one the shop leaves out, a Robux one whose game pass doesn't exist yet.
local function listed(outfit: Outfits.Outfit): string?
	local state = Outfits.state(ownedOutfits(), wornId(), outfit.id)
	local how = outfit.how
	if state == "robux" and how.kind == "robux" then
		local passIds = Products.gamePasses :: { [string]: number }
		if not Products.isEnabled(passIds[how.pass] or 0) then
			return nil
		end
	end
	return state
end

local function howText(outfit: Outfits.Outfit, state: string): string
	local how = outfit.how
	if state == "wearing" then
		return "Wearing now"
	elseif state == "wear" then
		return "Owned"
	elseif how.kind == "cash" then
		return `Costs {Format.cash(how.price)}`
	elseif how.kind == "season" then
		return `Earned in Season {how.season}`
	end
	return "Game pass (Robux)"
end

-- What an outfit's button says and does, the same in its row and on the card. `first` runs before the request.
local function outfitButton(parent: Instance, outfit: Outfits.Outfit, state: string, first: () -> ()): TextButton
	local how = outfit.how
	local passId = 0
	local offered = false
	if how.kind == "robux" then
		local passIds = Products.gamePasses :: { [string]: number }
		local passAttributes = Products.passAttributes :: { [string]: string }
		passId = passIds[how.pass] or 0
		-- Not for sale until Roblox has said the player doesn't own it.
		offered = Products.canOffer(passId, player:GetAttribute(passAttributes[how.pass]))
	end
	local label, color, request = "", MUTED, nil :: (() -> ())?
	if state == "wearing" then
		label = "Wearing"
	elseif state == "wear" then
		label, color = "Wear", GREEN
		request = function()
			Buy:FireServer("wear", outfit.id)
		end
	elseif state == "cash" and how.kind == "cash" then
		label, color = Format.cash(how.price), GREEN
		request = function()
			Buy:FireServer("outfit", outfit.id)
		end
	elseif state == "season" and how.kind == "season" then
		label = `Season {how.season}`
	elseif state == "robux" and not offered then
		label = "Checking"
	elseif state == "robux" then
		color = ROBUX_BLUE
		request = function()
			MarketplaceService:PromptGamePassPurchase(player, passId)
		end
	end
	local action = button(parent, label, color, 0, function()
		first()
		if request and armed then
			request()
		end
	end)
	action.TextSize = 16
	action.AutoButtonColor = color ~= MUTED
	if state == "robux" and offered then
		showRobuxPrice(passId, action)
	end
	return action
end

-- The card's counselor: a clone of the server's preview rig (ReplicatedStorage.OutfitPreviews), and the camera that
-- goes round it once in TURN_SECONDS while the card shows.
local TURN_SECONDS = 8
local FIELD_OF_VIEW = 30
local shownId: string? = nil
local rig: Model? = nil
local angle = 0
local spin: RBXScriptConnection? = nil
local action: TextButton? = nil

local function dropRig()
	for _, child in figure:GetChildren() do
		if child:IsA("Model") or child:IsA("Camera") then
			child:Destroy()
		end
	end
	rig = nil
end

-- Looks at the rig from `angle` round its front, far enough off to fit all of it in the viewport.
local function aim()
	local model, camera = rig, figure.CurrentCamera
	if not model or not camera then
		return
	end
	local box, size = model:GetBoundingBox()
	local radius = math.sqrt(size.X * size.X + size.Z * size.Z) / 2
	local aspect = figure.Size.X.Offset / math.max(1, figure.Size.Y.Offset)
	local half = math.tan(math.rad(FIELD_OF_VIEW / 2))
	local distance = math.max(size.Y / 2 / half, radius / (half * math.max(0.1, aspect))) * 1.15 + radius
	local front = (model.PrimaryPart :: BasePart).CFrame.LookVector
	local way = CFrame.Angles(0, angle, 0):VectorToWorldSpace(front)
	camera.CFrame = CFrame.lookAt(box.Position + way * distance, box.Position)
end

-- Puts the rig for `shownId` in the viewport, once it is there with its parts: it may still be on its way.
local function loadRig()
	local folder = ReplicatedStorage:FindFirstChild("OutfitPreviews")
	local source = folder and shownId and folder:FindFirstChild(shownId)
	if not (source and source:IsA("Model") and source.PrimaryPart) then
		return
	end
	local model = source:Clone()
	model.Parent = figure
	rig = model
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = figure
	figure.CurrentCamera = camera
	aim()
end

local function turn(on: boolean)
	if on and not spin then
		spin = RunService.RenderStepped:Connect(function(dt: number)
			angle = (angle + dt * 2 * math.pi / TURN_SECONDS) % (2 * math.pi)
			if rig then
				aim()
			else
				loadRig()
			end
		end)
	elseif not on and spin then
		spin:Disconnect()
		spin = nil
	end
end

-- Draws the card for the picked outfit and marks its row, or puts the card away with the shop on anything else.
local function refreshCard()
	local up = shop.Visible and shopPage == "outfits"
	card.Visible = up
	turn(up)
	if action then
		action:Destroy()
		action = nil
	end
	if not up then
		dropRig()
		shownId = nil
		return
	end
	local id = picked or wornId()
	local outfit = Outfits.get(id) or Outfits.get(Outfits.DEFAULT) :: Outfits.Outfit
	local state = listed(outfit) or "robux"
	cardName.Text = outfit.name
	cardHow.Text = howText(outfit, state)
	local made = outfitButton(card, outfit, state, function() end)
	made.Name = "Action"
	local screen = gui.AbsoluteSize
	local at = HudLayout.wardrobe(screen.X, screen.Y).card
	place(made, HudLayout.outfitCard(at.width, at.height).action)
	action = made
	for _, row in shopRows:GetChildren() do
		if row:IsA("TextButton") and Outfits.get(row.Name) then
			row.BackgroundTransparency = if row.Name == outfit.id then 0.85 else 1
		end
	end
	if shownId ~= outfit.id or not rig then
		dropRig()
		shownId = outfit.id
		loadRig()
	end
end

local function pick(id: string)
	picked = id
	refreshCard()
end

-- A row per outfit, in catalog order, each a direct way to get it with its price shown. A tap or click on a row picks
-- it for the card; nothing is bought until a button is pressed.
local function addOutfitRows(nextOrder: () -> number)
	for _, outfit in Outfits.CATALOG do
		local state = listed(outfit)
		if not state then
			continue
		end
		local row = Instance.new("TextButton")
		row.Name = outfit.id
		row.Size = UDim2.new(1, 0, 0, 38)
		row.BackgroundColor3 = INK
		row.BackgroundTransparency = 1
		row.BorderSizePixel = 0
		row.AutoButtonColor = false
		row.Text = ""
		row.LayoutOrder = nextOrder()
		row.Parent = shopRows
		local function choose()
			pick(outfit.id)
		end
		row.Activated:Connect(choose)
		for i, colour in { outfit.shirt, outfit.shorts } do
			local swatch = Instance.new("Frame")
			swatch.Position = UDim2.fromOffset((i - 1) * 14, 4)
			swatch.Size = UDim2.fromOffset(14, 30)
			swatch.BackgroundColor3 = rgb(colour)
			swatch.BorderSizePixel = 0
			swatch.Parent = row
		end
		local name = text(row, 38, 15, 0)
		name.Position = UDim2.fromOffset(34, 0)
		name.Size = UDim2.new(1, -34 - 90, 1, 0)
		name.TextWrapped = true -- the rows are narrower on a low screen
		name.Text = outfit.name
		local made = outfitButton(row, outfit, state, choose)
		made.AnchorPoint = Vector2.new(1, 0)
		made.Position = UDim2.fromScale(1, 0)
		made.Size = UDim2.new(0, 86, 1, 0)
	end
end

-- Puts the shop, and the card beside its outfits, where HudLayout has them.
local function placeShop()
	local screen = gui.AbsoluteSize
	if shopPage == "camp" then
		place(shop, HudLayout.shop(screen.X, screen.Y, touching()))
		return
	end
	local at = HudLayout.wardrobe(screen.X, screen.Y)
	place(shop, at.shop)
	place(card, at.card)
	local parts = HudLayout.outfitCard(at.card.width, at.card.height)
	place(figure, parts.figure)
	place(cardName, parts.name)
	place(cardHow, parts.how)
end

local turnTo: (page: "camp" | "outfits") -> ()

local function rebuildShop()
	for _, child in shopRows:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	packButton = nil
	pageCash = nil
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	local function add(label: string, color: Color3, onClick: () -> ()): TextButton
		return button(shopRows, label, color, nextOrder(), function()
			if armed then
				onClick()
			end
		end)
	end
	local function note(line: string)
		local label = text(shopRows, 0, 15, nextOrder())
		label.AutomaticSize = Enum.AutomaticSize.Y
		label.TextWrapped = true
		label.Text = line
	end

	if not isDirector() and shopPage == "outfits" then
		shopPage = "camp" -- the outfits are the director's alone
		task.defer(function()
			shopRows.CanvasPosition = campScroll -- once its rows are back
		end)
	end
	placeShop()
	if shopPage == "outfits" then
		local top = Instance.new("Frame")
		top.Name = "Top"
		top.Size = UDim2.new(1, 0, 0, 38)
		top.BackgroundTransparency = 1
		top.LayoutOrder = nextOrder()
		top.Parent = shopRows
		local back = button(top, "Back", INK, 0, function()
			turnTo("camp")
		end)
		back.Name = "Back"
		back.Size = UDim2.new(0, 86, 1, 0)
		local cash = text(top, 38, 20, 0)
		cash.Name = "Cash"
		cash.Position = UDim2.fromOffset(94, 0)
		cash.Size = UDim2.new(1, -94, 1, 0)
		cash.TextXAlignment = Enum.TextXAlignment.Right
		cash.Text = Format.cash(number(CampState, "Cash"))
		pageCash = cash
		addOutfitRows(nextOrder)
		refreshCard()
		return
	end
	refreshCard()

	-- The season: its name, what of its tier is still unbought, what the next opens (the server's SeasonPlan).
	local plan = CampState:GetAttribute("SeasonPlan")
	if type(plan) == "string" and plan ~= "" then
		note(plan)
	end
	if isDirector() then
		addCampRows(add)
		addSeasonRow(add)
		addOwnRows(add)
		button(shopRows, "Counselor outfits", INK, nextOrder(), function()
			turnTo("outfits")
		end).Name = "Wardrobe"
		return
	end
	if CampState:GetAttribute("StaffCanSpend") == true then
		note("The director lets staff spend the camp's cash:")
		addCampRows(add)
	else
		note("Only the director can spend the camp's cash.")
	end
	note("Yours, saved for your own camp too:")
	addOwnRows(add)
end

-- Shows `page` of the open shop, the outfits from their top and facing the worn outfit's front.
function turnTo(page: "camp" | "outfits")
	if shopPage == "camp" then
		campScroll = shopRows.CanvasPosition
	end
	shopPage = page
	picked = nil
	angle = 0
	armed = false
	openings += 1
	local opening = openings
	task.delay(OPENING, function()
		if opening == openings then
			armed = true
		end
	end)
	rebuildShop()
	shopRows.CanvasPosition = if page == "camp" then campScroll else Vector2.new()
end

shopToggle.Activated:Connect(function()
	shop.Visible = not shop.Visible
	if shop.Visible then
		turnTo("camp")
	else
		refreshCard()
	end
end)

local function refreshShop()
	if shop.Visible then
		rebuildShop()
	end
end

for _, name in
	{
		"CabinLevels",
		"Counselors",
		"CanHire",
		"Rebirths",
		"Activities",
		"SeasonPlan",
		"Outfit",
		"Outfits",
		"StaffCanSpend",
	}
do
	CampState:GetAttributeChangedSignal(name):Connect(refreshShop)
end
for _, name in { "Role", "TrailShoes" } do
	player:GetAttributeChangedSignal(name):Connect(refreshShop)
end
for _, name in Products.passAttributes :: { [string]: string } do
	player:GetAttributeChangedSignal(name):Connect(refreshShop)
end

-- Team ---------------------------------------------------------------------------------------

-- The player's role, whose camp it is, who else runs it, and whether staff may spend.
local function refreshTeam()
	local director = CampState:GetAttribute("Director")
	local whose = if type(director) == "string" and director ~= "" then `{director}'s camp` else "the camp"
	local directing = isDirector()
	roleLabel.Text = if directing
		then "You're the director"
		elseif player:GetAttribute("Role") == "staff" then `You're on staff at {whose}`
		else "Loading your save"

	local names = {}
	local raw = CampState:GetAttribute("Staff")
	-- Studio's test players have negative ids.
	for id in string.gmatch(if type(raw) == "string" then raw else "", "-?%d+") do
		local member = Players:GetPlayerByUserId(tonumber(id) :: number)
		if member then
			table.insert(names, member.DisplayName)
		end
	end
	staffLabel.Text = if #names == 0
		then "No staff yet: anyone who joins helps out"
		else `Staff: {table.concat(names, ", ")}`

	local open = CampState:GetAttribute("StaffCanSpend") == true
	staffSpend.Visible = directing
	staffSpend.Text = if open then "Staff can spend: on" else "Staff can spend: off"
	staffSpend.BackgroundColor3 = if open then GREEN else MUTED
end

for _, name in { "Director", "Staff", "StaffCanSpend" } do
	CampState:GetAttributeChangedSignal(name):Connect(refreshTeam)
end
player:GetAttributeChangedSignal("Role"):Connect(refreshTeam)
-- A name in the list can reach this client before its player does.
Players.PlayerAdded:Connect(refreshTeam)
refreshTeam()

-- Sound --------------------------------------------------------------------------------------

-- A group of this client's own: the server would replicate over a Volume changed here, but it never sets SoundGroup.
local soundGroup = Instance.new("SoundGroup")
soundGroup.Name = "PlayerSounds"
soundGroup.Volume = 1
soundGroup.Parent = SoundService

local function group(item: Instance)
	if item:IsA("Sound") then
		item.SoundGroup = soundGroup
	end
end
-- Every Sound here is under workspace: the camp's, and Roblox's own in the characters. Later ones stream or spawn in.
Workspace.DescendantAdded:Connect(group)
for _, item in Workspace:GetDescendants() do
	group(item)
end

local soundToggle: TextButton
soundToggle = button(gui, "Sound: on", GREEN, 1, function()
	local on = soundGroup.Volume == 0
	soundGroup.Volume = if on then 1 else 0
	soundToggle.Text = if on then "Sound: on" else "Sound: off"
	soundToggle.BackgroundColor3 = if on then GREEN else MUTED
end)
soundToggle.TextSize = 16

-- Placing ------------------------------------------------------------------------------------

local function layout()
	local screen = gui.AbsoluteSize
	local columnRect = HudLayout.column(screen.X, screen.Y)
	column.Position = UDim2.fromOffset(columnRect.x, columnRect.y)
	column.Size = UDim2.fromOffset(columnRect.width, 0) -- as tall as its panels
	placeShop()
	refreshCard() -- its button stands where the card's size puts it
	place(shopToggle, HudLayout.shopToggle(screen.X, screen.Y, touching()))
	place(soundToggle, HudLayout.sound(screen.X, screen.Y, touching()))
	place(toast, HudLayout.toast(screen.X, screen.Y))
	fitRoster(rosterCount)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(layout)
layout()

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
	local campers = if folder then folder:GetChildren() else {}
	rosterCount = #campers
	fitRoster(rosterCount)
	for _, camper in campers do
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
		local row = text(rows, HudLayout.ROSTER_ROW, 15, if missing then 0 elseif fighting then 1 else 2)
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

-- A frame later and on its own: it loads the shape of the ground, which the HUD needn't wait for.
task.delay(0, function()
	local BlobClient = require(script:WaitForChild("BlobClient") :: ModuleScript)
	BlobClient.start()
	-- Studio only: what to judge by hand, and buttons that set it up.
	if RunService:IsStudio() then
		local TestPanel = require(script:WaitForChild("TestPanel") :: ModuleScript)
		TestPanel.start(gui, {
			panel = panel,
			list = list,
			text = text,
			button = button,
			openOutfits = function()
				shop.Visible = true
				turnTo("outfits")
			end,
		})
	end
end)

-- Main loop ----------------------------------------------------------------------------------

while true do
	local cash = number(CampState, "Cash")
	cashLabel.Text = Format.cash(cash)
	if pageCash then
		pageCash.Text = Format.cash(cash)
	end
	incomeLabel.Text = `+{Format.cash(number(CampState, "IncomePerMinute"))} / min`
	local stars = number(CampState, "Stars")
	starsLabel.Text = `{starText(stars)}  {stars}`
	local missing = number(CampState, "Missing")
	-- Campers waiting in their cars for a bed; the line has room for one count, and a missing camper comes first.
	local waiting = number(CampState, "Waiting")
	campersLabel.Text = `Campers {number(CampState, "Campers")}/{number(CampState, "Capacity")}`
		.. (if missing > 0 then `  ·  {missing} missing!` elseif waiting > 0 then `  ·  {waiting} waiting` else "")
	campersLabel.TextColor3 = if missing > 0 then RED else INK
	seasonLabel.Text = `Season {number(CampState, "Rebirths") + 1}  ·  income x{number(CampState, "Multiplier")}`
	local own = player:GetAttribute("OwnCash")
	ownLabel.Visible = type(own) == "number"
	if type(own) == "number" then
		ownLabel.Text = `Yours: {Format.cash(own)}  +{Format.cash(number(player, "PayPerMinute"))} / min`
	end
	-- The camp's time and block of the day, the same for everyone (server DayClock).
	local campTime = Workspace:GetAttribute("CampTime")
	timeLabel.Text = if type(campTime) == "string" then campTime else ""
	savingLabel.Visible = player:GetAttribute("Saving") == false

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
		packButton.Text = packText()
	end
	task.wait(0.5)
end
