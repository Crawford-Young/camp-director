--!nocheck
-- What each season shows, on the real server code and tests/roblox.luau's stand-ins: nothing of a building until its
-- season, its lot from then on and the building once bought; what the season pad says and the shop is sent; and the two
-- Studio attributes that start a camp further on. Not --!strict, like whole-camp.spec: the stand-ins take any property.

local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Lots = require("../src/shared/Lots")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local FRAME = 1 / 4
local ANN = 11

type Options = { studio: boolean?, season: number?, full: boolean?, save: any? }

-- A server that has opened, with Ann directing its camp.
local function open(options: Options): (any, any)
	local world = Roblox.new(1, if options.save then { [`player_{ANN}`] = options.save } else nil)
	world.studio = options.studio ~= false
	world.workspace:SetAttribute("DebugSeason", options.season)
	world.workspace:SetAttribute("DebugFullCamp", options.full)
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
		world.step(FRAME)
	end
	assert(#world.errors == 0, world.errors[1])
	local ann = world.join("Ann", ANN)
	for _ = 1, 8 do
		world.step(FRAME)
	end
	assert(#world.errors == 0, world.errors[1])
	return world, ann
end

local function plan(world: any): string
	return world.ReplicatedStorage.CampState:GetAttribute("SeasonPlan")
end

-- How the world shows a site: "nothing", "lot" or "building".
local function shows(world: any, id: string): string
	local site = world.workspace.Camp.Sites:FindFirstChild(id)
	if not site then
		return "nothing"
	end
	return if site:FindFirstChild("ForSale") then "lot" else "building"
end

local function says(under: any, words: string): boolean
	for _, thing in under:GetDescendants() do
		if thing.ClassName == "TextLabel" and string.find(thing.Text, words, 1, true) then
			return true
		end
	end
	return false
end

-- What each purchasable site should show in `season` to a camp that owns `built`: a lot has its outline (if it gets
-- one) and its sign, and a site still to come has no sign and no pad selling it anywhere.
local function expectSites(world: any, season: number, built: { [string]: boolean })
	local counts = { nothing = 0, lot = 0, building = 0 }
	local signs, pads = 0, {}
	for _, thing in world.workspace.Camp:GetDescendants() do
		if thing.Name == "ForSale" and thing.ClassName == "Model" then
			signs += 1
		elseif thing.ClassName == "ProximityPrompt" and thing.Parent.Name == "BuyPad" then
			table.insert(pads, thing.ObjectText)
		end
	end
	local selling = table.concat(pads, "\n")
	for _, id in Lots.PURCHASABLE do
		local want = if built[id] then "building" elseif Seasons.open(id, season - 1) then "lot" else "nothing"
		counts[want] += 1
		expect(`{id} {shows(world, id)}`).toBe(`{id} {want}`)
		if want == "nothing" then
			for _, thing in world.workspace.Camp:GetDescendants() do
				expect(thing.Name ~= id).toBe(true)
			end
			expect(string.find(selling, Seasons.siteName(id), 1, true)).toBe(nil)
		elseif want == "lot" then
			local lot = world.workspace.Camp.Sites[id]
			expect(lot:FindFirstChild("LotLine") ~= nil).toBe(Lots.lot(id).outline)
			expect(says(lot, "For sale")).toBe(true)
		end
	end
	expect(signs).toBe(counts.lot)
	return counts
end

-- The words over the pad that starts a new season.
local function seasonPad(world: any): string
	for _, thing in world.workspace.Camp:GetDescendants() do
		if thing.ClassName == "ProximityPrompt" and thing.ActionText == "Start (resets camp)" then
			return thing.Parent:FindFirstChildWhichIsA("TextLabel", true).Text
		end
	end
	error("no season pad")
end

local function padSaysThePlan(world: any): boolean
	return string.find(seasonPad(world), plan(world), 1, true) ~= nil
end

local starting = Seasons.ownedSites(config.startingCabins, {})
local every = {}
for _, id in Lots.PURCHASABLE do
	every[id] = true
end

-- A save that owns more than a new season starts with.
local function grown(): any
	local save = SaveData.default(1e9, config.startingCabins)
	save.rebirths = 1
	save.cabinLevels = table.clone(Economy.fullLevels(config))
	save.counselors = 2
	for _, activity in Economy.ACTIVITIES do
		table.insert(save.activities, activity.id)
	end
	return save
end

describe("a camp's seasons on the ground", function()
	it("shows a lot for what this season sells and nothing at all of a later season's", function()
		for _, season in { 1, 3 } do
			local world = open({ season = season })
			local counts = expectSites(world, season, starting)
			expect(counts.nothing > 0 and counts.lot > 0).toBe(true)
			local left = Seasons.unbought(season - 1, config.startingCabins, {})
			local opens = Seasons.opensNext(season - 1) :: { string }
			expect(string.find(plan(world), table.concat(Seasons.siteNames(left), ", "), 1, true) ~= nil).toBe(true)
			expect(
				string.find(
					plan(world),
					`Season {season + 1} opens: {table.concat(Seasons.siteNames(opens), ", ")}`,
					1,
					true
				) ~= nil
			).toBe(true)
			expect(padSaysThePlan(world)).toBe(true)
		end
	end)

	it("puts up a building once it is bought, and takes it off the list", function()
		local world, ann = open({ save = SaveData.default(1e6, config.startingCabins) })
		local name = Seasons.siteNames({ Sites.activitySite("campfire") })[1]
		expect(shows(world, Sites.activitySite("campfire"))).toBe("lot")
		expect(string.find(plan(world), name, 1, true) ~= nil).toBe(true)
		world.ask(ann, "activity", "campfire")
		world.step(FRAME)
		expect(shows(world, Sites.activitySite("campfire"))).toBe("building")
		expect(string.find(plan(world), name, 1, true)).toBe(nil)
		expect(padSaysThePlan(world)).toBe(true)
	end)

	it("takes a cabin off the list once it is bought", function()
		local save = SaveData.default(1e9, config.startingCabins)
		save.rebirths = 1 -- season 2 sells the next cabin
		local world, ann = open({ save = save })
		local site = Seasons.CABIN_SLOTS[config.startingCabins + 1]
		local name = Seasons.siteName(site)
		expect(string.find(plan(world), name, 1, true) ~= nil).toBe(true)
		world.ask(ann, "cabin", config.startingCabins + 1)
		world.step(FRAME)
		expect(shows(world, site)).toBe("building")
		expect(string.find(plan(world), name, 1, true)).toBe(nil)
		expect(padSaysThePlan(world)).toBe(true)
	end)

	it("still raises income after the last season, and says there is nothing left to open", function()
		local save = SaveData.default(1e12, 1)
		save.rebirths = #Seasons.TIERS - 1
		save.cabinLevels = table.clone(Economy.fullLevels(config))
		for _, activity in Economy.ACTIVITIES do
			table.insert(save.activities, activity.id)
		end
		local world, ann = open({ save = save })
		local state = world.ReplicatedStorage.CampState
		local season, before = #Seasons.TIERS + 1, state:GetAttribute("Multiplier")
		world.ask(ann, "rebirth")
		for _ = 1, 8 do
			world.step(FRAME)
		end
		expect(state:GetAttribute("Rebirths")).toBe(season - 1)
		expect(state:GetAttribute("Multiplier") > before).toBe(true)
		expect(plan(world)).toBe(`Season {season}\nEvery building is open: new seasons raise income`)
		expect(expectSites(world, season, starting).nothing).toBe(0)
		expect(padSaysThePlan(world)).toBe(true)
	end)
end)

describe("the Studio attributes that start a camp further on", function()
	it("DebugFullCamp builds the whole camp", function()
		local world = open({ full = true })
		expect(expectSites(world, 1, every).building).toBe(#Lots.PURCHASABLE)
		local state, beds = world.ReplicatedStorage.CampState, Economy.capacity(config, Economy.fullLevels(config))
		expect(state:GetAttribute("Capacity")).toBe(beds)
		expect(state:GetAttribute("Counselors")).toBe(Economy.maxCounselors(config, beds))
	end)

	it("DebugSeason starts at that season, and a live server ignores both", function()
		local world = open({ season = 4 })
		expect(world.ReplicatedStorage.CampState:GetAttribute("Rebirths")).toBe(3)
		world = open({ season = 4, full = true, studio = false })
		expect(world.ReplicatedStorage.CampState:GetAttribute("Rebirths")).toBe(0)
		expectSites(world, 1, starting)
	end)

	it("DebugSeason leaves the save's extra buildings out", function()
		local world = open({ season = 4, save = grown() })
		expectSites(world, 4, starting)
		local state = world.ReplicatedStorage.CampState
		local levels = table.create(config.startingCabins, 1)
		expect(state:GetAttribute("Capacity")).toBe(Economy.capacity(config, levels))
		expect(state:GetAttribute("Counselors")).toBe(0)
	end)

	it("DebugSeason leaves the saved camp as it was", function()
		local world = open({ season = 4, save = grown() })
		world.close(FRAME)
		assert(#world.errors == 0, world.errors[1])
		local kept, before = world.store[`player_{ANN}`], grown()
		expect(kept.rebirths).toBe(before.rebirths)
		expect(kept.cash).toBe(before.cash)
		expect(kept.counselors).toBe(before.counselors)
		expect(kept.cabinLevels).toEqual(before.cabinLevels)
		expect(kept.activities).toEqual(before.activities)
	end)

	it("DebugSeason and DebugFullCamp together give the full camp at that season", function()
		local world = open({ season = 3, full = true })
		local state, beds = world.ReplicatedStorage.CampState, Economy.capacity(config, Economy.fullLevels(config))
		expect(state:GetAttribute("Rebirths")).toBe(2)
		expect(expectSites(world, 3, every).building).toBe(#Lots.PURCHASABLE)
		expect(state:GetAttribute("Capacity")).toBe(beds)
		expect(state:GetAttribute("Counselors")).toBe(Economy.maxCounselors(config, beds))
	end)
end)
