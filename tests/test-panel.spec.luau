--!nocheck
-- The test panel (src/server/TestPanel) on the real server code and tests/roblox.luau's stand-ins: every button does
-- what it says in Studio and leaves the save as it was, and a live server refuses each one. Not --!strict, like
-- whole-camp.spec: the stand-ins take any property. What the client draws needs Studio.

local lune = require("@lune/roblox")

local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Products = require("../src/shared/Products")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")
local TestChecks = require("../src/shared/TestChecks")
local Treads = require("../src/shared/Treads")
local Views = require("../tools/look/views")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect
local config = Economy.DEFAULT

local FRAME = 1 / 4
local ANN = 11
local LODGES = { "lodge1", "lodge2", "lodge3", "lodge4" }

local buttons = {}
for _, check in TestChecks.LIST do
	for _, button in check.buttons do
		table.insert(buttons, button)
	end
end

local function sameAs(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in a do
		if not sameAs(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

-- A server that has opened, and Ann, who directs its camp.
local function open(studio: boolean, store: { [string]: any }?): (any, any)
	local world = Roblox.new(1, store)
	world.studio = studio
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
		world.step(FRAME)
	end
	assert(#world.errors == 0, world.errors[1])
	local ann = world.join("Ann", ANN)
	for _ = 1, 8 do
		world.step(FRAME)
	end
	return world, ann
end
local function run(world: any, seconds: number)
	for _ = 1, seconds / FRAME do
		world.step(FRAME)
	end
	assert(#world.errors == 0, world.errors[1])
	assert(#world.warnings == 0, world.warnings[1])
end
local function shown(world: any, name: string): any
	return world.ReplicatedStorage.CampState:GetAttribute(name)
end

describe("TestChecks", function()
	it("has a line on what to judge, and a button, for every check", function()
		for _, check in TestChecks.LIST do
			expect(#check.judge > 0 and #check.buttons > 0).toBe(true)
		end
	end)

	it("finds a button by its id and nothing else", function()
		for _, button in buttons do
			expect(TestChecks.button(button.id)).toBe(button)
		end
		for _, id in { "nope", 1, true, {} } do
			expect(TestChecks.button(id)).toBe(nil)
		end
		expect(TestChecks.button(nil)).toBe(nil)
	end)

	it("puts the player on dry ground, a step or a deck", function()
		for _, button in buttons do
			local to = button.action
			if to.kind == "go" then
				local floor = to.y
				if floor then
					local under = false
					for _, part in Waterfront.PARTS do
						if
							part.solid
							and math.abs(part.cx - to.x) < part.sx / 2
							and math.abs(part.cz - to.z) < part.sz / 2
							and math.abs(part.cy + part.sy / 2 - floor) < 0.6
						then
							under = true
						end
					end
					if not under then
						error(`{button.id}: no deck at {floor}`)
					end
				elseif not Treads.height(to.x, to.z) and Heightmap.water(to.x, to.z) then
					error(`{button.id} is in the water`)
				end
			end
		end
	end)

	local save = SaveData.default(config.startingCash, config.startingCabins)

	it("makes each camp on a copy, never the save", function()
		local before = TestChecks.copy(save)
		for _, which in { "full", "unwatched", "watched", "cars", "new", table.unpack(LODGES) } do
			local camp = TestChecks.profile(save, which)
			camp.cabinLevels[1] = 99
			table.insert(camp.activities, "x")
			camp.receipts.x = 1
		end
		expect(sameAs(save, before)).toBe(true)
	end)

	it("sells nothing more to the full camp", function()
		local full = TestChecks.profile(save, "full")
		expect(Economy.capacity(config, full.cabinLevels)).toBe(Economy.capacity(config, Economy.fullLevels(config)))
		expect(#full.activities).toBe(#Economy.ACTIVITIES)
	end)

	it("has a counselor for everyone where it says so, and none where not", function()
		local watched = TestChecks.profile(save, "watched")
		local beds = Economy.capacity(config, watched.cabinLevels)
		expect(watched.counselors * config.counselorSupervises >= beds).toBe(true)
		expect(TestChecks.profile(save, "unwatched").counselors).toBe(0)
	end)

	it("starts the shopping camp with only the default outfit, so there is one to buy", function()
		local dressed = TestChecks.copy(save)
		dressed.outfits, dressed.outfit = { "lifeguard", "trailGuide" }, "trailGuide"
		local camp = TestChecks.profile(dressed, "shopping")
		expect(camp.outfits).toEqual({})
		expect(camp.outfit).toBe("classicGreen")
		expect(dressed.outfit).toBe("trailGuide")
	end)

	it("leaves the car camp a lodge to buy and one to upgrade", function()
		local cars = TestChecks.profile(save, "cars")
		expect(#cars.cabinLevels < Seasons.maxCabins(cars.rebirths)).toBe(true)
		expect(cars.cabinLevels[1] < cars.rebirths + 1).toBe(true)
	end)

	-- A level opens in the season of its number, so level 4 can't be judged in an earlier one.
	it("has Lodge 1 alone at each level, in the season that opens it", function()
		expect(Seasons.CABIN_SLOTS[1]).toBe("lodge_1")
		for level, which in LODGES do
			local camp = TestChecks.profile(save, which)
			expect(#camp.cabinLevels).toBe(1)
			expect(camp.cabinLevels[1]).toBe(level)
			expect(Seasons.season(camp.rebirths)).toBe(level)
			expect(camp.counselors * config.counselorSupervises >= config.lodgeBeds[level]).toBe(true)
			-- A built activity would stand between the player and the lodge: the arts pavilion is right in front of it.
			expect(#camp.activities).toBe(0)
		end
	end)
end)

describe("the test panel in Studio", function()
	local world, ann = open(true)
	local remote = world.ReplicatedStorage.Remotes:FindFirstChild("TestPanel")
	local session = world.module("DataService").get(ann)
	local before = TestChecks.copy(session.profile)
	local function press(id: string)
		world.send(remote, ann, id)
	end
	local function time(): string
		return world.module("DayClock").now().block.id
	end

	it("shows how fast the server steps", function()
		run(world, 3)
		expect(remote:GetAttribute("Hz")).toBe(4)
		expect(remote:GetAttribute("WorstMs")).toBe(250)
	end)

	it("changes nothing for a request that isn't a button", function()
		for _, id in { "nope", 7, {} } do
			world.send(remote, ann, id)
		end
		run(world, 1)
		expect(ann:GetAttribute("Saving")).toBe(true)
	end)

	it("fills the beds and lines up cars", function()
		press("cars")
		run(world, 10)
		expect(ann:GetAttribute("Saving")).toBe(false)
		expect(shown(world, "Campers")).toBe(shown(world, "Capacity"))
		expect(shown(world, "Waiting")).toBe(#Sites.CAR_QUEUE)
	end)

	it("fills the biggest camp", function()
		press("fill")
		run(world, 88 * FRAME + 1) -- one a frame here
		expect(shown(world, "Campers")).toBe(Economy.capacity(config, Economy.fullLevels(config)))
		press("rush")
		run(world, 8)
		expect(remote:GetAttribute("Walking") > 40).toBe(true)
	end)

	it("starts a fight in front of the player", function()
		local at = lune.CFrame.new(world.module("CampBuilder").ground({ x = 0, z = 60 }, 4))
		ann.Character:PivotTo(at)
		press("fight")
		run(world, 1)
		local near = 0
		for _, model in world.workspace.Camp.Campers:GetChildren() do
			local root = model.PrimaryPart
			if model:GetAttribute("FightState") and (root.Position - at.Position).Magnitude < 14 then
				near += 1
			end
		end
		expect(near).toBe(2)
	end)

	it("sends the nearest camper off", function()
		press("stray")
		run(world, 1)
		expect(string.find(table.concat(world.told[ann], "\n"), "slipping away", 1, true) ~= nil).toBe(true)
		local off = false
		for _, found in world.workspace.Camp.Campers:GetDescendants() do
			off = off or (found.ClassName == "ProximityPrompt" and found.ActionText == "Call back")
		end
		expect(off).toBe(true)
	end)

	it("moves the day on", function()
		local was = time()
		press("bell")
		run(world, 1)
		expect(time() ~= was).toBe(true)
		for id, block in { dusk = "campfire", lightsOut = "lightsOut" } do
			press(id)
			run(world, 1)
			expect(time()).toBe(block)
		end
	end)

	it("takes the player to each place", function()
		for _, button in buttons do
			local to = button.action
			if to.kind == "go" then
				press(button.id)
				run(world, 1)
				local at = ann.Character.PrimaryPart.Position
				expect(math.abs(at.X - to.x) + math.abs(at.Z - to.z) < 0.01).toBe(true)
			end
		end
	end)

	it("gets a player out of a bunk to take them there", function()
		press("lightsOut") -- a camper in every bunk
		press("rush") -- and up again, so the bunks are free
		run(world, 5)
		local bunks = {}
		for _, found in world.workspace:GetDescendants() do
			if found.ClassName == "ProximityPrompt" and found.ActionText == "Lie down" and found.Enabled then
				table.insert(bunks, found)
			end
		end
		local bunk, other = bunks[1], bunks[#bunks]
		local ben = world.join("Ben", 22)
		run(world, 1)
		world.press(ann, bunk)
		world.press(ben, other)
		local root, humanoid = ann.Character.PrimaryPart, ann.Character:FindFirstChildOfClass("Humanoid")
		expect(root.Anchored).toBe(true)
		press("arch")
		run(world, 1)
		expect(root.Anchored).toBe(false)
		expect(humanoid.PlatformStand).toBe(false)
		expect(bunk.ActionText).toBe("Lie down")
		expect(ben.Character.PrimaryPart.Anchored).toBe(true) -- only whoever pressed gets up
		expect(other.ActionText).toBe("Get up")
		world.leave(ben)
		run(world, 1)
	end)

	it("fills the camp first when a place isn't built", function()
		press("new")
		run(world, 5)
		expect(shown(world, "Rebirths")).toBe(0)
		press("blob")
		run(world, 5)
		expect(string.find(shown(world, "Activities"), "waterBlob", 1, true) ~= nil).toBe(true)
	end)

	it("sets up a camp with cash and opens the shop at the outfits", function()
		world.client(ann, 568, 262)
		run(world, 2)
		local hud = ann.PlayerGui.CampHud
		for _, found in hud.TestPanel:GetDescendants() do
			if found:IsA("TextButton") and found.Text == "Try the outfits shop" then
				world.tap(found)
			end
		end
		run(world, 3)
		expect(hud.Shop.Visible).toBe(true)
		expect(hud.OutfitCard.Visible).toBe(true)
		expect(shown(world, "Cash") >= 1e8).toBe(true)
		expect(shown(world, "Rebirths")).toBe(0)
		expect(shown(world, "Counselors") > 0).toBe(true)
		expect(ann:GetAttribute("Saving")).toBe(false)
	end)

	it("stands the player before all of Lodge 1 at each level", function()
		local top = 0
		for level, which in LODGES do
			local button = TestChecks.button(which) :: any
			expect(button.label).toBe(`Lodge level {level}`)
			press(which)
			run(world, 2)
			expect(shown(world, "Capacity")).toBe(config.lodgeBeds[level])
			local to = button.action.stand
			local at = ann.Character.PrimaryPart.Position
			expect(math.abs(at.X - to.x) + math.abs(at.Z - to.z) < 0.01).toBe(true)

			local lodge = world.workspace.Camp.Sites.lodge_1
			local high, front, left, right = 0, -math.huge, math.huge, -math.huge
			for _, part in lodge:GetDescendants() do
				if part:IsA("BasePart") then
					high = math.max(high, part.Position.Y + part.Size.Y / 2)
					front = math.max(front, part.Position.Z)
					left, right = math.min(left, part.Position.X), math.max(right, part.Position.X)
				end
			end
			expect(high > top + 3).toBe(true)
			top = high
			-- Its name hangs clear over everything on the roof, so no chimney hides it.
			local name = assert(lodge:FindFirstChildWhichIsA("BillboardGui", true), "no name over the lodge")
			expect(name.Parent.Position.Y + name.StudsOffset.Y >= high + 6).toBe(true)
			-- Far enough back for the camera to take it in, square enough to it to see the front.
			local site = Sites.CABINS[1]
			expect(at.Z - front > 45).toBe(true)
			expect(at.X > left and at.X < right).toBe(true)
			expect(to.look.x == site.x and to.look.z == site.z).toBe(true)

			-- Nothing but a lamp post between their eyes and the front, from the door step to over the eaves.
			local others = {}
			for _, part in world.workspace:GetDescendants() do
				local path = part:GetFullName()
				if
					part:IsA("BasePart")
					and part.ClassName ~= "Terrain"
					and part.Transparency < 0.5
					and not part:IsDescendantOf(lodge)
					and not part:IsDescendantOf(ann.Character)
					and not string.find(path, "LampPost", 1, true)
				then
					table.insert(others, {
						path = path,
						size = { part.Size.X, part.Size.Y, part.Size.Z },
						cframe = { part.CFrame:GetComponents() },
						transparency = part.Transparency,
					})
				end
			end
			local eye = { at.X, at.Y + 1.5, at.Z }
			local floor = world.module("CampBuilder").ground(site).Y
			for _, x in { left + 1, site.x, right - 1 } do
				for _, y in { floor + 3, floor + (high - floor) / 2, high - 6 } do
					for _, other in others do
						local seen = { name = "", title = "", head = { x, y, front }, from = eye, to = eye }
						if Views.clear(seen, { other }).from ~= eye then
							error(`{which}: {other.path} is in the way`)
						end
					end
				end
			end
		end
	end)

	it("runs every button without a script error, one after another", function()
		for _, button in buttons do
			press(button.id)
			run(world, 2)
		end
	end)

	it("keeps none of it", function()
		local ben = world.join("Ben", 22)
		run(world, 2)
		expect(ben:GetAttribute("Saving")).toBe(false)
		expect(world.module("CampService").isReady(ann)).toBe(false)
		world.leave(ann)
		run(world, 70)
		world.close(FRAME)
		local kept = world.store.player_11
		for _, name in { "rebirths", "cabinLevels", "counselors", "activities", "outfits", "receipts" } do
			if not sameAs(kept[name], before[name]) then
				error(`{name} was saved`)
			end
		end
		expect(kept.cash < 1e6).toBe(true)
	end)

	-- The first press moves only the clock, so everyone plays on in the camp they saved.
	it("keeps nothing of what anyone buys or earns after the first press", function()
		local store = {}
		for _, id in { ANN, 22, 33 } do
			local rich = SaveData.default(config.startingCash, config.startingCabins)
			rich.cash = 5e5
			store[`player_{id}`] = rich
		end
		local camp, owner = open(true, store)
		local staff = camp.join("Ben", 22)
		run(camp, 2)
		camp.send(camp.ReplicatedStorage.Remotes.TestPanel, owner, "bell")
		local late = camp.join("Cal", 33)
		run(camp, 2)
		local saves = {}
		for id, player in { [ANN] = owner, [22] = staff, [33] = late } do
			saves[id] = TestChecks.copy(camp.module("DataService").get(player).profile)
		end
		for _, order in { { "activity", "messHall" }, { "cabin", 2 }, { "counselor", 1 }, { "shoes" } } do
			camp.ask(owner, table.unpack(order))
			run(camp, 1)
		end
		for _, player in { staff, late } do
			camp.ask(player, "shoes")
			run(camp, 1)
			expect(player:GetAttribute("TrailShoes")).toBe(true)
		end
		expect(string.find(shown(camp, "Activities"), "messHall", 1, true) ~= nil).toBe(true)
		local receipt = { PurchaseId = "p1", ProductId = Products.developerProducts.cashPack, PlayerId = ANN }
		local answer
		coroutine.wrap(function() -- a grant would wait on the store
			answer = camp.game:GetService("MarketplaceService").ProcessReceipt(receipt)
		end)()
		run(camp, 2)
		expect(string.find(tostring(answer), "NotProcessedYet", 1, true) ~= nil).toBe(true)
		run(camp, 70)
		camp.close(FRAME)
		for id, save in saves do
			local kept = camp.store[`player_{id}`]
			save.lock, kept.lock = nil, nil
			if not sameAs(kept, save) then
				error(`player {id}'s save changed`)
			end
		end
	end)
end)

describe("the test panel on a live server", function()
	it("isn't there", function()
		local world = open(false)
		expect(world.ReplicatedStorage.Remotes:FindFirstChild("TestPanel")).toBe(nil)
	end)

	-- Even if a live server had the remote: one that opened in Studio, live by the time the requests come.
	it("refuses every button", function()
		local world, ann = open(true)
		local remote = world.ReplicatedStorage.Remotes.TestPanel
		local clock = world.module("DayClock")
		world.client(ann, 568, 262) -- hers, to see that nothing is sent to it
		world.step(1 / 64)
		world.studio = false
		local at, profile = ann.Character.PrimaryPart.CFrame, world.module("DataService").get(ann).profile
		for _, button in buttons do
			local left, block = clock.now().left, clock.now().block.id
			local rebirths, cash, activities = profile.rebirths, profile.cash, #profile.activities
			world.send(remote, ann, button.id)
			world.step(1 / 64)
			local now = clock.now()
			if
				ann:GetAttribute("Saving") ~= true
				or ann.Character.PrimaryPart.CFrame ~= at
				or now.block.id ~= block
				or math.abs(left - now.left - 1 / 64) > 1e-6
				or profile.rebirths ~= rebirths
				or profile.cash > cash + 10
				or #profile.activities ~= activities
				or shown(world, "Capacity") ~= Economy.capacity(config, profile.cabinLevels)
			then
				error(`{button.id} did something`)
			end
		end
		expect(ann.PlayerGui.CampHud.Shop.Visible).toBe(false)
	end)

	it("refuses the server's own hooks too, whoever calls them", function()
		local world, ann = open(false)
		local camps, clock = world.module("CampService"), world.module("DayClock")
		local left, campers = clock.now().left, #world.workspace.Camp.Campers:GetChildren()
		camps.leaveSaves()
		camps.testCamp("full")
		camps.testFight(ann)
		camps.testStray(ann)
		clock.skip("lightsOut")
		expect(clock.now().left).toBe(left)
		expect(ann:GetAttribute("Saving")).toBe(true)
		expect(#world.workspace.Camp.Campers:GetChildren()).toBe(campers)
		expect(#world.workspace.Camp.Fights:GetChildren()).toBe(0)
		expect(world.told[ann]).toBe(nil)
	end)
end)

describe("CampDay.untilBlock", function()
	local first = CampDay.DEFAULT.day[1]
	it("counts to the next bell", function()
		expect(CampDay.untilBlock(CampDay.DEFAULT, 10)).toBe(first.seconds - 10)
	end)
	it("counts to a block later that day, and round to the next day's", function()
		local day = CampDay.seconds(CampDay.DEFAULT.day)
		local all = day + CampDay.seconds(CampDay.DEFAULT.night)
		expect(CampDay.untilBlock(CampDay.DEFAULT, 10, "campfire")).toBe(day - 10)
		expect(CampDay.untilBlock(CampDay.DEFAULT, day + 5, "campfire")).toBe(all - 5)
	end)
	it("refuses a block there isn't", function()
		expect(function()
			CampDay.untilBlock(CampDay.DEFAULT, 0, "nope")
		end).toThrow("no block")
	end)
end)
