--!strict
-- Seasons open the camp in six tiers that follow the valley outward and upward (camp-director#17): a site can be
-- bought only once its tier's season has come, and a new season needs every site of the current tier.
local Harness = require("./harness")
local Lots = require("../src/shared/Lots")
local Seasons = require("../src/shared/Seasons")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- Written from the issue's Done-when, not from Seasons.
local TIERS = {
	{ "Opening summer", { "mess_hall", "lodge_1", "campfire_ring", "hammocks" } },
	{ "Main street", { "lodge_2", "snack_shack", "arts_crafts", "soccer_pitch" } },
	{ "Lakeside", { "lodge_3", "lodge_4", "waterfront_dock", "basketball_pavilion", "tennis_court" } },
	{ "First terrace", { "cabin_1", "cabin_2", "cabin_3", "archery", "water_blob", "high_dive" } },
	{ "Upper terrace", { "cabin_4", "cabin_5", "cabin_6", "guitar_clearing", "waterslide" } },
	{ "Summit", { "cabin_7", "cabin_8", "stargazing" } },
}

local function sorted(list: { string }): { string }
	local out = table.clone(list)
	table.sort(out)
	return out
end

local function all(tiers: number): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	for t = 1, tiers do
		for _, id in TIERS[t][2] do
			owned[id] = true
		end
	end
	return owned
end

describe("Seasons.TIERS", function()
	it("lists the six tiers of the issue, in season order", function()
		expect(Seasons.LAST).toBe(6)
		expect(#Seasons.TIERS).toBe(6)
		for i, row in TIERS do
			local tier = Seasons.TIERS[i]
			expect(`{tier.season} {tier.name}`).toBe(`{i} {row[1]}`)
			expect(sorted(tier.sites)).toEqual(sorted(row[2]))
		end
		expect(table.isfrozen(Seasons.TIERS)).toBe(true)
	end)

	it("puts every purchasable site in exactly one tier, and only purchasable sites", function()
		local count: { [string]: number } = {}
		for _, tier in Seasons.TIERS do
			for _, id in tier.sites do
				count[id] = (count[id] or 0) + 1
				expect(`{id} {Lots.isLot(id)}`).toBe(`{id} true`)
			end
		end
		for _, id in Lots.PURCHASABLE do
			expect(`{id} {count[id]}`).toBe(`{id} 1`)
		end
	end)
end)

describe("Seasons and the activity catalog", function()
	it("sells every tier site but the lodges and cabins as exactly one activity, and no other", function()
		local tierSites: { [string]: boolean } = {}
		for _, tier in Seasons.TIERS do
			for _, id in tier.sites do
				if not (string.match(id, "^lodge_") or string.match(id, "^cabin_")) then
					tierSites[id] = true
					local activity = Sites.siteActivity(id)
					assert(activity, `{id} is sold as no activity`)
					expect(Sites.activitySite(activity)).toBe(id)
				end
			end
		end
		local seen: { [string]: boolean } = {}
		for activity in Sites.ACTIVITIES do
			local id = Sites.activitySite(activity) :: string
			expect(`{activity} {tierSites[id] == true}`).toBe(`{activity} true`)
			expect(seen[id]).toBe(nil)
			seen[id] = true
		end
		for id in tierSites do
			expect(`{id} {seen[id] == true}`).toBe(`{id} true`)
		end
	end)
end)

describe("Seasons.tierOf / season / open", function()
	it("finds a site's tier, nil for a site that is not sold", function()
		expect(Seasons.tierOf("mess_hall")).toBe(1)
		expect(Seasons.tierOf("waterfront_dock")).toBe(3)
		expect(Seasons.tierOf("stargazing")).toBe(6)
		expect(Seasons.tierOf("camp_office")).toBe(nil)
	end)

	it("counts the season from rebirths: the first season is 1", function()
		expect(Seasons.season(0)).toBe(1)
		expect(Seasons.season(5)).toBe(6)
		expect(Seasons.season(9)).toBe(10)
	end)

	it("opens a site once its tier's season has come, and never a site that is not sold", function()
		expect(Seasons.open("hammocks", 0)).toBe(true)
		expect(Seasons.open("soccer_pitch", 0)).toBe(false)
		expect(Seasons.open("soccer_pitch", 1)).toBe(true)
		expect(Seasons.open("cabin_8", 4)).toBe(false)
		expect(Seasons.open("cabin_8", 5)).toBe(true)
		expect(Seasons.open("cabin_8", 12)).toBe(true)
		expect(Seasons.open("camp_office", 12)).toBe(false)
	end)
end)

describe("Seasons.unlocked / locked / opensNext", function()
	it("splits the purchasable sites into open and locked at every season", function()
		for rebirths = 0, 7 do
			local open, shut = Seasons.unlocked(rebirths), Seasons.locked(rebirths)
			local both = table.clone(open)
			for _, id in shut do
				table.insert(both, id)
			end
			expect(sorted(both)).toEqual(sorted(Lots.PURCHASABLE))
			for _, id in open do
				expect(Seasons.open(id, rebirths)).toBe(true)
			end
			for _, id in shut do
				expect(Seasons.open(id, rebirths)).toBe(false)
			end
		end
		expect(sorted(Seasons.unlocked(0))).toEqual(sorted(TIERS[1][2]))
		expect(#Seasons.locked(5)).toBe(0)
	end)

	it("names what the next season opens, and nothing after the last", function()
		expect(sorted(Seasons.opensNext(0) :: { string })).toEqual(sorted(TIERS[2][2]))
		expect(sorted(Seasons.opensNext(4) :: { string })).toEqual(sorted(TIERS[6][2]))
		expect(Seasons.opensNext(5)).toBe(nil)
		expect(Seasons.opensNext(8)).toBe(nil)
	end)
end)

describe("Seasons.tierComplete", function()
	it("needs every site of the current tier", function()
		expect(Seasons.tierComplete(all(1), 0)).toBe(true)
		local missing = all(1)
		missing.hammocks = nil
		expect(Seasons.tierComplete(missing, 0)).toBe(false)
		expect(Seasons.tierComplete(all(2), 2)).toBe(false)
		expect(Seasons.tierComplete(all(3), 2)).toBe(true)
	end)

	it("counts sites owned above the tier (an old save) and is always met after the last season", function()
		expect(Seasons.tierComplete(all(6), 0)).toBe(true)
		expect(Seasons.tierComplete({}, 6)).toBe(true)
		expect(Seasons.tierComplete({}, 5)).toBe(false)
	end)
end)

describe("Seasons cabins", function()
	it("runs the cabin slots lodges 1-4 then cabins 1-8, never down a tier", function()
		local want = { "lodge_1", "lodge_2", "lodge_3", "lodge_4" }
		for i = 1, 8 do
			table.insert(want, `cabin_{i}`)
		end
		expect(Seasons.CABIN_SLOTS).toEqual(want)
		for i = 2, #Seasons.CABIN_SLOTS do
			local a, b = Seasons.CABIN_SLOTS[i - 1], Seasons.CABIN_SLOTS[i]
			expect((Seasons.tierOf(a) :: number) <= (Seasons.tierOf(b) :: number)).toBe(true)
		end
		expect(#Seasons.CABIN_SLOTS).toBe(#Sites.CABINS)
	end)

	it("allows as many cabins as the open tiers hold lodges and cabins", function()
		local want = { 1, 2, 4, 7, 10, 12, 12 }
		for rebirths, n in want do
			expect(`season {rebirths}: {Seasons.maxCabins(rebirths - 1)}`).toBe(`season {rebirths}: {n}`)
		end
	end)

	it("lists what a profile owns by site: its first cabin slots and its activities' sites", function()
		local owned = Seasons.ownedSites(2, { "messHall", "swimDock", "nowhere" })
		local ids: { string } = {}
		for id, v in owned do
			expect(v).toBe(true)
			table.insert(ids, id)
		end
		expect(sorted(ids)).toEqual(sorted({ "lodge_1", "lodge_2", "mess_hall", "waterfront_dock" }))
	end)
end)

describe("Seasons.andList", function()
	it("joins one, two and three names", function()
		expect(Seasons.andList({})).toBe("")
		expect(Seasons.andList({ "A" })).toBe("A")
		expect(Seasons.andList({ "A", "B" })).toBe("A and B")
		expect(Seasons.andList({ "A", "B", "C" })).toBe("A, B and C")
	end)
end)

describe("Seasons.siteNames", function()
	it("reads sites as a camper does, in the order given", function()
		expect(Seasons.siteNames({ "snack_shack", "mess_hall" })).toEqual({ "Snack Shack", "Mess Hall" })
	end)
end)

describe("Seasons.unbought", function()
	it("lists the current tier's sites the camp lacks, in tier order", function()
		expect(Seasons.unbought(0, 1, {})).toEqual({ "mess_hall", "campfire_ring", "hammocks" })
		expect(Seasons.unbought(0, 1, { "campfire" })).toEqual({ "mess_hall", "hammocks" })
	end)
	it("is empty once the tier is owned and after the last season", function()
		expect(#Seasons.unbought(0, 1, { "messHall", "campfire", "hammocks" })).toBe(0)
		expect(#Seasons.unbought(6, 1, {})).toBe(0)
	end)
end)

describe("Seasons.plan", function()
	it("names season 1 and what is still to buy when nothing is bought", function()
		expect(Seasons.plan(0, 1, {})).toBe(
			"Season 1: Opening summer\n"
				.. "Still to buy: Mess Hall, Campfire Ring, Hammock Grove\n"
				.. "Season 2 opens: Lodge 2, Snack Shack, Arts & Crafts, Soccer Pitch"
		)
	end)
	it("shortens the list mid-tier", function()
		expect(Seasons.plan(0, 1, { "messHall" })).toBe(
			"Season 1: Opening summer\n"
				.. "Still to buy: Campfire Ring, Hammock Grove\n"
				.. "Season 2 opens: Lodge 2, Snack Shack, Arts & Crafts, Soccer Pitch"
		)
	end)
	it("says the tier is all built when it is", function()
		expect(Seasons.plan(0, 1, { "messHall", "campfire", "hammocks" })).toBe(
			"Season 1: Opening summer\nOpening summer: all built\n"
				.. "Season 2 opens: Lodge 2, Snack Shack, Arts & Crafts, Soccer Pitch"
		)
	end)
	it("says every building is open from the last season on", function()
		expect(Seasons.plan(5, 12, { "stargazing" })).toBe(
			"Season 6: Summit\nSummit: all built\nEvery building is open: new seasons raise income"
		)
		expect(Seasons.plan(6, 12, {})).toBe("Season 7\nEvery building is open: new seasons raise income")
	end)
end)

describe("Seasons.activitiesTotal", function()
	it("counts the activities open this season", function()
		expect(Seasons.activitiesTotal(0, {})).toBe(3)
		expect(Seasons.activitiesTotal(1, {})).toBe(6)
	end)
	it("adds owned activities above the season", function()
		expect(Seasons.activitiesTotal(0, { stargazing = true })).toBe(4)
		expect(Seasons.activitiesTotal(0, { messHall = true })).toBe(3)
	end)
	it("counts every activity once all seasons are open", function()
		expect(Seasons.activitiesTotal(5, {})).toBe(15)
	end)
end)

describe("Seasons.visitable", function()
	it("drops the activities across open water and keeps the rest", function()
		local out = Seasons.visitable({
			highDive = true,
			waterBlob = true,
			waterslide = true,
			swimDock = true,
			messHall = true,
		})
		expect(out.highDive).toBe(nil)
		expect(out.waterBlob).toBe(nil)
		expect(out.waterslide).toBe(nil)
		expect(out.swimDock).toBe(true)
		expect(out.messHall).toBe(true)
	end)
	it("does not change the set it is given", function()
		local owned = { highDive = true }
		Seasons.visitable(owned)
		expect(owned.highDive).toBe(true)
	end)
end)
