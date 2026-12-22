--!strict
local fs = require("@lune/fs")

local Harness = require("./harness")
local Economy = require("../src/shared/Economy")
local Looks = require("../src/shared/Looks")
local Outfits = require("../src/shared/Outfits")
local Patrol = require("../src/shared/Patrol")
local Products = require("../src/shared/Products")
local Rating = require("../src/shared/Rating")
local Seasons = require("../src/shared/Seasons")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function same(a: { number }, b: { number }): boolean
	return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]
end

-- How far apart two colours are: the sum of the channel differences.
local function distance(a: { number }, b: { number }): number
	return math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3])
end

local function validColour(colour: any): boolean
	if type(colour) ~= "table" or #colour ~= 3 then
		return false
	end
	for _, channel in colour do
		if type(channel) ~= "number" or channel ~= math.floor(channel) or channel < 0 or channel > 255 then
			return false
		end
	end
	return true
end

local function count(set: { [string]: boolean }): number
	local n = 0
	for _ in set do
		n += 1
	end
	return n
end

local function noPass(): boolean
	return false
end

local function anyPass(): boolean
	return true
end

local function ids(): { string }
	local out = {}
	for _, outfit in Outfits.CATALOG do
		table.insert(out, outfit.id)
	end
	return out
end

local function withKind(kind: string): { Outfits.Outfit }
	local out = {}
	for _, outfit in Outfits.CATALOG do
		if outfit.how.kind == kind then
			table.insert(out, outfit)
		end
	end
	return out
end

