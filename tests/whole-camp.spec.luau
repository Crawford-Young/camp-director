--!nocheck
-- Runs a whole camp through the real server code (src/server) on the stand-ins in tests/roblox.luau. Ann directs and
-- Ben works for them: days of arrivals and bells, buildings bought and a counselor hired, fights, campers lost and
-- brought back, a new season, and a change of director. It fails on any script error or warning, a camper or counselor
-- who gets stuck, a cash total that the prices don't explain, or stars out of the range the camp can have earned. It
-- can't show what the engine or the client does: physics, collisions, how anything looks or sounds, frame rate, the
-- HUD. Not --!strict, unlike the other specs: the stand-ins take any property.

local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Fights = require("../src/shared/Fights")
local Harness = require("./harness")
local HidingSpots = require("../src/shared/HidingSpots")
local MissingRules = require("../src/shared/MissingRules")
local Rating = require("../src/shared/Rating")
local Roblox = require("./roblox")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")
local Speed = require("../src/shared/Speed")
local Team = require("../src/shared/Team")
local Timetable = require("../src/shared/Timetable")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local FRAME = 1 / 4 -- seconds a step: a power of two, so the camp's ticks are exactly TICK apart
local TICK = 0.5
local DAY = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
local ANN, BEN = 11, 22

-- When the server first asks for the hiding spots, which take a while to work out.
local world
local spotsAsked: { at: number, worldUp: boolean }?
local watchedSpots = table.clone(HidingSpots)
function watchedSpots.spots(...)
	spotsAsked = spotsAsked
		or {
			at = world.now,
			worldUp = world.ReplicatedStorage:FindFirstChild("OutfitPreviews") ~= nil,
		}
	return HidingSpots.spots(...)
end
world = Roblox.new(1, nil, { HidingSpots = watchedSpots })

-- What went wrong, and when.
local problems = {}
local function check(ok: boolean, text: string)
	if not ok and #problems < 20 then
		table.insert(problems, `{world.now} s: {text}`)
	end
end

world.start()
while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
	world.step(FRAME)
end
if not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") then
	describe("a whole camp", function()
		it("starts", function()
			error(`the server didn't start: {world.errors[1] or "no error in a minute"}`)
		end)
	end)
	return
end
local opened = world.now -- the camp day starts here
local state = world.ReplicatedStorage.CampState
local camp = world.workspace.Camp

local function published(name: string): any
	return state:GetAttribute(name)
end
local function owns(id: string): boolean
	return table.find(string.split(published("Activities"), ","), id) ~= nil
end
local function owned(): number
	return if published("Activities") == "" then 0 else #string.split(published("Activities"), ",")
end

-- The books --------------------------------------------------------------------------------------

-- What the camp and its staff should have by the prices alone: checked against what the server says at every tick, and
-- against each save.
local books = { camp = 0, staff = {} :: { [any]: { cash: number, rebirths: number } }, stars = 3 }
-- Every camper in camp: when it came, its status and since when, where it last stood and since when.
local seen: { [any]: any } = {}
local arrivals, mostCampers, mostWaiting = 0, 0, 0

-- Whether the server's whole dollars are `amount`'s, give or take the rounding of a sum in another order.
local function shows(dollars: number, amount: number): boolean
	return dollars == math.floor(amount + 1e-6) or dollars == math.floor(amount - 1e-6)
end

-- Each camper who gets out of a car pays the fee, by the stars of the last tick.
local function countArrivals()
	for _, model in camp.Campers:GetChildren() do
		if not seen[model] then
			seen[model] = { name = model.Name, came = world.now }
			books.camp += Economy.fee(config, books.stars, published("Multiplier"))
			arrivals += 1
		end
	end
end

local function goingHome(status: string): boolean
	return status == "Going home" or status == "Waiting for a ride"
end

local fightsSince: { [any]: number } = {} -- when each running fight was first seen

