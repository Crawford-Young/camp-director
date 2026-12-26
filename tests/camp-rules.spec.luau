--!nocheck
-- Rules a player would miss first, run through the real server code (src/server) on the stand-ins in tests/roblox.luau:
-- a camp in its third season, with cash to spare. A long fight takes stars and gives them back; a counselor's outfit is
-- the director's pick, on every counselor and the ones hired later; a bed rests the tired; 2x Cash scales the
-- director's camp and its owner's own pay, nobody else's; one of two fighters storms off and
-- walks out of camp; the Head Counselor beam goes with each player's own pass. tests/whole-camp.spec.luau plays the
-- whole game. Not --!strict: the stand-ins take any property.

local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Fights = require("../src/shared/Fights")
local Harness = require("./harness")
local Looks = require("../src/shared/Looks")
local MissingRules = require("../src/shared/MissingRules")
local Needs = require("../src/shared/Needs")
local Outfits = require("../src/shared/Outfits")
local Products = require("../src/shared/Products")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Team = require("../src/shared/Team")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local FRAME = 1 / 4 -- a power of two, so the camp's ticks are exactly TICK apart
local TICK = 0.5
local DAY = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
local CAMPER_WALK = 8 -- studs a second: CampService's WALK_SPEED
local ANN, BEN = 11, 22
local SEASONS_DONE = 2 -- so both are in their third season

-- Cash enough for everything, and little enough for Lune to keep an attribute's dollars whole.
local save = SaveData.default(2e6, 3)
save.rebirths = SEASONS_DONE
-- Something to do, so the camp has stars to lose, but nothing to eat: campers go hungry, and their moods fall until
-- they fight.
save.activities = { "craftHut", "soccer", "basketball" }
-- A seed whose campers are tired by bedtime, or a bed that rests nobody would go unnoticed.
local world = Roblox.new(2, { [`player_{ANN}`] = save, [`player_{BEN}`] = table.clone(save) })
world.passes[ANN] = { [Products.gamePasses.cash2x] = true }

world.start()
while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
	world.step(FRAME)
end
local state = world.ReplicatedStorage:FindFirstChild("CampState")
local camp = world.workspace:FindFirstChild("Camp")

local function published(name: string): any
	return state:GetAttribute(name)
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

-- Whether the last step was one of the server's ticks, which publish the camp's numbers all at once. Between two, a new
-- camper is in camp before the cash shows its fee.
local ticked = false
world.onSet(state, "CanHire", function()
	ticked = true
end)

-- What the story saw, for the checks at the end.
local did: { [string]: any } = {}

-- The first camper to storm off a fight, followed until it counts as missing or is put to something else, and the one it
-- fought. They are only watched: nobody in the story calls either back.
local fighting: { any } = {} -- the campers in a fight a step ago
local stormer: any, rival: any, stormerAt: any = nil, nil, nil
local function followStormer()
	if not did.storm then
		local storming, before = {}, fighting
		fighting = {}
		for _, model in camp.Campers:GetChildren() do
			if model:GetAttribute("Status") == "Storming off" then
				table.insert(storming, model)
			elseif model:GetAttribute("FightState") == "fighting" then
				table.insert(fighting, model)
			end
		end
		if #storming > 0 then
			stormer, stormerAt = storming[1], storming[1].PrimaryPart.Position
			local index = table.find(before, stormer)
			rival = before[if index == 1 then 2 else 1]
			did.storm = {
				fighters = #before,
				fought = index ~= nil,
				storming = #storming,
				rival = rival:GetAttribute("FightState"),
				inCamp = not MissingRules.isOutside(stormerAt.X, stormerAt.Z),
				rivalLeft = false,
				steps = 0,
				shortest = math.huge,
				longest = 0,
			}
		end
	elseif stormer then
		local storm, at = did.storm, stormer.PrimaryPart.Position
		local moved = math.sqrt((at.X - stormerAt.X) ^ 2 + (at.Z - stormerAt.Z) ^ 2)
		storm.longest, stormerAt = math.max(storm.longest, moved), at
		if rival:GetAttribute("Status") == "Storming off" or rival:GetAttribute("Missing") then
			storm.rivalLeft = true
		end
		local status, missing = stormer:GetAttribute("Status"), stormer:GetAttribute("Missing")
		if missing or status ~= "Storming off" then
			storm.ended = { status = status, outside = MissingRules.isOutside(at.X, at.Z) }
			stormer = nil
		else
			storm.steps += 1
			storm.shortest = math.min(storm.shortest, moved)
		end
	end
