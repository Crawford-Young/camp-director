--!nocheck
-- Plays the real server code (src/server, on the stand-ins in tests/roblox.luau) against clients that lie: passes they
-- never bought, purchases with nonsense in them, and asks from someone with no right to ask. And against another server
-- that has had the player's save. What the engine itself lets a client do (move its own character, press a prompt from
-- afar) isn't shown here.

local CFrame = require("@lune/roblox").CFrame

local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Outfits = require("../src/shared/Outfits")
local Products = require("../src/shared/Products")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FRAME = 1 / 4
local ANN, BEN = 11, 22
local CASH2X = Products.gamePasses.cash2x
local RICH = 1e9

-- A server with Ann directing a rich camp and Ben on her staff. `with` replaces fields of her save; without it the camp
-- is in its first season.
local function open(with: { [string]: any }?): any
	local profile = SaveData.default(RICH, 1)
	for field, value in with or {} do
		profile[field] = value
	end
	local world = Roblox.new(1, { [`player_{ANN}`] = profile })
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") do
		assert(#world.errors == 0 and world.now < 60, `the server didn't start: {world.errors[1]}`)
		world.step(FRAME)
	end
	local ann = world.join("Ann", ANN)
	for _ = 1, 8 do
		world.step(FRAME) -- the first whose save has loaded directs
	end
	local ben = world.join("Ben", BEN)
	local here = { world = world, ann = ann, ben = ben, state = world.ReplicatedStorage.CampState }
	function here.run(seconds: number)
		local ends = world.now + seconds
		while world.now < ends do
			world.step(FRAME)
		end
	end
	-- All the camp shows for what its director owns, once it has caught up (twice a second).
	function here.owned(): string
		here.run(1)
		local list = {}
		for _, name in { "Activities", "CabinLevels", "Counselors", "Outfit", "Outfits", "Rebirths" } do
			table.insert(list, `{name}={here.state:GetAttribute(name)}`)
		end
		return table.concat(list, " ")
	end
	here.run(2)
	return here
end

describe("a game pass a client says it bought", function()
	local at = open()
	local world = at.world
	local ids = 100
	-- Someone new on the staff, whom Roblox has said doesn't own the pass.
	local function join(): (any, number)
		ids += 1
		local player = world.join(`Player {ids}`, ids)
		at.run(2)
		expect(player:GetAttribute("Cash2x")).toBe(false)
		return player, ids
	end
	local function heard(player: any, text: string): boolean
		return string.find(table.concat(world.told[player] or {}, "\n"), text, 1, true) ~= nil
	end

	it("isn't given to a player who doesn't own it, however often they say so", function()
		local liar, id = join()
		local asked = world.passAsks[id]
		for _ = 1, 20 do
			world.passPrompt(at.ann, CASH2X, true) -- the director
			world.passPrompt(liar, CASH2X, true)
			at.run(0.5)
		end
		at.run(130)
		expect(at.ann:GetAttribute("Cash2x")).toBe(false)
		expect(liar:GetAttribute("Cash2x")).toBe(false)
		expect(at.state:GetAttribute("Multiplier")).toBe(1)
		expect(heard(liar, "hasn't confirmed")).toBe(true)
		-- Twenty claims are one question, asked again with growing waits.
		expect(world.passAsks[id] - asked <= 10).toBe(true)
	end)

	it("is given at once to a player who does own it now", function()
		local buyer, id = join()
		world.passes[id] = { [CASH2X] = true }
		world.passPrompt(buyer, CASH2X, true)
		at.run(0.5)
		expect(buyer:GetAttribute("Cash2x")).toBe(true)
		expect(heard(buyer, "confirm")).toBe(false)
	end)

	it("is given when Roblox takes a minute to know, and the buyer is told to wait", function()
		local buyer, id = join()
		world.passPrompt(buyer, CASH2X, true)
		at.run(60)
		expect(buyer:GetAttribute("Cash2x")).toBe(false)
		expect(heard(buyer, "confirming your purchase")).toBe(true)
		world.passes[id] = { [CASH2X] = true }
		at.run(70)
		expect(buyer:GetAttribute("Cash2x")).toBe(true)
		expect(heard(buyer, "hasn't confirmed")).toBe(false)
	end)

	it("is given even when Roblox takes ten minutes to know", function()
		local buyer, id = join()
		world.passPrompt(buyer, CASH2X, true)
		at.run(600)
		expect(buyer:GetAttribute("Cash2x")).toBe(false)
		local told = table.concat(world.told[buyer], "\n")
		expect(select(2, string.gsub(told, "hasn't confirmed", ""))).toBe(1) -- said once, not every minute
		world.passes[id] = { [CASH2X] = true }
		at.run(61)
		expect(buyer:GetAttribute("Cash2x")).toBe(true)
	end)

	it("is given once Roblox answers again after minutes of errors", function()
		local buyer, id = join()
		world.passes[id] = { [CASH2X] = true }
		world.passesDown = true
		world.passPrompt(buyer, CASH2X, true)
		at.run(200)
		expect(buyer:GetAttribute("Cash2x")).toBe(false)
		world.passesDown = false
		at.run(61)
		expect(buyer:GetAttribute("Cash2x")).toBe(true)
	end)

	it("changes nothing when the prompt was closed, or for an ID that is no pass", function()
		local player, id = join()
		world.passes[id] = { [CASH2X] = true }
		world.passPrompt(player, CASH2X, false)
		for _, passId in { 0, -1, 0 / 0, math.huge, 1.5, "2117004326", {}, true } do
			world.passPrompt(player, passId, true)
		end
		at.run(5)
		expect(player:GetAttribute("Cash2x")).toBe(false)
	end)

	it("stops being asked about once the player has left", function()
		local player, id = join()
		world.passPrompt(player, CASH2X, true)
		at.run(1.5)
		world.leave(player)
		local asked = world.passAsks[id]
		world.passes[id] = { [CASH2X] = true }
		at.run(130)
		expect(world.passAsks[id]).toBe(asked)
		expect(player:GetAttribute("Cash2x")).toBe(false)
		expect(world.errors).toEqual({})
	end)
end)

-- What a client can put in a remote's argument.
local NONSENSE = {
	0,
	-1,
	0.5,
	1.5,
	2.5,
	-0 / 1,
	0 / 0,
	math.huge,
	-math.huge,
	1e308,
	2 ^ 53,
	"",
	"2",
	"nan",
	"__index",
	string.rep("x", 100000),
	{},
	{ 2 },
	true,
	false,
}
-- Not "shoes" and "rebirth", which take no value, so there is nothing to get wrong in them.
local KINDS =
	{ "cabin", "upgrade", "counselor", "activity", "outfit", "wear", "staffSpend", "cash", "", 1, 0 / 0, {}, true }

describe("what a client asks the server to buy", function()
	it("gets nothing for nonsense, from a director who could pay for anything", function()
		-- The second season: the camp's next cabin and its lodge's next level are for sale.
		local at = open({ rebirths = 1 })
		local before = at.owned()
		local function ask(...)
			at.world.ask(at.ann, ...)
			at.world.step(FRAME) -- longer than the wait between purchases
		end
		for _, kind in KINDS do
			ask(kind)
			for _, value in NONSENSE do
				if kind ~= "staffSpend" or type(value) ~= "boolean" then
					ask(kind, value)
					ask(kind, value, value)
				end
			end
		end
		for _, value in NONSENSE do
			ask("upgrade", 1, value) -- the lodge the camp has, to no real level
			ask("upgrade", value, 2) -- no real lodge, to the next level
		end
		ask()
		expect(at.owned()).toBe(before)
		expect(at.state:GetAttribute("StaffCanSpend")).toBe(false)
		expect(at.world.errors).toEqual({})
		expect(at.state:GetAttribute("Cash") >= RICH).toBe(true)
		-- The real values do buy.
		ask("cabin", 2)
		ask("upgrade", 1, 2)
		at.run(1)
		expect(at.state:GetAttribute("CabinLevels")).toBe("2,1")
	end)

	it("gets staff nothing of the camp's while the director hasn't said they may", function()
		local at = open()
		local before = at.owned()
		local asks = { { "cabin", 2 }, { "counselor", 1 }, { "upgrade", 1, 2 }, { "rebirth" }, { "staffSpend", true } }
		for _, activity in Economy.ACTIVITIES do
			table.insert(asks, { "activity", activity.id })
		end
		for _, outfit in Outfits.CATALOG do
			table.insert(asks, { "outfit", outfit.id })
			table.insert(asks, { "wear", outfit.id })
		end
		for _, ask in asks do
			at.world.ask(at.ben, table.unpack(ask))
			at.world.step(FRAME)
		end
		expect(at.owned()).toBe(before)
		expect(at.state:GetAttribute("StaffCanSpend")).toBe(false)
		-- The same asks do work for the director: this isn't a camp where nothing can be bought.
		for _, ask in asks do
			if ask[1] ~= "rebirth" then
				at.world.ask(at.ann, table.unpack(ask))
				at.world.step(FRAME)
			end
		end
		expect(at.owned() ~= before).toBe(true)
	end)

	it("keeps the season and the outfits the director's, also when staff may spend", function()
		-- Everything the first season asks for is built, so the next one could start.
		local at = open({ activities = { "messHall", "campfire", "hammocks" } })
		local function ask(player: any, ...)
			at.world.ask(player, ...)
			at.world.step(FRAME)
		end
		local cash = {}
		for _, outfit in Outfits.CATALOG do
			if outfit.how.kind == "cash" then
				table.insert(cash, outfit.id)
			end
		end
		ask(at.ann, "outfit", cash[1]) -- so there is one to change back from, and one still for sale
		expect(at.state:GetAttribute("Outfit")).toBe(cash[1])
		ask(at.ann, "staffSpend", true)
		ask(at.ben, "counselor", 1)
		at.run(1)
		expect(at.state:GetAttribute("Counselors")).toBe(1)

		local before = at.owned()
		for _, outfit in Outfits.CATALOG do
			for _, kind in { "outfit", "wear" } do
				ask(at.ben, kind, outfit.id)
				expect(at.owned()).toBe(before) -- after each: a second change could undo the first
			end
		end
		ask(at.ben, "staffSpend", false)
		ask(at.ben, "rebirth")
		local pad
		for _, found in at.world.workspace.Camp:GetDescendants() do
			if found.ClassName == "ProximityPrompt" and found.ActionText == "Start (resets camp)" then
				pad = found
			end
		end
		at.world.press(at.ben, pad)
		at.world.step(FRAME)
		expect(at.owned()).toBe(before)
		expect(at.state:GetAttribute("StaffCanSpend")).toBe(true)

		ask(at.ann, "rebirth")
		at.run(1)
		expect(at.state:GetAttribute("Rebirths")).toBe(1)
	end)

	it("sells one thing for a burst of asks in the same moment", function()
		local at = open()
		local before = at.state:GetAttribute("Counselors")
		for number = 1, 50 do
			at.world.ask(at.ann, "counselor", number)
		end
		at.run(1)
		expect(at.state:GetAttribute("Counselors") - before).toBe(1)
	end)

	it("gets someone who has left nothing, and the next director's camp stays theirs", function()
		local at = open()
		at.world.leave(at.ann)
		at.run(5)
		local before, saved = at.owned(), at.world.store[`player_{ANN}`]
		local cash = saved.cash
		at.world.ask(at.ann, "cabin", 2)
		at.world.ask(at.ann, "staffSpend", true)
		at.world.passPrompt(at.ann, CASH2X, true)
		at.run(5)
		expect(at.owned()).toBe(before)
		expect(at.world.store[`player_{ANN}`].cash).toBe(cash)
		expect(at.world.errors).toEqual({})
	end)
end)

describe("a client that says its character is nowhere", function()
	it("stops nobody's building, and not the next director when this one leaves", function()
		for _, far in { 0 / 0, math.huge, -math.huge } do
			local at = open()
			local function pads(title: string?): { any }
				local list = {}
				for _, found in at.world.workspace.Camp.Dynamic:GetDescendants() do
					if found.ClassName == "ProximityPrompt" and found.ActionText == "Build" then
						if title == nil or found.ObjectText == title then
							table.insert(list, found)
						end
					end
				end
				return list
			end
			local cat = at.world.join("Cat", 33)
			at.run(2)
			cat.Character.HumanoidRootPart.CFrame = CFrame.new(far, 5, far)
			local bought = pads()[1]
			local title = bought.ObjectText
			at.world.press(at.ann, bought)
			at.run(1)
			expect(#pads(title)).toBe(0) -- the pads were rebuilt: it isn't for sale any more
			at.world.leave(at.ann)
			at.run(1)
			expect(at.state:GetAttribute("Director")).toBe("Ben")
			expect(at.world.errors).toEqual({})
		end
	end)
end)

describe("a bunk", function()
	it("is free again when the player lying in it leaves", function()
		local at = open()
		local bunk
		for _, found in at.world.workspace.Camp:GetDescendants() do
			if found.ClassName == "ProximityPrompt" and found.ActionText == "Lie down" and found.Enabled then
				bunk = found
				break
			end
		end
		at.world.press(at.ben, bunk)
		expect(bunk.ActionText).toBe("Get up")
		local cat = at.world.join("Cat", 33)
		at.run(2)
		at.world.leave(cat)
		at.run(1)
		expect(bunk.ActionText).toBe("Get up") -- someone else leaving doesn't get Ben up
		at.world.leave(at.ben)
		at.run(1)
		expect(bunk.ActionText).toBe("Lie down")
		at.world.press(at.ann, bunk)
		expect(at.ann.Character.HumanoidRootPart.Anchored).toBe(true)
	end)
end)

-- The buy pads in the camp: a prompt pressed in the world, not an ask from the HUD. Each pad checks the role itself.
local config = Economy.DEFAULT
local LEVELS = { 1, 1, 1 } -- enough beds for several counselors, and cabin slots left to buy
local SEASON = 5 -- rebirths: late enough that every building is open
-- Small enough that an attribute, which keeps about seven digits, shows every dollar of it.
local PURSE = 1e7

-- The name on the first cabin slot's pad.
local lodge
for _, site in Sites.all() do
	if site.w > 0 and site.x == Sites.CABINS[1].x and site.z == Sites.CABINS[1].z then
		lodge = site.name
	end
end

-- Each pad, how to know it, and what the next buy on it costs and adds to what the camp shows.
local PADS = {
	{
		name = "lodge upgrade pad",
		action = "Upgrade",
		title = function(_: any): string
			return `{lodge} level `
		end,
		attribute = "CabinLevels",
		cost = function(before: string): number
			return Economy.upgradeCost(config, tonumber(string.split(before, ",")[1]) :: number)
		end,
		after = function(before: string): string
			local levels = string.split(before, ",")
			levels[1] = tostring(tonumber(levels[1]) :: number + 1)
			return table.concat(levels, ",")
		end,
	},
	{
		name = "activity pad",
		action = "Build",
		-- One pad an activity, gone once built: each buy is on the next one's.
		title = function(before: string): string
			local count = if before == "" then 0 else #string.split(before, ",")
			return `{Economy.ACTIVITIES[count + 1].name} `
		end,
		attribute = "Activities",
		cost = function(before: string): number
			local count = if before == "" then 0 else #string.split(before, ",")
			return Economy.ACTIVITIES[count + 1].cost
		end,
		after = function(before: string): string
			local ids = if before == "" then {} else string.split(before, ",")
			table.insert(ids, Economy.ACTIVITIES[#ids + 1].id)
			return table.concat(ids, ",")
		end,
	},
	{
		name = "cabin pad",
		action = "Buy",
		title = function(_: any): string
			return ""
		end,
		attribute = "CabinLevels",
		cost = function(before: string): number
			return Economy.cabinCost(config, #string.split(before, ","))
		end,
		after = function(before: string): string
			return `{before},1`
		end,
	},
	{
		name = "counselor pad",
		action = "Hire",
		title = function(_: any): string
			return "Counselor "
		end,
		attribute = "Counselors",
		cost = function(before: number): number
			return Economy.counselorCost(config, before, SEASON)
		end,
		after = function(before: number): number
			return before + 1
		end,
	},
}

for _, kind: any in PADS do
	describe(`the {kind.name}`, function()
		local at = open({ cash = PURSE, cabinLevels = table.clone(LEVELS), rebirths = SEASON })
		local world = at.world

		-- Presses the pad as it stands now (each purchase rebuilds the pads), and says what that bought and cost.
		local function press(player: any): (any, any, number)
			at.run(1)
			local before, cash = at.state:GetAttribute(kind.attribute), at.state:GetAttribute("Cash")
			local title = kind.title(before)
			local pad
			for _, found in world.workspace.Camp:GetDescendants() do
				if
					found.ClassName == "ProximityPrompt"
					and found.ActionText == kind.action
					and string.sub(found.ObjectText, 1, #title) == title
				then
					pad = found
					break
				end
			end
			assert(pad, `no {kind.name}`)
			world.press(player, pad)
			at.run(1)
			assert(
				#world.workspace.Camp.Campers:GetChildren() == 0,
				"a camper came: the cash is no longer only the pads'"
			)
			return before, at.state:GetAttribute(kind.attribute), cash - at.state:GetAttribute("Cash")
		end
		local function buys(player: any)
			local before, after, paid = press(player)
			expect(after).toBe(kind.after(before))
			expect(paid).toBe(kind.cost(before))
		end
		local function refused(player: any)
			local before, after, paid = press(player)
			expect(after).toBe(before)
			expect(paid).toBe(0)
		end

		it("sells to the director", function()
			buys(at.ann)
		end)

		it("sells nothing to staff while they may not spend, and tells them", function()
			refused(at.ben)
			local told = table.concat(world.told[at.ben] or {}, "\n")
			expect(string.find(told, "hasn't let staff spend", 1, true) ~= nil).toBe(true)
		end)

		it("sells to staff, from the camp's cash, once the director says they may", function()
			world.ask(at.ann, "staffSpend", true)
			buys(at.ben)
		end)

		it("sells nothing to staff who have left, though spending is still on", function()
			world.leave(at.ben)
			refused(at.ben)
			expect(at.state:GetAttribute("StaffCanSpend")).toBe(true)
			expect(world.errors).toEqual({})
		end)
	end)
end

-- This server's lock on a save can run out while Roblox's saving is down. A player who left could then have played on
-- another server, and paid there, before this one's save gets through.
describe("a save another server has had since", function()
	local key = `player_{ANN}`
	local function elsewhere(lock: any): (any, any)
		local at = open()
		local save = table.clone(at.world.store[key])
		save.cash, save.receipts, save.lock = 777, { "bought elsewhere" }, lock
		at.world.store[key] = save
		return at, save
	end
	-- Buys here, and returns what Roblox has been told so far.
	local function buy(at: any): () -> string
		local decision
		coroutine.wrap(function()
			decision = at.world.game:GetService("MarketplaceService").ProcessReceipt({
				PurchaseId = "bought here",
				ProductId = Products.developerProducts.cashPack,
				PlayerId = ANN,
			})
		end)()
		at.run(1)
		return function()
			return tostring(decision)
		end
	end
	-- `meanwhile` is what makes this server write its own copy.
	local function keeps(lock: any, meanwhile: (any) -> ())
		local at, save = elsewhere(lock)
		meanwhile(at)
		expect(at.world.store[key]).toEqual(save)
		expect(at.ann:GetAttribute("Saving")).toBe(false)
		expect(#at.world.warnings).toBe(1)
		at.world.leave(at.ann)
		at.run(2)
		expect(at.world.store[key]).toEqual(save)
		expect(at.world.errors).toEqual({})
	end

	for held, lock in { ["holds it"] = { jobId = "another server", time = os.time() }, ["has let go of it"] = false } do
		describe(`while that server {held}`, function()
			it("is left alone when the player buys here, and Roblox is told to ask again", function()
				keeps(lock or nil, function(at)
					expect(buy(at)()).toBe("Enum.ProductPurchaseDecision.NotProcessedYet")
				end)
			end)

			it("is left alone by an autosave", function()
				keeps(lock or nil, function(at)
					at.run(65)
				end)
			end)

			it("is left alone when the player leaves here", function()
				keeps(lock or nil, function(at)
					at.world.leave(at.ann)
					at.run(2)
				end)
			end)
		end)
	end

	-- The first try fails, and the other server has the save and lets go of it before the second.
	local function keepsAtRetry(start: (any) -> ())
		local at = open()
		at.world.savesDropped = 1
		start(at)
		at.run(1)
		expect(at.world.savesDropped).toBe(0)
		local save = table.clone(at.world.store[key])
		save.cash, save.receipts, save.lock = 777, { "bought elsewhere" }, nil
		at.world.store[key] = save
		at.run(5)
		expect(at.world.store[key]).toEqual(save)
		expect(at.world.errors).toEqual({})
	end

	it("is left alone by a purchase's second try, and the purchase isn't granted", function()
		local answer
		keepsAtRetry(function(at)
			answer = buy(at)
		end)
		expect(answer()).toBe("Enum.ProductPurchaseDecision.NotProcessedYet")
	end)

	it("is left alone by a last save's second try", function()
		keepsAtRetry(function(at)
			at.world.leave(at.ann)
		end)
	end)

	it("isn't promised to the staff member who runs the camp next", function()
		local at = open()
		at.world.store[`player_{BEN}`].lock = nil
		at.run(65)
		expect(at.ben:GetAttribute("Saving")).toBe(false)
		at.world.leave(at.ann)
		at.run(2)
		local told = table.concat(at.world.told[at.ben], "\n")
		expect(string.find(told, "a new one that won't be saved", 1, true) ~= nil).toBe(true)
	end)
end)

describe("a last save that lands while Roblox answers with an error", function()
	it("is kept, unlocked, with no warning that it was lost", function()
		local at = open()
		at.world.savesUnheard = 1
		at.world.leave(at.ann)
		at.run(5)
		local save = at.world.store[`player_{ANN}`]
		expect(at.world.savesUnheard).toBe(0)
		expect(save.lock).toBe(nil)
		expect(save.cash > RICH / 2).toBe(true)
		expect(at.world.warnings).toEqual({})
		expect(at.world.errors).toEqual({})
	end)
end)

describe("a lodge going up a level", function()
	it("brings a player caught in its new back wall into the aisle, and leaves one in the open", function()
		-- The second season: the lodge's next level is for sale.
		local at = open({ rebirths = 1 })
		local lodge
		for _, site in Sites.all() do
			lodge = if site.id == "lodge_1" then site else lodge
		end
		-- The lodge faces +Z. Level 2's back wall goes up 9 studs behind the middle; level 1's stands at 1.
		local function stand(player: any, x: number, z: number)
			local root = player.Character.HumanoidRootPart
			local y = at.world.workspace.Camp.Sites.lodge_1:FindFirstChild("Floor", true).Position.Y
			player.Character:PivotTo(CFrame.new(x, y + 3.5, z))
			return root.Position
		end
		stand(at.ann, lodge.x - 10, lodge.z - 9.5)
		local clear = stand(at.ben, lodge.x - 10, lodge.z - 20)
		at.world.ask(at.ann, "upgrade", 1, 2)
		at.run(1)
		expect(at.state:GetAttribute("CabinLevels")).toBe("2")
		local moved = at.ann.Character.HumanoidRootPart.Position
		expect(moved.X).toBeCloseTo(lodge.x, 1e-3)
		expect(moved.Z).toBeCloseTo(lodge.z - 8, 1e-3)
		expect(at.ben.Character.HumanoidRootPart.Position).toBe(clear)
		expect(at.world.errors).toEqual({})
	end)
end)