-- The least and most stars the camp can have earned, from what shows. A camper's needs aren't published, only whether
-- one is under Timetable.LOW ("Feeling"), so how happy each is has a range.
local function starRange(present: number, missing: number): (number, number)
	local least, most = 0, 0 -- happiness, summed
	for _, model in camp.Campers:GetChildren() do
		if not model:GetAttribute("Missing") and not goingHome(model:GetAttribute("Status")) then
			local s = seen[model]
			local low = model:GetAttribute("Feeling") ~= nil
			local lowOne = Timetable.LOW / 100
			most += if low then (2 + lowOne) / 3 else 1
			-- One topped up this tick was low as the stars were worked out.
			least += if low or s.low then 0 else lowOne
			s.low = low
		end
	end
	local surely, maybe = 0, 0 -- stars the fights take, give or take a second on when each began
	for _, fight in camp.Fights:GetChildren() do
		fightsSince[fight] = fightsSince[fight] or world.now
		local elapsed = world.now - fightsSince[fight]
		surely += if elapsed >= Fights.COSTLY_AT + 1 then Fights.STAR_PENALTY else 0
		maybe += if elapsed >= Fights.COSTLY_AT - 1 then Fights.STAR_PENALTY else 0
	end
	local function stars(happiness: number, penalty: number): number
		return Rating.stars({
			happiness = if present > 0 then happiness / present else 1,
			present = present,
			missing = missing,
			activitiesOwned = owned(),
			activitiesTotal = Seasons.activitiesTotal(published("Rebirths"), {}),
			penalty = penalty,
		})
	end
	return stars(least, maybe), stars(most, surely)
end

-- Runs as the server publishes a tick's figures: every camper in camp paid tuition for it, and the staff were paid.
world.onSet(state, "Activities", function()
	countArrivals()
	local present, missing = 0, 0
	for _, model in camp.Campers:GetChildren() do
		local status = model:GetAttribute("Status")
		if model:GetAttribute("Missing") then
			missing += 1
		elseif not goingHome(status) then
			present += 1
		end
	end
	local least, most = starRange(present, missing)
	local perMinute, multiplier = published("IncomePerMinute"), published("Multiplier")
	check(multiplier == Economy.incomeMultiplier(config, published("Rebirths"), false), `income is x{multiplier}`)
	if perMinute > 0 then
		-- Exact stars are not published: these are the ones that make the income add up.
		local perCamper = perMinute / Economy.incomePerMinute(config, present, 0, multiplier)
		books.stars = (perCamper - 1) / config.tuitionPerStar
		check(
			math.abs(books.stars - published("Stars")) <= 0.25 + 1e-6,
			`${perMinute} a minute from {present} campers is not {published("Stars")} stars' worth`
		)
	else
		books.stars = most -- with nobody there, nothing has a range
	end
	check(
		books.stars >= least - 1e-6 and books.stars <= most + 1e-6,
		`{books.stars} stars, not {least} to {most}: {present} campers, {missing} missing`
	)
	books.camp += perMinute / 60 * TICK
	local cash = published("Cash")
	check(shows(cash, books.camp), `${cash}, not ${books.camp}`)
	for player, own in books.staff do
		if player:GetAttribute("Role") ~= "staff" then
			continue -- their save is still loading
		end
		own.cash += Team.DEFAULT.payPerSecond * TICK * Economy.incomeMultiplier(config, own.rebirths, false)
		local shown = player:GetAttribute("OwnCash")
		check(shows(shown, own.cash), `{player.Name} has ${shown}, not ${own.cash}`)
	end
	check(missing == published("Missing"), `{published("Missing")} counted missing, {missing} are`)
	check(published("Campers") <= published("Capacity"), "more campers than beds")
	mostCampers, mostWaiting = math.max(mostCampers, published("Campers")), math.max(mostWaiting, published("Waiting"))
end)

-- The campers ------------------------------------------------------------------------------------

local WALKING = { "Arriving", "Going ", "Heading back", "Storming off", "Squaring up" }
local STATUS_SECONDS = 200 -- longer than any block of the day, with the walk to it
local RIDE_SECONDS = 60
local COUNSELOR_SECONDS = 90 -- longer than a stop on a counselor's round, or a fight it stands at
local STAY_SECONDS = 2.5 * DAY -- a stay is up to 900 s, held up by fights, straying and the night