end

-- Steps until `done` or for `seconds`, whichever is first; `each` runs every step.
local function play(seconds: number, done: (() -> boolean)?, each: (() -> ())?): boolean
	local ends = world.now + seconds
	while world.now < ends and #world.errors + #world.warnings == 0 do
		ticked = false
		world.step(FRAME)
		followStormer()
		if each then
			each()
		end
		if done and done() then
			return true
		end
	end
	return false
end

-- Fights: stars -----------------------------------------------------------------------------------

-- The camp's exact stars, which only the income shows.
local function exactStars(present: number): number
	local perCamper = published("IncomePerMinute")
		/ Economy.incomePerMinute(config, present, 0, published("Multiplier"))
	return (perCamper - 1) / config.tuitionPerStar
end
local function presentCampers(): number
	local present = 0
	for _, model in camp.Campers:GetChildren() do
		local status = model:GetAttribute("Status")
		if not model:GetAttribute("Missing") and status ~= "Going home" and status ~= "Waiting for a ride" then
			present += 1
		end
	end
	return present
end

local function bringBack(by: any)
	local lost = prompt(camp.Campers, "Bring back")
	if lost then
		world.press(by, lost)
	end
end

-- Each time the stars moved by more than half a penalty: how much, how long the latest fight had run by then, and
-- whether it was over.
local steps: { { by: number, at: number, over: boolean } } = {}
-- The most stars that activities alone can add in a tick: every camper filling one of its three needs, and happiness
-- worth three stars.
local ACTIVITIES_MOVE = Needs.FILL_RATE * TICK / Needs.MAX
-- Leaves the fights alone until the stars have gone down and then come back up. `also` runs every step.
local function watchFights(rescuer: any, also: () -> ())
	local fight: any, began = nil, 0
	local before: number?, presentBefore, missingBefore = nil, 0, 0
	did.lostAndRegained = play(6 * DAY, function()
		local count = #steps
		return count > 1 and steps[count].by > 0 and steps[count - 1].by < 0
	end, function()
		also()
		if not ticked then
			return
		end
		local present, missing = presentCampers(), published("Missing")
		local stars = if present > 0 then exactStars(present) else nil
		-- A camper coming, going or lost moves the stars too, and stars at 0 can't fall: those ticks say nothing about
		-- the fight.
		local steady = present == presentBefore and missing == missingBefore
		local now = camp.Fights:GetChildren()[1] -- the camp is too small for two at once
		if fight and steady and stars and before and stars > 0 and before > 0 then
			if math.abs(stars - before) > Fights.STAR_PENALTY / 2 then
				table.insert(steps, { by = stars - before, at = world.now - began, over = now ~= fight })
			end
		end
		before, presentBefore, missingBefore = stars, present, missing
		if now and now ~= fight then
			fight, began = now, world.now
		end
		bringBack(rescuer)
	end)
end

-- Outfits -----------------------------------------------------------------------------------------

-- Whether there are `count` counselors and each wears `outfit`.
local function dressed(count: number, outfit: string): boolean
	local models = camp.Counselors:GetChildren()
	if #models ~= count then
		return false
	end
	for _, model in models do
		local index = tonumber(string.match(model.Name, "%d+"))
		local look = Looks.counselor(index, false, outfit)
		for name, color in { UpperTorso = look.shirt, LeftUpperLeg = look.shorts } do
			local part = model:FindFirstChild(name, true)
			if not part then
				return false
			end
			for i, value in { part.Color.R, part.Color.G, part.Color.B } do
				if math.abs(value * 255 - color[i]) > 1 then
					return false
				end
			end
		end
	end
	return true
end

local function hire(by: any)
	local before = published("Counselors")
	world.press(by, prompt(camp.Dynamic, "Hire"))
	play(5, function()
		return published("Counselors") == before + 1
	end)
end

-- Sleep -------------------------------------------------------------------------------------------

