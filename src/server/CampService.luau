--!strict
-- Runs each player's camp: plot ownership, camper arrivals, needs and activities, missing campers
-- and rescues, rating, income, purchases and rebirth. All game math lives in the pure modules
-- under ReplicatedStorage.Shared; this file wires them to parts, prompts and attributes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CamperNames = require(Shared:WaitForChild("CamperNames") :: ModuleScript)
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local MissingRules = require(Shared:WaitForChild("MissingRules") :: ModuleScript)
local Needs = require(Shared:WaitForChild("Needs") :: ModuleScript)
local Plots = require(Shared:WaitForChild("Plots") :: ModuleScript)
local Rating = require(Shared:WaitForChild("Rating") :: ModuleScript)
local SaveData = require(Shared:WaitForChild("SaveData") :: ModuleScript)

local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder") :: ModuleScript)

local config = Economy.DEFAULT

local TICK = 0.5
local WALK_SPEED = 8
local ACTIVITY_SECONDS = 8
local STAY_SECONDS = { 150, 240 }
local ACTION_COOLDOWN = 0.2
-- Camper body centre height: half its 2.4 height above the camp ground (top at y 0.55).
local BODY_Y = 1.75
local CAMPER_NAMES = {
	"Ava",
	"Ben",
	"Cleo",
	"Dev",
	"Eli",
	"Fern",
	"Gus",
	"Hana",
	"Ivy",
	"Jay",
	"Kai",
	"Lena",
	"Milo",
	"Nia",
	"Omar",
	"Pip",
	"Quinn",
	"Rosa",
	"Sam",
	"Tess",
	"Uma",
	"Vic",
	"Wren",
	"Yuki",
	"Zed",
}
local SHIRTS = {
	Color3.fromRGB(231, 76, 60),
	Color3.fromRGB(52, 152, 219),
	Color3.fromRGB(241, 196, 15),
	Color3.fromRGB(155, 89, 182),
	Color3.fromRGB(26, 188, 156),
	Color3.fromRGB(230, 126, 34),
}

type Needs = Needs.Needs
type Profile = SaveData.Profile

type CamperState = "walking" | "activity" | "idle" | "returning" | "missing" | "leaving"

type Camper = {
	id: string,
	name: string,
	order: number,
	model: Model,
	root: BasePart,
	needs: Needs,
	state: CamperState,
	moving: boolean,
	tween: Tween?,
	activityId: string?,
	activityLeft: number,
	stayLeft: number,
	prompt: ProximityPrompt?,
	marker: BillboardGui?,
	graceLeft: number,
}

type Camp = {
	player: Player,
	profile: Profile,
	plotIndex: number,
	plot: Model,
	origin: CFrame,
	campers: { Camper },
	nextOrder: number,
	arrivalTimer: number,
	stars: number,
	rng: Random,
	shownCounselors: number,
	lastAction: number,
	notify: RemoteEvent,
}

local CampService = {}

-- Set by the entry script so a rebirth is saved straight away.
CampService.onRebirth = nil :: ((Player) -> ())?

local plotState = Plots.new()
local plots: { Model } = {}
local camps: { [Player]: Camp } = {}
local remotes: Folder

-- Helpers ------------------------------------------------------------------------------------

local function notify(camp: Camp, text: string)
	camp.notify:FireClient(camp.player, text)
end

local function local3(camp: Camp, position: Vector3): Vector3
	return camp.origin:PointToObjectSpace(position)
end

local function world(camp: Camp, localPosition: Vector3, height: number): CFrame
	return camp.origin * CFrame.new(localPosition + Vector3.new(0, height, 0))
end

local function ownedActivities(profile: Profile): { [string]: boolean }
	local owned = {}
	for _, id in profile.activities do
		owned[id] = true
	end
	return owned
end

local function counselorCount(camp: Camp): number
	return camp.profile.counselors + (if camp.player:GetAttribute("HeadCounselor") == true then 1 else 0)
end

local function multiplier(camp: Camp): number
	return Economy.incomeMultiplier(config, camp.profile.rebirths, camp.player:GetAttribute("Cash2x") == true)
end

local function spend(camp: Camp, cost: number): boolean
	if camp.profile.cash < cost then
		notify(camp, `Not enough cash: need {Format.cash(cost)}`)
		return false
	end
	camp.profile.cash -= cost
	return true