local wentHome, returned, cooledOff, stormedOff, mostAsleep = 0, 0, 0, 0, 0
local sleptIn: { [number]: boolean } = {} -- the lodges campers have slept in, 38 by 28 studs, by cabin slot
local counselors: { [any]: any } = {} -- where each last stood and since when
local block, blockLeft = "", 0
local canGo = false -- whether both places in PLACE have been there since the bell rang
local blocks: { [string]: number } = {} -- how many times the camp's clock showed each block
-- By block, of the campers free to answer its bell, how many were where it sends them, or on the way, as it ended.
local answered: { [string]: { there: number, all: number } } = {}
local PLACE = {
	breakfast = "Mess Hall",
	lunch = "Mess Hall",
	dinner = "Mess Hall",
	campfire = "Campfire Ring",
	lightsOut = "Asleep",
}

local function nearestCar(at: any): number
	local nearest = math.huge
	for _, car in camp:GetChildren() do
		if car.Name == "Car" then
			nearest = math.min(nearest, (car.PrimaryPart.Position - at).Magnitude)
		end
	end
	return nearest
end

local function prompt(folder: any, action: string, title: string?): any
	for _, found in folder:GetDescendants() do
		if found.ClassName == "ProximityPrompt" and found.ActionText == action then
			if not title or string.find(found.ObjectText, title, 1, true) then
				return found
			end
		end
	end
	return nil
end