-- Over a day, how much of the campers' time asleep they feel tired, from 0 to 1. `also` runs every step.
local function tiredAsleep(also: () -> ()): number
	local asleep, tired = 0, 0
	play(DAY, nil, function()
		also()
		for _, model in camp.Campers:GetChildren() do
			if model:GetAttribute("Status") == "Asleep" then
				asleep += 1
				tired += if model:GetAttribute("Feeling") == "tired" then 1 else 0
			end
		end
	end)
	return tired / asleep
end

-- Cash --------------------------------------------------------------------------------------------

-- What campers paid in tuition and in arrival fees, and what they should have by the stars shown. Those are rounded to
-- halves, so up to a quarter star off: at 3 stars or more that is up to 6% of a fee, and 3% of tuition, which stars
-- move less.
type Book = { tuition: { paid: number, due: number }, fees: { paid: number, due: number } }

-- Returns a book, and what to call every step to keep it while campers are all that moves the camp's cash.
local function keepBook(multiplier: number): (Book, () -> ())
	local book: Book = { tuition = { paid = 0, due = 0 }, fees = { paid = 0, due = 0 } }
	local known: { [any]: boolean } = {}
	local before: number?
	return book,
		function()
			if not ticked then
				return
			end
			local arrived = 0
			for _, model in camp.Campers:GetChildren() do
				arrived += if known[model] then 0 else 1
				known[model] = true
			end
			local cash, stars = published("Cash"), published("Stars")
			local tuition = TICK * Economy.tuitionPerSecond(config, presentCampers(), stars, multiplier)
			if before and arrived == 0 then
				book.tuition.paid += cash - before
				book.tuition.due += tuition
			elseif before then
				book.fees.paid += cash - before - tuition
				book.fees.due += arrived * Economy.fee(config, stars, multiplier)
			end
			before = cash
		end
end

-- The story ---------------------------------------------------------------------------------------

-- What `player`, on staff, is paid in ten seconds.
local function paidInTen(player: any): number
	play(TICK, function()
		return player:GetAttribute("OwnCash") ~= nil
	end)
	local before = player:GetAttribute("OwnCash")
	play(10)
	return player:GetAttribute("OwnCash") - before
end
local function pay(owns2x: boolean): number
	return 10 * Team.DEFAULT.payPerSecond * Economy.incomeMultiplier(config, SEASONS_DONE, owns2x)
end

local function story()
	local ann = world.join("Ann", ANN)
	play(5)
	local ben = world.join("Ben", BEN)
	play(5)
	did.annCamp, did.benPay = published("Multiplier"), paidInTen(ben)

	local annBook, keepAnns = keepBook(Economy.incomeMultiplier(config, SEASONS_DONE, true))
	watchFights(ben, keepAnns)

	hire(ann)
	did.startOutfit = dressed(1, Outfits.DEFAULT)
	hire(ann)
	world.ask(ann, "outfit", "lifeguard")
	play(1)
	did.bought = dressed(2, "lifeguard")
	hire(ann)
	did.laterHire = dressed(3, "lifeguard")
	world.ask(ann, "wear", Outfits.DEFAULT)
	play(1)
	did.worn = dressed(3, Outfits.DEFAULT)

	-- A camper shows only its lowest need, so hunger would hide how tired it is: feed them for two days first.
	local function rescue()
		bringBack(ben)
	end
	world.press(ann, prompt(camp.Dynamic, "Build", Economy.activity("messHall").name))
	play(2 * DAY, nil, rescue)
	did.tiredAsleep = tiredAsleep(rescue)

	world.leave(ann)
	play(5)
	did.benCamp = published("Multiplier")
	ann = world.join("Ann", ANN)
	play(10)
	did.annStaff, did.annPay = ann:GetAttribute("Role"), paidInTen(ann)
	did.benCampStill = published("Multiplier")
	local benBook, keepBens = keepBook(Economy.incomeMultiplier(config, SEASONS_DONE, false))
	play(90, nil, keepBens)
	did.books = { annBook, benBook }
end

local ok, err = pcall(story)

-- The Head Counselor beam -------------------------------------------------------------------------