describe("Outfits catalog", function()
	it("lists the first set in shop order", function()
		expect(ids()).toEqual({ "classicGreen", "lifeguard", "trailGuide", "storyteller", "campChef", "headGold" })
	end)

	it("is frozen, entries and colours included", function()
		expect(table.isfrozen(Outfits.CATALOG)).toBe(true)
		for _, outfit in Outfits.CATALOG do
			expect(table.isfrozen(outfit)).toBe(true)
			expect(table.isfrozen(outfit.how)).toBe(true)
			expect(table.isfrozen(outfit.shirt)).toBe(true)
			expect(table.isfrozen(outfit.shorts)).toBe(true)
		end
	end)

	it("gives every outfit a unique id, a name, and valid shirt, shorts and head colours", function()
		local seen: { [string]: boolean } = {}
		for _, outfit in Outfits.CATALOG do
			expect(type(outfit.id)).toBe("string")
			expect(seen[outfit.id]).toBe(nil)
			seen[outfit.id] = true
			expect(type(outfit.name) == "string" and #outfit.name > 0).toBe(true)
			expect(validColour(outfit.shirt)).toBe(true)
			expect(validColour(outfit.shorts)).toBe(true)
			if outfit.head ~= nil then
				expect(validColour(outfit.head)).toBe(true)
			end
		end
	end)

	it("names the outfits for the shop", function()
		local names = {}
		for _, outfit in Outfits.CATALOG do
			names[outfit.id] = outfit.name
		end
		expect(names).toEqual({
			classicGreen = "Classic Green",
			lifeguard = "Lifeguard",
			trailGuide = "Trail Guide",
			storyteller = "Campfire Storyteller",
			campChef = "Camp Chef",
			headGold = "Head Counselor Gold",
		})
	end)

	it("never gives two outfits the same shirt, and keeps every shirt clear of the others", function()
		for i, a in Outfits.CATALOG do
			for j, b in Outfits.CATALOG do
				if i < j then
					expect(same(a.shirt, b.shirt)).toBe(false)
					expect(distance(a.shirt, b.shirt) >= 40).toBe(true)
				end
			end
		end
	end)

	it("keeps outfit shirts off the camper palette, and all but the chef's white clear of it", function()
		for _, outfit in Outfits.CATALOG do
			for _, shirt in Looks.SHIRTS do
				expect(same(outfit.shirt, shirt)).toBe(false)
				if outfit.id ~= "campChef" then
					expect(distance(outfit.shirt, shirt) >= 40).toBe(true)
				end
			end
		end
	end)

	it("makes Classic Green today's counselor look: the green shirt, khaki shorts, free", function()
		local classic = assert(Outfits.get("classicGreen"))
		expect(Outfits.DEFAULT).toBe("classicGreen")
		expect(Outfits.CATALOG[1].id).toBe(Outfits.DEFAULT)
		expect(same(classic.shirt, { 39, 174, 96 })).toBe(true)
		expect(same(classic.shorts, Looks.KHAKI)).toBe(true)
		expect(classic.how.kind).toBe("free")
	end)

	it("is got only for free, cash, a season or a Robux pass: a direct purchase, no odds", function()
		for _, outfit in Outfits.CATALOG do
			local kind = outfit.how.kind
			expect(kind == "free" or kind == "cash" or kind == "season" or kind == "robux").toBe(true)
		end
	end)

	it("states the price, season or pass of every outfit that is not free", function()
		for _, outfit in Outfits.CATALOG do
			local how = outfit.how :: any
			if how.kind == "cash" then
				expect(type(how.price) == "number" and how.price > 0 and how.price == math.floor(how.price)).toBe(true)
			elseif how.kind == "season" then
				expect(type(how.season) == "number" and how.season == math.floor(how.season)).toBe(true)
				expect(how.season >= 2 and how.season <= Seasons.LAST).toBe(true)
			elseif how.kind == "robux" then
				expect(type(how.pass)).toBe("string")
				expect(type((Products.gamePasses :: any)[how.pass])).toBe("number")
			end
		end
	end)

	it("has exactly one free outfit, two or more bought with cash and one or more earned by a season", function()
		expect(#withKind("free")).toBe(1)
		expect(#withKind("cash") >= 2).toBe(true)
		expect(#withKind("season") >= 1).toBe(true)
	end)

	it("prices the first set as proposed", function()
		local lifeguard = assert(Outfits.get("lifeguard")).how :: any
		local trail = assert(Outfits.get("trailGuide")).how :: any
		local story = assert(Outfits.get("storyteller")).how :: any
		expect(lifeguard.kind).toBe("cash")
		expect(lifeguard.price).toBe(6_000)
		expect(trail.kind).toBe("cash")
		expect(trail.price).toBe(45_000)
		expect(story.kind).toBe("season")
		expect(story.season).toBe(3)
		expect(assert(Outfits.get("campChef")).how.kind).toBe("robux")
		expect(assert(Outfits.get("headGold")).how.kind).toBe("robux")
	end)

	it("gives each Robux outfit its own pass, and maps the pass back to it", function()
		local passes: { [string]: boolean } = {}
		for _, outfit in withKind("robux") do
			local pass = (outfit.how :: any).pass
			expect(passes[pass]).toBe(nil)
			passes[pass] = true
			expect(Outfits.forPass(pass)).toBe(outfit.id)
		end
		expect(Outfits.forPass("cash2x")).toBe(nil)
		expect(Outfits.forPass("nope")).toBe(nil)
	end)
end)

describe("Outfits.get", function()
	it("finds an outfit by id and returns nil for anything else", function()
		expect(assert(Outfits.get("lifeguard")).name).toBe("Lifeguard")
		expect(Outfits.get("nope")).toBe(nil)
		expect(Outfits.get(nil :: any)).toBe(nil)
		expect(Outfits.get(5 :: any)).toBe(nil)
	end)
end)

describe("Outfits.owned", function()
	it("always owns the free outfit, even with nothing saved", function()
		local owned = Outfits.owned({}, 0, noPass)
		expect(owned.classicGreen).toBe(true)
		expect(count(owned)).toBe(1)
	end)
	it("owns a season outfit once its season has come (season = rebirths + 1), never before", function()
		expect(Outfits.owned({}, 1, noPass).storyteller).toBe(nil)
		expect(Outfits.owned({}, 2, noPass).storyteller).toBe(true)
		expect(Outfits.owned({}, 5, noPass).storyteller).toBe(true)
	end)
	it("owns a Robux outfit while its own pass is owned, whatever is saved", function()
		local owned = Outfits.owned({}, 0, function(pass)
			return pass == "outfitCampChef"
		end)
		expect(owned.campChef).toBe(true)
		expect(owned.headGold).toBe(nil)
		expect(count(owned)).toBe(2)
	end)
	it("gives no cash or season outfit for a pass", function()
		expect(count(Outfits.owned({}, 0, anyPass))).toBe(3)
	end)
	it("owns what the saved list holds, ignoring unknown ids", function()
		local owned = Outfits.owned({ "lifeguard", "headGold", "nope" }, 0, noPass)
		expect(owned.lifeguard).toBe(true)
		expect(owned.headGold).toBe(true)
		expect(owned.nope).toBe(nil)
		expect(owned.trailGuide).toBe(nil)
		expect(count(owned)).toBe(3)
	end)
end)

describe("Outfits.canBuy", function()
	local function canBuy(cash: number, saved: { string }, rebirths: number, id: string)
		return Outfits.canBuy(cash, Outfits.owned(saved, rebirths, noPass), id)
	end

	it("refuses an unknown id", function()
		local ok, reason = canBuy(1e9, {}, 0, "nope")
		expect(ok).toBe(false)
		expect(reason).toBe("unknown")
	end)
	it("refuses an outfit already owned: the free one, a bought one, a reached season's", function()
		for _, case in { { {}, 0, "classicGreen" }, { { "lifeguard" }, 0, "lifeguard" }, { {}, 2, "storyteller" } } do
			local ok, reason = canBuy(1e9, case[1] :: { string }, case[2] :: number, case[3] :: string)
			expect(ok).toBe(false)
			expect(reason).toBe("owned")
		end
	end)
	it("refuses a Robux outfit for cash", function()
		local ok, reason = canBuy(1e9, {}, 0, "campChef")
		expect(ok).toBe(false)
		expect(reason).toBe("robux")
	end)
	it("refuses a season outfit before its season: it is earned, not bought", function()
		local ok, reason = canBuy(1e9, {}, 0, "storyteller")
		expect(ok).toBe(false)
		expect(reason).toBe("season")
	end)
	it("refuses a cash outfit the director cannot afford, and sells it at exactly its price", function()
		local ok, reason = canBuy(5_999, {}, 0, "lifeguard")
		expect(ok).toBe(false)
		expect(reason).toBe("cash")
		local yes, none = canBuy(6_000, {}, 0, "lifeguard")
		expect(yes).toBe(true)
		expect(none).toBe(nil)
	end)
end)

describe("Outfits.canWear", function()
	it("is true only for an owned, known outfit", function()
		local owned = Outfits.owned({ "lifeguard" }, 0, noPass)
		expect(Outfits.canWear(owned, "classicGreen")).toBe(true)
		expect(Outfits.canWear(owned, "lifeguard")).toBe(true)
		expect(Outfits.canWear(owned, "trailGuide")).toBe(false)
		expect(Outfits.canWear(owned, "nope")).toBe(false)
	end)
end)

describe("Outfits.wearing", function()
	it("is the saved pick while it is owned", function()
		expect(Outfits.wearing(Outfits.owned({ "lifeguard" }, 0, noPass), "lifeguard")).toBe("lifeguard")
		expect(Outfits.wearing(Outfits.owned({}, 2, noPass), "storyteller")).toBe("storyteller")
		expect(Outfits.wearing(Outfits.owned({}, 0, anyPass), "headGold")).toBe("headGold")
	end)
	it("falls back to Classic Green for an unknown, missing or no-longer-owned pick", function()
		expect(Outfits.wearing(Outfits.owned({ "nope" }, 0, noPass), "nope")).toBe("classicGreen")
		expect(Outfits.wearing(Outfits.owned({}, 0, noPass), nil)).toBe("classicGreen")
		expect(Outfits.wearing(Outfits.owned({}, 0, noPass), "lifeguard")).toBe("classicGreen")
		expect(Outfits.wearing(Outfits.owned({}, 0, noPass), "storyteller")).toBe("classicGreen")
		expect(Outfits.wearing(Outfits.owned({}, 0, noPass), "headGold")).toBe("classicGreen")
	end)
end)

describe("Outfits.grant", function()
	it("adds a known outfit once, as a new list", function()
		local saved = { "lifeguard" }
		local out = Outfits.grant(saved, "headGold")
		expect(out).toEqual({ "lifeguard", "headGold" })
		expect(saved).toEqual({ "lifeguard" })
		expect(Outfits.grant(out, "headGold")).toEqual({ "lifeguard", "headGold" })
	end)
	it("ignores an unknown id", function()
		expect(Outfits.grant({}, "nope")).toEqual({})
	end)
	it("keeps saved ids this version does not know", function()
		expect(Outfits.grant({ "fromNextUpdate" }, "headGold")).toEqual({ "fromNextUpdate", "headGold" })
	end)
end)

describe("Outfits.ownedIds", function()
	it("lists the owned ids in shop (catalog) order, whatever order they were got in", function()
		local owned = Outfits.owned({ "headGold", "lifeguard" }, 2, noPass)
		expect(Outfits.ownedIds(owned)).toEqual({ "classicGreen", "lifeguard", "storyteller", "headGold" })
	end)
	it("lists only the free outfit for a new camp", function()
		expect(Outfits.ownedIds(Outfits.owned({}, 0, noPass))).toEqual({ "classicGreen" })
	end)
	it("skips ids the catalog does not know", function()
		expect(Outfits.ownedIds({ classicGreen = true, nope = true })).toEqual({ "classicGreen" })
	end)
end)

describe("Outfits.refusal", function()
	it("names the season a season outfit is earned in", function()
		expect(Outfits.refusal("storyteller", "season")).toBe("Campfire Storyteller is earned in Season 3")
	end)
	it("names the cash price when short of it", function()
		expect(Outfits.refusal("lifeguard", "cash")).toBe("Not enough cash: need $6,000")
		expect(Outfits.refusal("trailGuide", "cash")).toBe("Not enough cash: need $45,000")
	end)
	it("says an owned outfit is already owned", function()
		expect(Outfits.refusal("lifeguard", "owned")).toBe("You already own Lifeguard")
	end)
	it("says nothing for a Robux outfit (the client prompts), an unknown id or no reason", function()
		expect(Outfits.refusal("campChef", "robux")).toBe(nil)
		expect(Outfits.refusal("nope", "unknown")).toBe(nil)
		expect(Outfits.refusal("lifeguard", nil)).toBe(nil)
	end)
end)

describe("Outfits.state", function()
	local owned = Outfits.owned({ "lifeguard" }, 0, noPass)
	it("is wearing for the worn outfit and wear for another owned one", function()
		expect(Outfits.state(owned, "lifeguard", "lifeguard")).toBe("wearing")
		expect(Outfits.state(owned, "lifeguard", "classicGreen")).toBe("wear")
	end)
	it("is how it is got for an unowned one: cash, season or robux", function()
		expect(Outfits.state(owned, "lifeguard", "trailGuide")).toBe("cash")
		expect(Outfits.state(owned, "lifeguard", "storyteller")).toBe("season")
		expect(Outfits.state(owned, "lifeguard", "campChef")).toBe("robux")
	end)
	it("is nil for an unknown id", function()
		expect(Outfits.state(owned, "lifeguard", "nope")).toBe(nil)
	end)
end)

describe("Outfits change looks only", function()
	-- The game rules that set supervision, patrols and income: none of them reads an outfit.
	local RULES = { "Economy", "Rating", "Patrol", "Needs", "MissingRules", "Routes", "Seasons" }

	it("is never read by the supervision, patrol and income rules", function()
		for _, name in RULES do
			local source = string.lower(fs.readFile(`src/shared/{name}.luau`))
			expect(string.find(source, "outfit", 1, true)).toBe(nil)
		end
	end)

	it("leaves every Economy rule's answer the same whatever the director wears", function()
		local config = Economy.DEFAULT
		local function owner(rebirths: number, activities: { string }, outfit: string, outfits: { string }): any
			return {
				cash = 1e9,
				rebirths = rebirths,
				cabinLevels = Economy.fullLevels(config),
				activities = activities,
				outfit = outfit,
				outfits = outfits,
			}
		end
		local everything = {}
		for _, activity in Economy.ACTIVITIES do
			table.insert(everything, activity.id)
		end
		local buys, seasons = 0, 0
		for _, activities in { {}, everything } do
			local plain = owner(0, activities, "classicGreen", {})
			local dressed = owner(0, activities, "headGold", { "headGold", "lifeguard", "trailGuide" })
			for _, activity in Economy.ACTIVITIES do
				local a, ra = Economy.canBuyActivity(plain, activity.id)
				local b, rb = Economy.canBuyActivity(dressed, activity.id)
				expect(a).toBe(b)
				expect(ra).toBe(rb)
				buys += if a then 1 else 0
			end
			expect(Economy.canStartSeason(config, plain)).toBe(Economy.canStartSeason(config, dressed))
			seasons += if Economy.canStartSeason(config, plain) then 1 else 0
		end
		-- Both answers came up, so the comparisons above could have differed.
		expect(buys > 0).toBe(true)
		expect(seasons).toBe(1)
	end)

	it("keeps rating and patrol inputs outfit-free: their signatures take no outfit", function()
		-- Rating.stars reads only these fields; Patrol.beat takes (index, total, open sites).
		local inputs = { happiness = 0.8, present = 6, missing = 0, activitiesOwned = 3, activitiesTotal = 15 }
		local withOutfit = table.clone(inputs) :: any
		withOutfit.outfit = "headGold"
		expect(Rating.stars(inputs)).toBe(Rating.stars(withOutfit))
		expect(debug.info(Patrol.beat, "a")).toBe(3)
		expect(debug.info(Rating.stars, "a")).toBe(1)
	end)
end)