local function watchCampers()
	countArrivals()
	local now = world.now
	for _, model in camp.Counselors:GetChildren() do
		local c = counselors[model] or {}
		counselors[model] = c
		local at = model.PrimaryPart.Position
		if at ~= c.at then
			c.at, c.moved = at, now
		end
		check(now - c.moved < COUNSELOR_SECONDS, `{model} is stuck at {at}`)
	end
	local here = {}
	local asleep = 0
	local sleepers: { [number]: number } = {} -- by cabin slot
	for _, model in camp.Campers:GetChildren() do
		here[model] = true
		local s = seen[model]
		local at, status = model.PrimaryPart.Position, model:GetAttribute("Status")
		local straying = prompt(model, "Call back") ~= nil -- its status still says where it was
		if status == "Asleep" and not straying then
			asleep += 1
			local lodge
			for slot, cabin in Sites.CABINS do
				if math.abs(at.X - cabin.x) <= 19 and math.abs(at.Z - cabin.z) <= 14 then
					lodge = slot
				end
			end
			check(lodge ~= nil, `{s.name} is asleep at {at}, in no lodge`)
			if lodge then
				sleptIn[lodge] = true
				sleepers[lodge] = (sleepers[lodge] or 0) + 1
			end
		end
		-- On its way out, missing or not: too soon after being called back, or past the fence and still not missing.
		if s.calledBack and (straying or model:GetAttribute("Missing")) then
			local stayed = now - s.calledBack
			check(stayed >= MissingRules.LEAVES_SAD, `{s.name} strayed again {stayed} s after being called back`)
		end
		s.out = if straying and MissingRules.isOutside(at.X, at.Z) then s.out or now else nil
		check(not s.out or now - s.out <= TICK, `{s.name} is past the fence and not missing`)
		if status ~= s.status then
			if s.status == "Heading back to camp" then
				returned += 1
			elseif s.status and string.find(s.status, "^Cooling off") then
				cooledOff += 1
			end
			if status == "Storming off" then
				stormedOff += 1
			end
			s.status, s.since, s.moved = status, now, now
		end
		if at ~= s.at then
			s.at, s.moved = at, now
		end
		check(at == at and at.Magnitude < 5000, `{s.name} is off the map`)
		local who = `{s.name} ("{status}")`
		for _, walking in WALKING do
			if string.sub(status, 1, #walking) == walking then
				check(now - s.moved < 2, `{who} is stuck at {at}`)
			end
		end
		local limit = if status == "Waiting for a ride" then RIDE_SECONDS else STATUS_SECONDS
		-- With nothing built, wandering about is all there is to do, all day.
		local from = if string.find(status, "^Bored") or string.find(status, "^Hungry") then s.moved else s.since
		check(model:GetAttribute("Missing") or now - from < limit, `{who} has done nothing else for {limit} s`)
		check(now - s.came < STAY_SECONDS, `{who} never went home`)
	end
	mostAsleep = math.max(mostAsleep, asleep)
	local levels = {}
	for slot, level in string.split(published("CabinLevels"), ",") do
		levels[slot] = tonumber(level)
	end
	local beds = Economy.slotBeds(config, levels)
	for slot, count in sleepers do
		check(count <= (beds[slot] or 0), `{count} asleep in cabin {slot}, with {beds[slot] or 0} beds`)
	end
	for model, s in seen do
		if not here[model] then
			seen[model] = nil
			-- One whose car is there already gets straight in.
			if s.status == "Waiting for a ride" or s.status == "Going home" then
				wentHome += 1
				check(nearestCar(s.at) < 10, `{s.name} went home with no car there`)
			else
				check(false, `{s.name} ("{s.status}") vanished`)
			end
		end
	end
end

-- A new season or a new director clears the camp.
local function cleared()
	check(#camp.Campers:GetChildren() == 0, "campers stayed on in a new camp")
	table.clear(seen)
end

local function watchBells()
	local now = CampDay.at(CampDay.DEFAULT, world.now - opened)
	blockLeft = now.left
	if now.block.id ~= block then
		block = now.block.id
		canGo = true
	elseif blockLeft == 1 then
		local shown = world.workspace:GetAttribute("CampTime")
		local right = string.find(shown, now.block.name, 1, true) ~= nil
		check(right, `the clock says "{shown}" at {now.block.name}`)
		blocks[block] = (blocks[block] or 0) + (if right then 1 else 0)
	end
	canGo = canGo and owns("messHall") and owns("campfire")
	local place = PLACE[block]
	if place and blockLeft == 1 and canGo then
		local count = answered[block] or { there = 0, all = 0 }
		answered[block] = count
		for _, model in camp.Campers:GetChildren() do
			local status = model:GetAttribute("Status")
			local busy = goingHome(status)
				or status == "Arriving"
				or status == "Heading back to camp"
				or status == "Storming off"
				or model:GetAttribute("FightState")
				or model:GetAttribute("Missing")
			if not busy then
				count.all += 1
				count.there += if string.find(status, place, 1, true) or status == "Going to bed" then 1 else 0
			end
		end
	elseif block == "breakfast" and blockLeft == 1 then
		for _, model in camp.Campers:GetChildren() do
			check(model:GetAttribute("Status") ~= "Asleep", `{model} slept through breakfast`)
		end
	end
end

local ann, ben
local brokenUp, rescues, calledBack, atFence = 0, 0, 0, 0
local onCounselor = false -- whether fights are left to the counselor
local since: { [any]: number } = {} -- when a prompt was first seen

local function paidBonus(by: any)
	local own = books.staff[by]
	if own then
		own.cash += Team.DEFAULT.rescueBonus * Economy.incomeMultiplier(config, own.rebirths, false)
	end
end

local function callBack(straying: any)
	local camper = straying.Parent
	while not seen[camper] do
		camper = camper.Parent
	end
	world.press(ben, straying)
	check(straying.Parent == nil, `{ben} called nobody back`)
	seen[camper].calledBack = world.now
	calledBack += 1
	paidBonus(ben)
end

-- Ann breaks up the first fight and the second runs its course; Ben breaks up the rest. She brings back the first camper
-- lost for a while, and Ben, who is paid for it, the rest. Ben also calls back campers on their way out: one after two
-- rescues, one just past the fence (watchFence), and all of them once the camp has its campfire.
local function keepWatch()
	local fight = ann.Parent and prompt(camp.Fights, "Break up")
	if fight and brokenUp + stormedOff ~= 1 and not onCounselor then
		local by = if brokenUp == 0 then ann else ben
		world.press(by, fight)
		brokenUp += 1
		check(fight.Parent == nil, `{by} didn't break up a fight`)
	end
	local lost = prompt(camp.Campers, "Bring back")
	if lost then
		since[lost] = since[lost] or world.now
		if world.now - since[lost] >= 20 then
			local by = if rescues == 0 then ann else ben
			world.press(by, lost)
			check(lost.Parent == nil, `{by} brought nobody back`)
			rescues += 1
			paidBonus(by)
		end
	end
	local straying = rescues > 1 and (calledBack == atFence or owns("campfire")) and prompt(camp.Campers, "Call back")
	if straying then
		callBack(straying)
	end
end

-- One camper is called back at the last moment: past the fence, but not yet counted missing.
local function watchFence()
	if rescues == 0 or atFence > 0 then
		return
	end
	for _, model in camp.Campers:GetChildren() do
		local at = model.PrimaryPart.Position
		local straying = MissingRules.isOutside(at.X, at.Z) and prompt(model, "Call back")
		if straying then
			callBack(straying)
			local status = model:GetAttribute("Status")
			check(status == "Heading back to camp", `{model} was called back past the fence and is "{status}"`)
			atFence += 1
			return
		end
	end
end

-- Plays until `done` or for `seconds`, whichever is first; `act` runs once a second.
local function play(seconds: number, act: (() -> ())?, done: (() -> boolean)?): boolean
	local ends = world.now + seconds
	while world.now < ends and #world.errors + #world.warnings == 0 do
		world.step(FRAME)
		watchCampers()
		watchBells()
		watchFence()
		if world.now % 1 == 0 then
			if done and done() then
				return true
			end
			if act then
				act()
			end
		end
	end
	return false
end

-- Buys with the camp's cash once there is enough. `ask` presses the pad or sends what the HUD sends.
local function buy(cost: number, ask: () -> ()): boolean
	if books.camp < cost then
		return false
	end
	books.camp -= cost
	ask()
	return true
end
local function buyActivity(by: any, id: string): boolean
	local activity = Economy.activity(id)
	return buy(activity.cost, function()
		world.press(by, prompt(camp.Dynamic, "Build", activity.name))
	end)
end
-- Buys the first of `ids` not yet owned; true once all are.
local function build(by: any, ids: { string }): boolean
	for _, id in ids do
		if not owns(id) then
			buyActivity(by, id)
			return false
		end
	end
	return true
end
local function told(player: any, text: string): boolean
	for _, line in world.told[player] or {} do
		if string.find(line, text, 1, true) then
			return true
		end
	end
	return false
end
-- Whether the site stands built: no lot with its for-sale sign.
local function stands(site: string): boolean
	local model = camp.Sites:FindFirstChild(site)
	return model ~= nil and not model:FindFirstChild("ForSale")
end
local function cabinSite(slot: number): string
	for _, site in Sites.all() do
		if site.w > 0 and site.x == Sites.CABINS[slot].x and site.z == Sites.CABINS[slot].z then
			return site.id
		end
	end
	error(`no site for cabin {slot}`)
end

-- The story --------------------------------------------------------------------------------------

local did: { [string]: any } = {}
local function saved(userId: number): any
	return world.store[`player_{userId}`]
end

local function story()
	-- A new camp, on the starting cash. Ben joins a minute later.
	books.camp = config.startingCash
	ann = world.join("Ann", ANN)
	while published("Activities") == nil and #world.errors == 0 and world.now < opened + 30 do
		world.step(FRAME) -- her save is loading
	end
	play(60)
	did.annDirects = ann:GetAttribute("Role") == "director"
	local at = ann.Character.PrimaryPart.Position
	did.annSpawned = at.X == Sites.SPAWN.x and at.Z == Sites.SPAWN.z
	ben = world.join("Ben", BEN)
	books.staff[ben] = { cash = config.startingCash, rebirths = 0 }
	play(1)
	did.benStaff = ben:GetAttribute("Role") == "staff"

	-- Nothing they may not do goes through: the books show no cash moved.
	world.ask(ann, "activity", "campfire")
	world.ask(ben, "activity", "messHall")
	play(1)
	world.ask(ben, "rebirth")
	world.ask(ann, "rebirth")
	play(1)
	world.ask(ann, "cabin", 2)
	play(1)
	did.refused = told(ann, "Not enough cash")
		and told(ann, "A new season needs")
		and told(ann, "opens in Season 2")
		and told(ben, "The director hasn't let staff spend")
		and told(ben, "Only the director can do that")
		and published("Activities") == ""

	-- With nothing to eat or do, campers wander off and fight.
	did.trouble = play(4 * DAY, keepWatch, function()
		return brokenUp > 1 and stormedOff > 0 and rescues > 1 and atFence > 0 and calledBack > atFence
	end)

	-- A counselor, who breaks up the next fight.
	onCounselor = true
	did.hired = play(2 * DAY, function()
		keepWatch()
		if published("Counselors") == 0 then
			buy(Economy.counselorCost(config, 0, 0), function()
				world.press(ann, prompt(camp.Dynamic, "Hire"))
			end)
		end
	end, function()
		return published("Counselors") == 1
			and #camp.Counselors:GetChildren() == 1
			and told(ann, "A counselor broke up")
	end)
	onCounselor = false

	-- The first season's buildings.
	did.built = play(3 * DAY, function()
		keepWatch()
		build(ann, { "messHall", "hammocks", "campfire" })
	end, function()
		return owns("messHall") and owns("hammocks") and owns("campfire")
	end)
	for _, id in { "messHall", "hammocks", "campfire" } do
		did.built = did.built and stands(Sites.activitySite(id))
	end

	-- Season 2: the camp starts over, and Ben earns it too.
	did.saved = play(2 * DAY, keepWatch, function()
		return books.camp >= Economy.rebirthCost(config, 0)
	end)
	did.full = mostCampers
	-- Nothing but the autosave has written this.
	did.autosaved = #saved(ANN).activities == 3
		and saved(ANN).counselors == 1
		and saved(ANN).lock ~= nil
		and saved(BEN).cash > config.startingCash
	world.press(ann, prompt(camp.Dynamic, "Start (resets camp)"))
	books.camp = config.startingCash
	books.staff[ben].rebirths = 1
	cleared()
	play(1)
	did.season = published("Rebirths") == 1
		and published("Activities") == ""
		and published("Counselors") == 0
		and #camp.Counselors:GetChildren() == 0
		and told(ben, "You earned this season too")
	did.seasonSaved = saved(ANN).rebirths == 1 and saved(BEN).rebirths == 1

	-- Ben buys shoes with his own pay and, once Ann lets staff spend, the Mess Hall with the camp's cash. Ann adds a
	-- second cabin.
	books.staff[ben].cash -= Speed.DEFAULT.shoesCost
	world.ask(ben, "shoes")
	world.ask(ann, "staffSpend", true)
	play(1)
	did.shoes = ben:GetAttribute("TrailShoes") == true
		and ben.Character.Humanoid.WalkSpeed == Speed.walkSpeed(Speed.DEFAULT, false, true)
		and published("StaffCanSpend") == true
	did.cabin = play(DAY, function()
		keepWatch()
		if build(ben, { "messHall" }) and published("Capacity") == Economy.capacity(config, { 1 }) then
			buy(Economy.cabinCost(config, 1), function()
				world.ask(ann, "cabin", 2)
			end)
		end
	end, function()
		return published("CabinLevels") == "1,1"
	end)
	-- With something to do again, campers stay in at night: more sleep than the first cabin has beds, some in the second.
	did.slept = play(3 * DAY, function()
		keepWatch()
		build(ann, { "hammocks", "campfire" })
	end, function()
		return mostAsleep > Economy.capacity(config, { 1 }) and sleptIn[2] == true
	end)
	did.cabin = did.cabin and stands(cabinSite(2)) and not stands(cabinSite(3))
	-- A day with the Mess Hall and the Campfire Ring both up, so every bell with a place to send campers is heard.
	play(DAY, function()
		keepWatch()
		build(ann, { "campfire" })
	end, function()
		return owns("campfire")
	end)
	play(DAY, keepWatch)

	-- Ann leaves, and Ben runs the camp from his own save.
	did.annOwned = published("Activities")
	local annLeft, benOwn = books.camp, books.staff[ben].cash
	books.staff[ben] = nil
	books.camp = benOwn
	world.leave(ann)
	cleared()
	play(5)
	did.annSave, did.annCash = saved(ANN), annLeft
	did.handedOver = ben:GetAttribute("Role") == "director" and told(ben, "you now run the camp, from your own save")
	did.benBuilds = play(DAY / 2, function()
		keepWatch()
		build(ben, { "messHall" })
	end, function()
		return owns("messHall") and published("Campers") > 2
	end)

	-- She comes back to work for him, on the save she left.
	ann = world.join("Ann", ANN)
	books.staff[ann] = { cash = annLeft, rebirths = 1 }
	play(1)
	did.annBack = ann:GetAttribute("Role") == "staff"
	play(60, keepWatch)
	countArrivals()
	did.annOwn, did.benCash = books.staff[ann].cash, books.camp
	world.close(FRAME)
end

describe("a whole camp", function()
	it("plays through without a script error or warning", function()
		local ok, err = pcall(story)
		expect(world.errors).toEqual({})
		expect(world.warnings).toEqual({})
		expect(err).toBe(nil)
		expect(ok).toBe(true)
		expect(next(world.kicked)).toBe(nil)
	end)

	-- Every tick's cash against the prices, and every camper's every step: see check().
	it("keeps the books straight and every camper on the move", function()
		expect(problems).toEqual({})
	end)

	it("plays two camp days or more, every bell rung", function()
		expect(world.now - opened >= 2 * DAY).toBe(true)
		for _, part in { CampDay.DEFAULT.day, CampDay.DEFAULT.night } do
			for _, b in part do
				expect(`{b.id} {(blocks[b.id] or 0) >= 2}`).toBe(`{b.id} true`)
			end
		end
	end)

	it("fills up, keeps the rest waiting and sends campers home by car", function()
		expect(did.full).toBe(Economy.capacity(config, { 1 }))
		expect(mostWaiting > 0).toBe(true)
		expect(wentHome > 0).toBe(true)
		expect(arrivals > did.full).toBe(true)
	end)

	-- Most, not all: one may finish a meal first, or have slipped away. In a short game every camper can be busy as a
	-- block or two end.
	it("sends campers where the bell says", function()
		local unseen = 0
		for id in PLACE do
			local count = answered[id] or { there = 0, all = 0 }
			unseen += if count.all == 0 then 1 else 0
			expect(`{id} {count.all == 0 or count.there > count.all / 2}`).toBe(`{id} true`)
		end
		expect(unseen <= 2).toBe(true)
	end)

	it("makes the first to join the director and the next staff, at the camp's spawn", function()
		expect(did.annDirects).toBe(true)
		expect(did.annSpawned).toBe(true)
		expect(did.benStaff).toBe(true)
	end)

	it("refuses what can't be bought yet, and staff who may not spend", function()
		expect(did.refused).toBe(true)
	end)

	it("sees fights broken up and fought out, both sides cooling off", function()
		expect(did.trouble).toBe(true)
		expect(brokenUp > 1 and stormedOff > 0).toBe(true)
		expect(cooledOff >= 2).toBe(true)
	end)

	it("works out the hiding spots after building the world, before the first tick", function()
		expect(spotsAsked).toEqual({ at = opened, worldUp = true })
	end)

	it("brings lost campers back inside, and calls back one on its way out", function()
		expect(atFence > 0 and calledBack > atFence).toBe(true)
		expect(rescues > 1).toBe(true)
		expect(returned > 0).toBe(true)
	end)

	it("hires a counselor, who breaks up a fight, and builds the first season's activities", function()
		expect(did.hired).toBe(true)
		expect(did.built).toBe(true)
	end)

	it("starts a new season for the director and the staff who earned it, then fills a second cabin", function()
		expect(did.saved).toBe(true)
		expect(did.season).toBe(true)
		expect(did.cabin).toBe(true)
		expect(did.slept).toBe(true)
	end)

	it("sells staff shoes for their own pay and lets them spend the camp's cash when the director says so", function()
		expect(did.shoes).toBe(true)
	end)

	it("hands the camp to staff when the director leaves, each on their own save", function()
		expect(did.handedOver).toBe(true)
		expect(did.benBuilds).toBe(true)
		expect(did.annBack).toBe(true)
	end)

	it("saves while playing, and at each new season", function()
		expect(did.autosaved).toBe(true)
		expect(did.seasonSaved).toBe(true)
	end)

	it("saves everyone's camp to the cent and lets go of the save", function()
		expect(did.annSave.cash).toBeCloseTo(did.annCash, 1e-6)
		expect(did.annSave.lock).toBe(nil)
		expect(did.annSave.cabinLevels).toEqual({ 1, 1 })
		expect(table.concat(did.annSave.activities, ",")).toBe(did.annOwned)
		expect(did.annSave.rebirths).toBe(1)
		expect(saved(ANN).cash).toBeCloseTo(did.annOwn, 1e-6)
		expect(saved(ANN).lock).toBe(nil)
		expect(saved(BEN).cash).toBeCloseTo(did.benCash, 1e-6)
		expect(saved(BEN).lock).toBe(nil)
		expect(saved(BEN).rebirths).toBe(1)
		expect(saved(BEN).trailShoes).toBe(true)
	end)
	it("keeps every save under its own player's key, with none for the team", function()
		local keys = {}
		for key in world.store do
			table.insert(keys, key)
		end
		table.sort(keys)
		expect(keys).toEqual({ `player_{ANN}`, `player_{BEN}` })
	end)
end)
