--!nocheck
-- Runs a whole camp through the real server code (src/server) on the stand-ins in tests/roblox.luau. Ann directs and
-- Ben works for them: days of arrivals and bells, buildings bought and a counselor hired, fights, campers lost and
-- brought back, a new season, and a change of director. It fails on any script error or warning, a camper who gets
-- stuck, or a cash total that the prices don't explain. It can't show what the engine or the client does: physics,
-- collisions, how anything looks or sounds, frame rate, the HUD.

local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Rating = require("../src/shared/Rating")
local Roblox = require("./roblox")
local Seasons = require("../src/shared/Seasons")
local Speed = require("../src/shared/Speed")
local Team = require("../src/shared/Team")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local FRAME = 1 / 4 -- seconds a step: a power of two, so the camp's ticks are exactly TICK apart
local TICK = 0.5
local DAY = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
local ANN, BEN = 11, 22

local world = Roblox.new(1)

-- What went wrong, and when.
local problems = {}
local function check(ok: boolean, text: string)
	if not ok and #problems < 20 then
		table.insert(problems, `{world.now} s: {text}`)
	end
end

world.start()
while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") do
	assert(#world.errors == 0 and world.now < 60, `the server didn't start: {world.errors[1]}`)
	world.step(FRAME)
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
		books.stars = Rating.stars({
			happiness = 1,
			present = 0,
			missing = missing,
			activitiesOwned = owned(),
			activitiesTotal = Seasons.activitiesTotal(published("Rebirths"), {}),
		})
	end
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
local STAY_SECONDS = 2.5 * DAY -- a stay is up to 900 s, held up by fights, straying and the night

local wentHome, returned, cooledOff, stormedOff = 0, 0, 0, 0
local block, blockLeft = "", 0
local blocks: { [string]: number } = {} -- how many times each bell rang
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

local function watchCampers()
	countArrivals()
	local now = world.now
	local here = {}
	for _, model in camp.Campers:GetChildren() do
		here[model] = true
		local s = seen[model]
		local at, status = model.PrimaryPart.Position, model:GetAttribute("Status")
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
		check(model:GetAttribute("Missing") or now - s.since < limit, `{who} has done nothing else for {limit} s`)
		check(now - s.came < STAY_SECONDS, `{who} never went home`)
	end
	for model, s in seen do
		if not here[model] then
			seen[model] = nil
			if s.status == "Waiting for a ride" then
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
		blocks[block] = (blocks[block] or 0) + 1
	elseif blockLeft == 1 then
		local shown = world.workspace:GetAttribute("CampTime")
		check(string.find(shown, now.block.name, 1, true) ~= nil, `the clock says "{shown}" at {now.block.name}`)
	end
	local place = PLACE[block]
	if place and blockLeft == 1 and owns("messHall") and owns("campfire") then
		local count = answered[block] or { there = 0, all = 0 }
		answered[block] = count
		for _, model in camp.Campers:GetChildren() do
			local status = model:GetAttribute("Status")
			local busy = goingHome(status)
				or status == "Heading back to camp"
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

local ann, ben
local brokenUp, rescues = 0, 0
local since: { [any]: number } = {} -- when a prompt was first seen

-- Ann breaks up fights, but leaves the second to run its course. She brings back the first camper lost for a while, and
-- Ben, who is paid for it, the rest.
local function keepWatch()
	local fight = ann.Parent and prompt(camp.Fights, "Break up")
	if fight and brokenUp + stormedOff ~= 1 then
		world.press(ann, fight)
		brokenUp += 1
		check(fight.Parent == nil, "a fight went on after it was broken up")
	end
	local lost = prompt(camp.Campers, "Bring back")
	if lost then
		since[lost] = since[lost] or world.now
		if world.now - since[lost] >= 20 then
			local by = if rescues == 0 then ann else ben
			world.press(by, lost)
			rescues += 1
			local own = books.staff[by]
			if own then
				own.cash += Team.DEFAULT.rescueBonus * Economy.incomeMultiplier(config, own.rebirths, false)
			end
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

-- The story --------------------------------------------------------------------------------------

local did: { [string]: any } = {}
local function saved(userId: number): any
	return world.store[`player_{userId}`]
end

local function story()
	-- A new camp, on the starting cash. Ben joins a minute later.
	books.camp = config.startingCash
	ann = world.join("Ann", ANN)
	play(60)
	did.annDirects = ann:GetAttribute("Role") == "director"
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
	did.trouble = play(2 * DAY, keepWatch, function()
		return brokenUp > 0 and stormedOff > 0 and rescues > 1
	end)

	-- The first season's buildings and a counselor.
	did.built = play(3 * DAY, function()
		keepWatch()
		build(ann, { "messHall", "hammocks", "campfire" })
	end, function()
		return owns("messHall") and owns("hammocks") and owns("campfire")
	end)
	did.hired = play(DAY, function()
		keepWatch()
		if published("Counselors") == 0 then
			buy(Economy.counselorCost(config, 0, 0), function()
				world.press(ann, prompt(camp.Dynamic, "Hire"))
			end)
		end
	end, function()
		return published("Counselors") == 1 and #camp.Counselors:GetChildren() == 1
	end)

	-- Season 2: the camp starts over, and Ben earns it too.
	did.saved = play(2 * DAY, keepWatch, function()
		return books.camp >= Economy.rebirthCost(config, 0)
	end)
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

	-- Ben buys shoes with his own pay and, once Ann lets staff spend, the Mess Hall with the camp's cash. Ann adds a
	-- second cabin.
	books.staff[ben].cash -= Speed.DEFAULT.shoesCost
	world.ask(ben, "shoes")
	world.ask(ann, "staffSpend", true)
	play(1)
	did.shoes = ben:GetAttribute("TrailShoes") == true and published("StaffCanSpend") == true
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

	-- Ann leaves, and Ben runs the camp from his own save.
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
		expect(mostCampers).toBe(Economy.capacity(config, { 1 }))
		expect(mostWaiting > 0).toBe(true)
		expect(wentHome > 0).toBe(true)
		expect(arrivals > mostCampers).toBe(true)
	end)

	it("sends campers where the bell says", function()
		for id in PLACE do
			local count = answered[id] or { there = 0, all = 0 }
			expect(`{id} {count.all > 0 and count.there == count.all}`).toBe(`{id} true`)
		end
	end)

	it("makes the first to join the director and the next staff", function()
		expect(did.annDirects).toBe(true)
		expect(did.benStaff).toBe(true)
	end)

	it("refuses what can't be bought yet, and staff who may not spend", function()
		expect(did.refused).toBe(true)
	end)

	it("sees fights broken up and fought out, both sides cooling off", function()
		expect(did.trouble).toBe(true)
		expect(brokenUp > 0 and stormedOff > 0).toBe(true)
		expect(cooledOff >= 2).toBe(true)
	end)

	it("brings lost campers back inside", function()
		expect(rescues > 1).toBe(true)
		expect(returned > 0).toBe(true)
	end)

	it("builds the first season's activities and hires a counselor", function()
		expect(did.built).toBe(true)
		expect(did.hired).toBe(true)
	end)

	it("starts a new season for the director and the staff who earned it, then sells the second cabin", function()
		expect(did.saved).toBe(true)
		expect(did.season).toBe(true)
		expect(did.cabin).toBe(true)
	end)

	it("sells staff shoes for their own pay and lets them spend the camp's cash when the director says so", function()
		expect(did.shoes).toBe(true)
	end)

	it("hands the camp to staff when the director leaves, each on their own save", function()
		expect(did.handedOver).toBe(true)
		expect(did.benBuilds).toBe(true)
		expect(did.annBack).toBe(true)
	end)

	it("saves everyone's camp to the cent and lets go of the save", function()
		expect(did.annSave.cash).toBeCloseTo(did.annCash, 1e-6)
		expect(did.annSave.lock).toBe(nil)
		expect(did.annSave.cabinLevels).toEqual({ 1, 1 })
		expect(did.annSave.activities).toEqual({ "messHall" })
		expect(did.annSave.rebirths).toBe(1)
		expect(saved(ANN).cash).toBeCloseTo(did.annOwn, 1e-6)
		expect(saved(ANN).lock).toBe(nil)
		expect(saved(BEN).cash).toBeCloseTo(did.benCash, 1e-6)
		expect(saved(BEN).lock).toBe(nil)
		expect(saved(BEN).rebirths).toBe(1)
		expect(saved(BEN).trailShoes).toBe(true)
	end)
end)