end

-- Camper bodies ------------------------------------------------------------------------------

local function setStatus(camper: Camper, status: string)
	camper.model:SetAttribute("Status", status)
end

local function walkTo(camper: Camper, target: CFrame)
	if camper.tween then
		camper.tween:Cancel()
	end
	local distance = (target.Position - camper.root.Position).Magnitude
	local facing = CFrame.lookAt(camper.root.Position, Vector3.new(target.X, camper.root.Position.Y, target.Z))
	if distance > 0.1 then
		camper.root.CFrame = facing
	end
	local tween = TweenService:Create(
		camper.root,
		TweenInfo.new(math.max(distance / WALK_SPEED, 0.1), Enum.EasingStyle.Linear),
		{ CFrame = CFrame.new(target.Position) * facing.Rotation }
	)
	camper.tween = tween
	camper.moving = true
	tween.Completed:Connect(function(playbackState)
		if camper.tween == tween and playbackState == Enum.PlaybackState.Completed then
			camper.moving = false
			camper.tween = nil
		end
	end)
	tween:Play()
end

local function makeBody(camp: Camp, name: string): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = name
	local spawnAt = world(camp, PlotBuilder.GATE, BODY_Y)
	local root = PlotBuilder.part({
		size = Vector3.new(1.6, 2.4, BODY_Y),
		cframe = spawnAt,
		color = SHIRTS[camp.rng:NextInteger(1, #SHIRTS)],
		collide = false,
		name = "Body",
	}, model)
	local head = PlotBuilder.part({
		size = Vector3.new(1.3, 1.3, 1.3),
		cframe = spawnAt * CFrame.new(0, 1.9, 0),
		color = Color3.fromRGB(255, 220, 177),
		shape = Enum.PartType.Ball,
		collide = false,
		name = "Head",
	}, model)
	head.Anchored = false
	head.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	model.PrimaryPart = root
	PlotBuilder.label(name, head, 1.6, 24)
	model.Parent = camp.plot:FindFirstChild("Campers")
	return model, root
end

local function randomInside(camp: Camp): CFrame
	local half = PlotBuilder.CAMP_HALF - 6
	return world(camp, Vector3.new(camp.rng:NextNumber(-half, half), 0, camp.rng:NextNumber(-half, 14)), BODY_Y)
end

local function randomInWoods(camp: Camp): CFrame
	-- A point in the ring between the fence and the plot edge, away from the gate.
	local angle = camp.rng:NextNumber(math.rad(-150), math.rad(150)) + math.pi / 2
	local reach = PlotBuilder.CAMP_HALF + camp.rng:NextNumber(7, 16)
	local x = math.cos(angle) * reach
	local z = math.sin(angle) * reach
	local scale = reach / math.max(math.abs(x), math.abs(z))
	return world(camp, Vector3.new(x * scale, 0, z * scale), BODY_Y)
end

local function clearMissing(camper: Camper)
	if camper.prompt then
		camper.prompt:Destroy()
		camper.prompt = nil
	end
	if camper.marker then
		camper.marker:Destroy()
		camper.marker = nil
	end
	camper.model:SetAttribute("Missing", false)
	camper.model:SetAttribute("Reason", nil)
end

local function rescue(camp: Camp, camper: Camper)
	clearMissing(camper)
	camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
	-- "returning" skips the boundary check until the camper is back inside the fence.
	camper.state = "returning"
	camper.graceLeft = MissingRules.RESCUE_GRACE
	setStatus(camper, "Heading back to camp")
	walkTo(camper, world(camp, Vector3.new(0, 0, -6), BODY_Y))
	notify(camp, `{camper.name} is back at camp`)
end

local function goMissing(camp: Camp, camper: Camper, reason: MissingRules.Reason)
	camper.state = "missing"
	camper.activityId = nil
	camper.model:SetAttribute("Missing", true)
	camper.model:SetAttribute("Reason", reason)
	setStatus(camper, if reason == "wandered" then "Missing: wandered off" else "Missing: unhappy")
	walkTo(camper, randomInWoods(camp))

	local marker = Instance.new("BillboardGui")
	marker.Name = "MissingMarker"
	marker.AlwaysOnTop = true
	marker.Size = UDim2.fromOffset(36, 36)
	marker.StudsOffset = Vector3.new(0, 5, 0)
	marker.Parent = camper.root
	local icon = Instance.new("TextLabel")
	icon.Size = UDim2.fromScale(1, 1)
	icon.BackgroundColor3 = Color3.fromRGB(231, 76, 60)
	icon.TextColor3 = Color3.new(1, 1, 1)
	icon.Font = Enum.Font.FredokaOne
	icon.TextScaled = true
	icon.Text = "!"
	icon.Parent = marker
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = icon
	camper.marker = marker

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Bring back"
	prompt.ObjectText = camper.name
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = MissingRules.RESCUE_RANGE
	prompt.RequiresLineOfSight = false
	prompt.Parent = camper.root
	prompt.Triggered:Connect(function(by: Player)
		if by ~= camp.player or camper.state ~= "missing" then
			return
		end
		local character = by.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			-- The prompt's own range is client-side; check the distance here too.
			if
				MissingRules.canRescue((hrp.Position - camper.root.Position).Magnitude, MissingRules.RESCUE_RANGE + 4)
			then
				rescue(camp, camper)
			end
		end
	end)
	camper.prompt = prompt

	notify(
		camp,
		if reason == "wandered" then `{camper.name} wandered off!` else `{camper.name} is unhappy and ran off!`
	)
end

local function spawnCamper(camp: Camp)
	camp.nextOrder += 1
	local used: { [string]: boolean } = {}
	for _, other in camp.campers do
		used[other.name] = true
	end
	local name = CamperNames.pick(CAMPER_NAMES, used, camp.rng:NextNumber())
	local model, root = makeBody(camp, name)
	local camper: Camper = {
		id = tostring(camp.nextOrder),
		name = name,
		order = camp.nextOrder,
		model = model,
		root = root,
		needs = Needs.full(),
		state = "idle",
		moving = false,
		tween = nil,
		activityId = nil,
		activityLeft = 0,
		stayLeft = camp.rng:NextNumber(STAY_SECONDS[1], STAY_SECONDS[2]),
		prompt = nil,
		marker = nil,
		graceLeft = 0,
	}
	model:SetAttribute("Missing", false)
	setStatus(camper, "Arriving")
	table.insert(camp.campers, camper)
	walkTo(camper, world(camp, Vector3.new(0, 0, -20), BODY_Y))
end

local function removeCamper(camp: Camp, camper: Camper)
	if camper.tween then
		camper.tween:Cancel()
	end
	camper.model:Destroy()
	local index = table.find(camp.campers, camper)
	if index then
		table.remove(camp.campers, index)
	end
end

-- Picks the camper's next stop once it is free.
local function nextStop(camp: Camp, camper: Camper)
	local activityId =
		Needs.chooseActivity(camper.needs, ownedActivities(camp.profile), Economy.ACTIVITIES, camp.rng:NextNumber())
	camper.activityId = activityId
	if activityId then
		local activity = Economy.activity(activityId)
		camper.state = "walking"
		setStatus(camper, `Going to {if activity then activity.name else activityId}`)
		local spot = PlotBuilder.ACTIVITY_SPOTS[activityId]
		local jitter = Vector3.new(camp.rng:NextNumber(-4, 4), 0, camp.rng:NextNumber(-4, 4))
		walkTo(camper, world(camp, spot + jitter + Vector3.new(0, 0, -6), BODY_Y))
	else
		camper.state = "idle"
		setStatus(camper, "Bored: nothing to do")
		walkTo(camper, randomInside(camp))
	end
end

-- Plot structures ----------------------------------------------------------------------------

local function priceText(cost: number): string
	return `${cost}`
end

local refreshStructures: (camp: Camp) -> ()

local function pad(
	camp: Camp,
	folder: Instance,
	at: Vector3,
	title: string,
	action: string,
	onBuy: () -> (),
	hold: number?
)
	local part = PlotBuilder.part({
		size = Vector3.new(6, 0.6, 6),
		cframe = world(camp, at, 0.4),
		color = Color3.fromRGB(46, 204, 113),
		material = Enum.Material.Neon,
		name = "BuyPad",
	}, folder)
	PlotBuilder.label(title, part, 3, 44)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = title
	prompt.HoldDuration = hold or 0.3
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(function(by: Player)
		if by == camp.player then
			onBuy()
		end
	end)
end

local function buildActivity(camp: Camp, folder: Instance, activity: Economy.Activity)
	local at = PlotBuilder.ACTIVITY_SPOTS[activity.id]
	local colors = {
		food = Color3.fromRGB(230, 126, 34),
		rest = Color3.fromRGB(52, 152, 219),
		fun = Color3.fromRGB(155, 89, 182),
	}
	local base = PlotBuilder.part({
		size = Vector3.new(10, 1, 8),
		cframe = world(camp, at, 0.5),
		color = colors[activity.need],
		name = activity.id,
	}, folder)
	PlotBuilder.part({
		size = Vector3.new(10, 0.6, 8),
		cframe = world(camp, at, 6) * CFrame.Angles(0, 0, 0),
		color = Color3.fromRGB(120, 81, 45),
		material = Enum.Material.Wood,
		name = "Roof",
	}, folder)
	for _, corner in
		{ Vector3.new(-4.5, 0, -3.5), Vector3.new(4.5, 0, -3.5), Vector3.new(-4.5, 0, 3.5), Vector3.new(4.5, 0, 3.5) }
	do
		PlotBuilder.part({
			size = Vector3.new(0.6, 5, 0.6),
			cframe = world(camp, at + corner, 3.5),
			color = Color3.fromRGB(120, 81, 45),
			material = Enum.Material.Wood,
			name = "Post",
		}, folder)
	end
	PlotBuilder.label(activity.name, base, 8, 36)
end

local function buildCabin(camp: Camp, folder: Instance, slot: Vector3)
	PlotBuilder.part({
		size = Vector3.new(9, 6, 8),
		cframe = world(camp, slot, 3),
		color = Color3.fromRGB(160, 110, 60),
		material = Enum.Material.WoodPlanks,
		name = "Cabin",
	}, folder)
	local roof = Instance.new("WedgePart")
	roof.Anchored = true
	roof.Size = Vector3.new(9, 3, 4)
	roof.Color = Color3.fromRGB(150, 50, 40)
	for _, side in { -1, 1 } do
		local half = roof:Clone()
		half.CFrame = world(camp, slot + Vector3.new(0, 0, side * 2), 7.5)
			* CFrame.Angles(0, if side < 0 then 0 else math.pi, 0)
		half.Parent = folder
	end
	roof:Destroy()
end

local function buildCounselor(camp: Camp, folder: Instance, index: number, total: number)
	local angle = (index / total) * math.pi * 2
	local at = Vector3.new(math.cos(angle) * 7, 0, math.sin(angle) * 7)
	local body = PlotBuilder.part({
		size = Vector3.new(1.8, 3, 1.4),
		cframe = world(camp, at, 1.5),
		color = Color3.fromRGB(39, 174, 96),
		name = "Counselor",
	}, folder)
	PlotBuilder.part({
		size = Vector3.new(1.4, 1.4, 1.4),
		cframe = world(camp, at, 3.7),
		color = Color3.fromRGB(255, 220, 177),
		shape = Enum.PartType.Ball,
		name = "CounselorHead",
	}, folder)
	if index == 1 and camp.player:GetAttribute("HeadCounselor") == true then
		PlotBuilder.label("Head Counselor", body, 4, 24)
	end
end

local function buyCabin(camp: Camp)
	if not Economy.canAddCabin(config, camp.profile.cabins) then
		notify(camp, "Your camp has every cabin it can fit")
		return
	end
	if spend(camp, Economy.cabinCost(config, camp.profile.cabins)) then
		camp.profile.cabins += 1
		refreshStructures(camp)
	end
end

local function hireCounselor(camp: Camp)
	if not Economy.canHire(config, camp.profile.counselors) then
		notify(camp, "You have every counselor you can hire")
		return
	end
	if spend(camp, Economy.counselorCost(config, camp.profile.counselors)) then
		camp.profile.counselors += 1
		refreshStructures(camp)
	end
end

local function buyActivity(camp: Camp, id: string)
	local activity = Economy.activity(id)
	if not activity or ownedActivities(camp.profile)[id] then
		return
	end
	if spend(camp, activity.cost) then
		table.insert(camp.profile.activities, id)
		notify(camp, `Built the {activity.name}`)
		refreshStructures(camp)
	end
end

local function rebirth(camp: Camp)
	local cost = Economy.rebirthCost(config, camp.profile.rebirths)
	if camp.profile.cash < cost then
		notify(camp, `A new season needs {Format.cash(cost)}`)
		return
	end
	SaveData.applyRebirth(camp.profile, config.startingCabins, config.startingCash)
	for i = #camp.campers, 1, -1 do
		removeCamper(camp, camp.campers[i])
	end
	camp.arrivalTimer = 0
	refreshStructures(camp)
	notify(camp, `Season {camp.profile.rebirths + 1} begins: income x{multiplier(camp)}`)
	if CampService.onRebirth then
		CampService.onRebirth(camp.player)
	end
end

local function guarded(camp: Camp, action: () -> ())
	local now = os.clock()
	if now - camp.lastAction < ACTION_COOLDOWN then
		return
	end
	camp.lastAction = now
	action()
end

refreshStructures = function(camp: Camp)
	local dynamic = camp.plot:FindFirstChild("Dynamic") :: Folder
	dynamic:ClearAllChildren()

	for slot = 1, math.min(camp.profile.cabins, #PlotBuilder.CABIN_SLOTS) do
		buildCabin(camp, dynamic, PlotBuilder.CABIN_SLOTS[slot])
	end

	local owned = ownedActivities(camp.profile)
	for _, activity in Economy.ACTIVITIES do
		if owned[activity.id] then
			buildActivity(camp, dynamic, activity)
		else
			pad(
				camp,
				dynamic,
				PlotBuilder.ACTIVITY_SPOTS[activity.id],
				`{activity.name} {priceText(activity.cost)}`,
				"Build",
				function()
					guarded(camp, function()
						buyActivity(camp, activity.id)
					end)
				end
			)
		end
	end

	local total = counselorCount(camp)
	for index = 1, total do
		buildCounselor(camp, dynamic, index, total)
	end
	camp.shownCounselors = total

	if Economy.canAddCabin(config, camp.profile.cabins) then
		pad(
			camp,
			dynamic,
			PlotBuilder.PADS.cabin,
			`Cabin {priceText(Economy.cabinCost(config, camp.profile.cabins))}`,
			"Buy",
			function()
				guarded(camp, function()
					buyCabin(camp)
				end)
			end
		)
	end
	if Economy.canHire(config, camp.profile.counselors) then
		pad(
			camp,
			dynamic,
			PlotBuilder.PADS.counselor,
			`Counselor {priceText(Economy.counselorCost(config, camp.profile.counselors))}`,
			"Hire",
			function()
				guarded(camp, function()
					hireCounselor(camp)
				end)
			end
		)
	end
	pad(
		camp,
		dynamic,
		PlotBuilder.PADS.rebirth,
		`New Season {priceText(Economy.rebirthCost(config, camp.profile.rebirths))}`,
		"Start (resets camp)",
		function()
			guarded(camp, function()
				rebirth(camp)
			end)
		end,
		2 -- a long hold, because a new season wipes the camp
	)

	local owner = camp.plot:FindFirstChild("Sign")
	local ownerLabel = owner and owner:FindFirstChild("OwnerLabel", true)
	if ownerLabel and ownerLabel:IsA("TextLabel") then
		ownerLabel.Text = `Camp {camp.player.DisplayName}`
	end
end

-- Simulation ---------------------------------------------------------------------------------

local function tickCamp(camp: Camp, dt: number)
	local profile = camp.profile
	local boost = multiplier(camp)
	local capacity = Economy.capacity(config, profile.cabins)

	if counselorCount(camp) ~= camp.shownCounselors then
		refreshStructures(camp)
	end

	-- Arrivals pay their fee on the way in.
	camp.arrivalTimer += dt
	local interval = Rating.arrivalInterval(camp.stars)
	if #camp.campers < capacity and camp.arrivalTimer >= interval then
		camp.arrivalTimer = 0
		spawnCamper(camp)
		profile.cash += Economy.fee(config, camp.stars, boost)
	elseif camp.arrivalTimer > interval then
		camp.arrivalTimer = interval
	end

	-- Counselors watch the earliest arrivals who are still in camp.
	local order = {}
	for _, camper in camp.campers do
		if camper.state ~= "missing" and camper.state ~= "leaving" then
			table.insert(order, camper.id)
		end
	end
	local watched = MissingRules.supervised(order, MissingRules.slots(counselorCount(camp), config.counselorSupervises))

	local present, missing, happiness = 0, 0, 0
	for i = #camp.campers, 1, -1 do
		local camper = camp.campers[i]
		if camper.state == "missing" then
			missing += 1
		elseif camper.state == "leaving" then
			if not camper.moving then
				removeCamper(camp, camper)
			end
		else
			local supervised = watched[camper.id] == true
			local activity = if camper.state == "activity" and camper.activityId
				then Economy.activity(camper.activityId)
				else nil
			camper.needs = Needs.drain(camper.needs, dt, if activity then activity.need else nil)
			if activity then
				camper.needs = Needs.fill(camper.needs, activity.need, Needs.FILL_RATE * dt)
			end
			if supervised and Needs.isDepleted(camper.needs) then
				camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
			end

			local returning = camper.state == "returning"
			if returning and not camper.moving then
				camper.state = "idle"
			end
			local offset = local3(camp, camper.root.Position)
			local reason = if returning
				then nil
				else MissingRules.check({
					depleted = Needs.isDepleted(camper.needs),
					dx = offset.X,
					dz = offset.Z,
					supervised = supervised,
				}, PlotBuilder.CAMP_HALF)
			if
				not reason
				and not returning
				and MissingRules.wanders(supervised, dt, camp.rng:NextNumber(), nil, camper.graceLeft)
			then
				reason = "wandered"
			end
			-- The grace clock starts once the camper is back in camp.
			if not returning then
				camper.graceLeft = math.max(camper.graceLeft - dt, 0)
			end

			camper.stayLeft -= dt
			if reason then
				goMissing(camp, camper, reason)
				missing += 1
			elseif camper.stayLeft <= 0 then
				camper.state = "leaving"
				setStatus(camper, "Going home")
				walkTo(camper, world(camp, PlotBuilder.GATE + Vector3.new(0, 0, -8), BODY_Y))
			else
				present += 1
				happiness += Needs.happiness(camper.needs)
				if camper.state == "walking" and not camper.moving then
					camper.state = "activity"
					camper.activityLeft = ACTIVITY_SECONDS
					local here = if camper.activityId then Economy.activity(camper.activityId) else nil
					setStatus(camper, `At {if here then here.name else "camp"}`)
				elseif camper.state == "activity" then
					camper.activityLeft -= dt
					if camper.activityLeft <= 0 then
						nextStop(camp, camper)
					end
				elseif camper.state == "idle" and not camper.moving then
					nextStop(camp, camper)
				end
			end
		end
	end

	camp.stars = Rating.stars({
		happiness = if present > 0 then happiness / present else 1,
		present = present,
		missing = missing,
		activitiesOwned = #profile.activities,
		activitiesTotal = #Economy.ACTIVITIES,
	})
	profile.cash += Economy.tuitionPerSecond(config, present, camp.stars, boost) * dt

	local player = camp.player
	player:SetAttribute("Cash", math.floor(profile.cash))
	player:SetAttribute("IncomePerMinute", Economy.incomePerMinute(config, present, camp.stars, boost))
	player:SetAttribute("Stars", Rating.halfStars(camp.stars))
	player:SetAttribute("Campers", #camp.campers)
	player:SetAttribute("Missing", missing)
	player:SetAttribute("Capacity", capacity)
	player:SetAttribute("Cabins", profile.cabins)
	player:SetAttribute("Counselors", profile.counselors)
	player:SetAttribute("Rebirths", profile.rebirths)
	player:SetAttribute("Activities", table.concat(profile.activities, ","))

	local leaderstats = player:FindFirstChild("leaderstats")
	local cash = leaderstats and leaderstats:FindFirstChild("Cash")
	if cash and cash:IsA("IntValue") then
		cash.Value = math.floor(profile.cash)
	end
	local stars = leaderstats and leaderstats:FindFirstChild("Stars")
	if stars and stars:IsA("NumberValue") then
		stars.Value = Rating.halfStars(camp.stars)
	end
end

-- Public API ---------------------------------------------------------------------------------

function CampService.isReady(player: Player): boolean
	return camps[player] ~= nil
end

function CampService.incomePerMinute(player: Player): number
	local value = player:GetAttribute("IncomePerMinute")
	return if type(value) == "number" then value else 0
end

function CampService.notify(player: Player, text: string)
	local camp = camps[player]
	if camp then
		notify(camp, text)
	end
end

local function sendHome(camp: Camp, character: Model)
	task.defer(function()
		local spawnAt = camp.origin * CFrame.new(PlotBuilder.PLAYER_SPAWN)
		local centre = Vector3.new(camp.origin.Position.X, spawnAt.Position.Y, camp.origin.Position.Z)
		character:PivotTo(CFrame.lookAt(spawnAt.Position, centre))
	end)
end

-- Gives the player a plot and starts their camp. Returns false when every plot is taken.
function CampService.open(player: Player, profile: Profile, persistent: boolean): boolean
	local plotIndex = Plots.assign(plotState, player.UserId)
	if not plotIndex then
		player:Kick("This server's camps are all taken. Please join another server.")
		return false
	end

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = leaderstats
	local stars = Instance.new("NumberValue")
	stars.Name = "Stars"
	stars.Parent = leaderstats
	leaderstats.Parent = player

	local camp: Camp = {
		player = player,
		profile = profile,
		plotIndex = plotIndex,
		plot = plots[plotIndex],
		origin = PlotBuilder.origin(plotIndex),
		campers = {},
		nextOrder = 0,
		arrivalTimer = 0,
		stars = 3,
		rng = Random.new(),
		shownCounselors = -1,
		lastAction = 0,
		notify = remotes:FindFirstChild("Notify") :: RemoteEvent,
	}
	camps[player] = camp
	player:SetAttribute("Plot", plotIndex)
	player:SetAttribute("Saving", persistent)
	refreshStructures(camp)

	player.CharacterAdded:Connect(function(character)
		sendHome(camp, character)
	end)
	if player.Character then
		sendHome(camp, player.Character)
	end
	if not persistent then
		notify(camp, "Progress can't be saved right now: this session won't be kept")
	end
	return true
end

function CampService.close(player: Player)
	local camp = camps[player]
	if not camp then
		return
	end
	camps[player] = nil
	for i = #camp.campers, 1, -1 do
		removeCamper(camp, camp.campers[i])
	end
	local dynamic = camp.plot:FindFirstChild("Dynamic")
	if dynamic then
		dynamic:ClearAllChildren()
	end
	local ownerLabel = camp.plot:FindFirstChild("OwnerLabel", true)
	if ownerLabel and ownerLabel:IsA("TextLabel") then
		ownerLabel.Text = "Free camp"
	end
	Plots.release(plotState, player.UserId)
end

function CampService.start()
	plots = PlotBuilder.build(Plots.COUNT)

	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	local notifyEvent = Instance.new("RemoteEvent")
	notifyEvent.Name = "Notify"
	notifyEvent.Parent = remotes
	local buy = Instance.new("RemoteEvent")
	buy.Name = "Buy"
	buy.Parent = remotes
	remotes.Parent = ReplicatedStorage

	-- The client only asks; every argument is checked here, and spending is rate limited.
	buy.OnServerEvent:Connect(function(player: Player, kind: unknown, arg: unknown)
		local camp = camps[player]
		if not camp or type(kind) ~= "string" then
			return
		end
		guarded(camp, function()
			if kind == "cabin" then
				buyCabin(camp)
			elseif kind == "counselor" then
				hireCounselor(camp)
			elseif kind == "activity" and type(arg) == "string" and Economy.activity(arg) then
				buyActivity(camp, arg)
			elseif kind == "rebirth" then
				rebirth(camp)
			end
		end)
	end)

	Players.PlayerRemoving:Connect(CampService.close)

	task.spawn(function()
		while true do
			local dt = task.wait(TICK)
			for _, camp in camps do
				local ok, err = pcall(tickCamp, camp, dt)
				if not ok then
					warn(`[CampService] tick failed for {camp.player.UserId}: {err}`)
				end
			end
		end
	end)
end

return CampService