-- The player's own client draws the beam (src/client, not run here), going by the HeadCounselor attribute on that
-- player. A server of its own, with Ann directing and Ben on her staff, where only `owner` has the pass, from before
-- joining or, with `buys`, bought once both are in: their roles and attributes.
local function beams(owner: number, buys: boolean): { [string]: any }
	local pass = Products.gamePasses.headCounselor
	local server = Roblox.new(1)
	local function run(seconds: number)
		local ends = server.now + seconds
		while server.now < ends do
			server.step(FRAME)
		end
	end
	local function own()
		server.passes[owner] = { [pass] = true }
	end
	if not buys then
		own()
	end
	server.start()
	while not server.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #server.errors == 0 and server.now < 60 do
		server.step(FRAME)
	end
	local ann = server.join("Ann", ANN)
	run(2) -- the first whose save has loaded directs
	local ben = server.join("Ben", BEN)
	run(2)
	if buys then
		own()
		server.passPrompt(if owner == ANN then ann else ben, pass, true)
		run(2)
	end
	return {
		annRole = ann:GetAttribute("Role"),
		annBeam = ann:GetAttribute("HeadCounselor"),
		benRole = ben:GetAttribute("Role"),
		benBeam = ben:GetAttribute("HeadCounselor"),
		troubles = #server.errors + #server.warnings,
	}
end

describe("camp rules on the server", function()
	it("plays through without a script error or warning", function()
		expect(world.errors).toEqual({})
		expect(world.warnings).toEqual({})
		expect(err).toBe(nil)
		expect(ok).toBe(true)
	end)
	it("takes stars once a fight has run on, and gives them back once it is over", function()
		expect(did.lostAndRegained).toBe(true)
		for _, step in steps do
			local late = step.at - (if step.by < 0 then Fights.COSTLY_AT else Fights.STORM_OFF_AT)
			expect(late >= 0 and late < TICK).toBe(true)
			expect(step.over).toBe(step.by > 0)
			expect(math.abs(step.by)).toBeCloseTo(Fights.STAR_PENALTY, ACTIVITIES_MOVE)
		end
	end)
	it("sends only one of two fighters storming off, and the other to cool off", function()
		expect(did.storm.fighters).toBe(2)
		expect(did.storm.fought).toBe(true)
		expect(did.storm.storming).toBe(1)
		expect(did.storm.rival).toBe("coolingOff")
		expect(did.storm.rivalLeft).toBe(false)
	end)
	it("walks a camper who storms off a fight out past the camp's boundary, every step of the way", function()
		expect(did.storm.inCamp).toBe(true)
		expect(did.storm.ended).toEqual({ status = "Missing: unhappy", outside = true })
		expect(did.storm.steps > 0).toBe(true)
		expect(did.storm.shortest > 0).toBe(true)
		expect(did.storm.longest <= CAMPER_WALK * FRAME + 1e-3).toBe(true)
	end)
	it("dresses every counselor in the director's pick, later hires too", function()
		expect(did.startOutfit).toBe(true)
		expect(did.bought).toBe(true)
		expect(did.laterHire).toBe(true)
		expect(did.worn).toBe(true)
	end)
	it("rests the tired in bed", function()
		expect(did.tiredAsleep < 0.05).toBe(true) -- a bed fills their rest in seconds
	end)
	it("doubles income for the director's own 2x Cash, and staff pay for their own", function()
		for _, book in did.books do
			expect(book.tuition.due > 0).toBe(true)
			expect(book.fees.due > 0).toBe(true)
			expect(book.tuition.paid / book.tuition.due).toBeCloseTo(1, 0.03)
			expect(book.fees.paid / book.fees.due).toBeCloseTo(1, 0.0625)
		end
		expect(did.annCamp).toBe(Economy.incomeMultiplier(config, SEASONS_DONE, true))
		expect(did.benPay).toBeCloseTo(pay(false), 1)
		expect(did.benCamp).toBe(Economy.incomeMultiplier(config, SEASONS_DONE, false))
		expect(did.annStaff).toBe("staff")
		expect(did.annPay).toBeCloseTo(pay(true), 1)
		expect(did.benCampStill).toBe(did.benCamp)
	end)
	it("gives the Head Counselor beam to whoever owns the pass, director or staff, and not to the other", function()
		for _, buys in { false, true } do
			for _, owner in { ANN, BEN } do
				expect(beams(owner, buys)).toEqual({
					annRole = "director",
					annBeam = owner == ANN,
					benRole = "staff",
					benBeam = owner == BEN,
					troubles = 0,
				})
			end
		end
	end)
end)
