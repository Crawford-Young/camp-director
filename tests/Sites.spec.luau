--!strict
-- Sites transcribe Gemini's reviewed layout dataset (valley_sites.json). The dataset values are embedded below as
-- literals, generated from the JSON by a script: CI has no docs folder, so this spec never reads the JSON.
local Boundary = require("../src/shared/Boundary")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- sites[]: id, label, stretch, x, z, y, w, d, kind.
local SITES: { { any } } = {
	{ "entrance_arch", "Entrance Arch & Gatehouse", "Mouth", 0, 235, 14, 38, 18, "landmark" },
	{ "parking_bay", "Staff/Visitor Parking", "Mouth", 42, 212, 15, 22, 28, "road" },
	{ "welcome_bridge", "Athletics Creek Footbridge", "Athletic", -26.5, 112.5, 18, 16, 10, "bridge" },
	{ "flagpole_green", "Flagpole Green + Bell & Map", "Main St", 0, 150, 18, 46, 34, "hub" },
	{ "camp_office", "Camp Office & Shop Pads", "Main St", 44, 142, 18.5, 32, 24, "building" },
	{ "mess_hall", "Mess Hall (10x10 Doors)", "Main St", 7, 77.1, 21, 61, 47.8, "building" },
	{ "arts_crafts", "Arts & Crafts Pavilion", "Main St", 74, 88, 21, 28, 22, "activity" },
	{ "snack_shack", "Snack Shack", "Main St", -40, 98, 19.5, 18, 16, "activity" },
	{ "soccer_pitch", "Soccer Pitch", "Athletic", -168, 118, 18, 92, 62, "court" },
	{ "basketball_pavilion", "Open Basketball Pavilion", "Athletic", -82, 118, 18, 54, 84, "court" },
	{ "tennis_court", "Tennis Court", "Athletic", -142, 45, 18, 44, 72, "court" },
	{ "campfire_ring", "Lakeside Campfire Ring", "Waterfront", 0, -33, 18.5, 60, 60, "activity" },
	{ "waterfront_dock", "H-Dock + Low Dive + Crib", "Waterfront", -75.5, -55, 17, 63, 66, "water" },
	{ "high_dive", "High Dive Tower (S2)", "Waterfront", -172, -61.25, 16, 28, 22.5, "water" },
	{ "water_blob", "Water Blob (S2)", "Waterfront", -131.5, -53, 16, 23, 50, "water" },
	{ "waterslide", "Waterslide (S3)", "Waterfront", -124, -129, 20, 76, 56, "water" },
	{ "lodge_1", "Lodge 1 (38x28)", "Terrace 1", 70, 42, 26, 38, 28, "lodge" },
	{ "lodge_2", "Lodge 2 (38x28)", "Terrace 1", 112, 32, 26, 38, 28, "lodge" },
	{ "washhouse", "Timber Washhouse", "Terrace 1", 82, 2, 26, 22, 18, "building" },
	{ "lodge_3", "Lodge 3 (38x28)", "Terrace 1", 66, -32, 26, 38, 28, "lodge" },
	{ "lodge_4", "Lodge 4 (38x28)", "Terrace 1", 112, -40, 26, 38, 28, "lodge" },
	{ "stair_a", "Staircase A (#8)", "Terrace 2A", 132, 12, 33, 24, 12, "stair" },
	{ "cabin_1", "Cabin 1 (3p)", "Terrace 2A", 156, 40, 40, 22, 20, "cabin" },
	{ "cabin_2", "Cabin 2 (3p)", "Terrace 2A", 168, 8, 40, 22, 20, "cabin" },
	{ "cabin_3", "Cabin 3 (3p)", "Terrace 2A", 158, -24, 40, 22, 20, "cabin" },
	{ "hammocks", "Hammock Grove", "Terrace 2A", 142, 68, 38, 26, 22, "activity" },
	{ "archery", "Archery (Shoots East -> Berm)", "Side Terrace", 88, -105, 32, 34, 54, "activity" },
	{ "stair_b", "Staircase B (#8)", "Terrace 2B", 54, -148, 35, 22, 12, "stair" },
	{ "cabin_4", "Cabin 4 (3p)", "Terrace 2B", 86, -162, 42, 22, 20, "cabin" },
	{ "cabin_5", "Cabin 5 (3p)", "Terrace 2B", 118, -172, 42, 22, 20, "cabin" },
	{ "cabin_6", "Cabin 6 (3p)", "Terrace 2B", 94, -196, 42, 22, 20, "cabin" },
	{ "guitar_clearing", "Guitar Clearing (S2)", "Terrace 2B", 52, -182, 40, 24, 22, "activity" },
	{ "stair_c", "Switchback Stairs C (#8)", "Terrace 3", 92, -220, 50, 16, 22, "stair" },
	{ "cabin_7", "Cabin 7 (3p)", "Terrace 3", 116, -236, 58, 22, 20, "cabin" },
	{ "cabin_8", "Cabin 8 (3p)", "Terrace 3", 82, -252, 58, 22, 20, "cabin" },
	{ "stargazing", "Summit Stargazing Deck (S3)", "Lookout", 18, -282, 76, 30, 30, "activity" },
}

-- meta.world_bounds, car_queue_slots, backcountry_landmarks (id, label, x, z, y).
local CAR_QUEUE: { { number } } = {
	{ 5, 250 },
	{ 5, 272 },
	{ 5, 294 },
	{ 5, 316 },
	{ 5, 338 },
}
local LANDMARKS: { { any } } = {
	{ "waterfall_pool", "Upper Waterfall Pool", -34, -275, 58 },
	{ "boulder_field", "Mossy Boulder Field", -212, -235, 64 },
	{ "fire_tower", "Old Fire Tower Ridge", 195, -295, 88 },
	{ "pine_hollow", "West Pine Hollow", -232, -60, 52 },
}

local STRETCHES = {
	"Mouth",
	"Main St",
	"Athletic",
	"Waterfront",
	"Terrace 1",
	"Terrace 2A",
	"Side Terrace",
	"Terrace 2B",
	"Terrace 3",
	"Lookout",
}

-- Dataset ids map to Luau ids by dropping case, underscores and dots: stair_a, stairA and STAIR_A all match.
local function norm(id: string): string
	return (string.gsub(string.lower(id), "[_%.%s]", ""))
end

local function byId(): { [string]: Sites.Site }
	local out: { [string]: Sites.Site } = {}
	for _, s in Sites.all() do
		out[norm(s.id)] = s
	end
	return out
end

local function row(id: string): { any }
	for _, r in SITES do
		if r[1] == id then
			return r
		end
	end
	error(`no dataset site {id}`)
end

local function site(id: string): Sites.Site
	local s = byId()[norm(id)]
	if s == nil then
		error(`Sites.all() has no site for dataset id {id}`)
	end
	return s
end

local function halves(s: any): (number, number)
	local w, d = s.w or 0, s.d or 0
	if math.abs(math.sin(s.yaw or 0)) > 0.7 then
		return d / 2, w / 2
	end
	return w / 2, d / 2
end

local function expectAt(p: { x: number, z: number }, id: string)
	local r = row(id)
	if p.x ~= r[4] or p.z ~= r[5] then
		error(`expected ({r[4]}, {r[5]}) for {id}, got ({p.x}, {p.z})`)
	end
end

describe("Sites.all transcribes the dataset", function()
	it("holds every dataset site with its x, z, y, w, d, kind, label and stretch exactly", function()
		local ids = byId()
		for _, r in SITES do
			local s: any = ids[norm(r[1])]
			if s == nil then
				error(`missing dataset site {r[1]}`)
			end
			expect(s.label).toBe(r[2])
			expect(s.stretch).toBe(r[3])
			expect(s.x).toBe(r[4])
			expect(s.z).toBe(r[5])
			expect(s.y).toBe(r[6])
			expect(s.w).toBe(r[7])
			expect(s.d).toBe(r[8])
			expect(s.kind).toBe(r[9])
		end
	end)

	it("gives every site a unique id and a dataset stretch", function()
		local seen: { [string]: boolean } = {}
		local stretchSet: { [string]: boolean } = {}
		for _, name in STRETCHES do
			stretchSet[name] = true
		end
		for _, s in Sites.all() do
			expect(type(s.id)).toBe("string")
			expect(seen[norm(s.id)]).toBe(nil)
			seen[norm(s.id)] = true
			expect(stretchSet[s.stretch] == true).toBe(true)
		end
		for _, r in SITES do
			expect(site(r[1]).stretch).toBe(r[3])
		end
		expect(#Sites.all() >= #SITES + 3).toBe(true) -- the dataset plus the spawn and the two buy pads
	end)

	it("keeps pad, spawn and activity entries beside the dataset ones", function()
		local ids = byId()
		for _, id in { "spawn", "pad.counselor", "pad.rebirth" } do
			if ids[norm(id)] == nil then
				error(`missing site {id}`)
			end
		end
	end)

	it("is the camp the dataset describes: mouth at +Z, headwall and summit at -Z", function()
		local mouthMin, otherMax = math.huge, -math.huge
		local summit = math.huge
		for _, r in SITES do
			if r[3] == "Mouth" then
				mouthMin = math.min(mouthMin, r[5])
			else
				otherMax = math.max(otherMax, r[5])
			end
			summit = math.min(summit, r[5])
		end
		for _, r in SITES do
			local s = site(r[1])
			if s.stretch == "Mouth" then
				expect(s.z > otherMax).toBe(true)
			else
				expect(s.z < mouthMin).toBe(true)
			end
		end
		expect(site("stargazing").z).toBe(summit)
	end)

	it("climbs in elevation along the route: mouth, main street, terraces 1, 2, 3, lookout", function()
		local function span(zones: { string }, skip: { string }?): (number, number)
			local lo, hi = math.huge, -math.huge
			for _, r in SITES do
				local s: any = site(r[1])
				local keep = table.find(zones, s.stretch) ~= nil and not (skip and table.find(skip, s.kind))
				if keep then
					lo, hi = math.min(lo, s.y), math.max(hi, s.y)
				end
			end
			return lo, hi
		end
		local _, mouthHi = span({ "Mouth" })
		local mainLo, mainHi = span({ "Main St" })
		local t1Lo, t1Hi = span({ "Terrace 1" })
		local t2Lo, t2Hi = span({ "Terrace 2A", "Terrace 2B" }, { "stair", "bridge" })
		local t3Lo, t3Hi = span({ "Terrace 3" }, { "stair", "bridge" })
		local lookLo = span({ "Lookout" })
		expect(mouthHi <= mainLo).toBe(true)
		expect(mainHi < t1Lo).toBe(true)
		expect(t1Hi < t2Lo).toBe(true)
		expect(t2Hi < t3Lo).toBe(true)
		expect(t3Hi < lookLo).toBe(true)
	end)
end)

describe("Sites extras", function()
	it("transcribes CAR_QUEUE, five slots in order", function()
		expect(#Sites.CAR_QUEUE).toBe(#CAR_QUEUE)
		for i, p in CAR_QUEUE do
			expect(Sites.CAR_QUEUE[i].x).toBe(p[1])
			expect(Sites.CAR_QUEUE[i].z).toBe(p[2])
		end
	end)

	it("transcribes LANDMARKS from backcountry_landmarks", function()
		expect(#Sites.LANDMARKS).toBe(#LANDMARKS)
		for _, l in LANDMARKS do
			local found: any = nil
			for _, got in Sites.LANDMARKS do
				if norm(got.id) == norm(l[1]) then
					found = got
				end
			end
			if found == nil then
				error(`missing landmark {l[1]}`)
			end
			expect(found.label).toBe(l[2])
			expect(found.x).toBe(l[3])
			expect(found.z).toBe(l[4])
			expect(found.y).toBe(l[5])
		end
	end)
end)

describe("Sites: display names", function()
	it("gives every site a sign name: no size, no note in parentheses, no '+' list, no 'Pads'", function()
		local bad = {}
		for _, s in Sites.all() do
			local n: any = (s :: any).name
			if
				type(n) ~= "string"
				or n == ""
				or string.find(n, "%d%s*[xX]%s*%d")
				or string.find(n, "[%(%)%+]")
				or string.find(n, "Pads")
			then
				table.insert(bad, `{s.id}: {n}`)
			end
		end
		expect(bad).toEqual({})
	end)

	it("names every site uniquely", function()
		local seen: { [string]: string } = {}
		local dupes = {}
		for _, s in Sites.all() do
			local n = (s :: any).name
			if seen[n] then
				table.insert(dupes, `{seen[n]} and {s.id}: {n}`)
			end
			seen[n] = s.id
		end
		expect(dupes).toEqual({})
	end)

	it("reads as a camper would on a sign", function()
		local want = {
			lodge_1 = "Lodge 1",
			cabin_3 = "Cabin 3",
			mess_hall = "Mess Hall",
			waterfront_dock = "Swim Dock",
			high_dive = "High Dive",
			camp_office = "Camp Office",
			waterslide = "Waterslide",
			snack_shack = "Snack Shack",
		}
		for id, n in want do
			expect(`{id}: {(site(id) :: any).name}`).toBe(`{id}: {n}`)
		end
	end)
end)

describe("Sites named tables", function()
	it("puts the gate at the entrance arch", function()
		expectAt(Sites.GATE, "entrance_arch")
	end)

	it("spawns the player beside the camp office or the flagpole green, inside the camp", function()
		local function near(id: string): boolean
			local r = row(id)
			return math.abs(Sites.SPAWN.x - r[4]) <= r[7] / 2 + 6 and math.abs(Sites.SPAWN.z - r[5]) <= r[8] / 2 + 6
		end
		expect(near("camp_office") or near("flagpole_green")).toBe(true)
		expect(Boundary.inside(Sites.SPAWN.x, Sites.SPAWN.z)).toBe(true)
	end)

	it("keeps the buy pads inside the camp office footprint", function()
		local r = row("camp_office")
		for _, name in { "counselor", "rebirth" } do
			local p = Sites.PADS[name]
			if p == nil then
				error(`missing pad {name}`)
			end
			expect(math.abs(p.x - r[4]) <= r[7] / 2).toBe(true)
			expect(math.abs(p.z - r[5]) <= r[8] / 2).toBe(true)
		end
	end)

	it("maps the activities onto dataset sites", function()
		expectAt(Sites.ACTIVITIES.messHall, "mess_hall")
		expectAt(Sites.ACTIVITIES.campfire, "campfire_ring")
		expectAt(Sites.ACTIVITIES.craftHut, "arts_crafts")
		expectAt(Sites.ACTIVITIES.hammocks, "hammocks")
		expectAt(Sites.ACTIVITIES.snackShack, "snack_shack")
		expectAt(Sites.ACTIVITIES.stargazing, "stargazing")
		expectAt(Sites.ACTIVITIES.soccer, "soccer_pitch")
		expectAt(Sites.ACTIVITIES.basketball, "basketball_pavilion")
		expectAt(Sites.ACTIVITIES.tennis, "tennis_court")
		expectAt(Sites.ACTIVITIES.archery, "archery")
		expectAt(Sites.ACTIVITIES.guitar, "guitar_clearing")
		expectAt(Sites.ACTIVITIES.swimDock, "waterfront_dock")
		expectAt(Sites.ACTIVITIES.waterBlob, "water_blob")
		expectAt(Sites.ACTIVITIES.highDive, "high_dive")
		expectAt(Sites.ACTIVITIES.waterslide, "waterslide")
		local n = 0
		for _ in Sites.ACTIVITIES do
			n += 1
		end
		expect(n).toBe(15)
	end)

	it("maps activity ids and site ids one to one", function()
		local n = 0
		local sold: { [string]: boolean } = {}
		for activity, p in Sites.ACTIVITIES do
			n += 1
			local id = Sites.activitySite(activity)
			assert(id, `{activity} has no site`)
			expectAt(p, id)
			expect(sold[id]).toBe(nil)
			sold[id] = true
		end
		expect(n).toBe(15)
		expect(Sites.activitySite("nowhere")).toBe(nil)
	end)

	it("maps the fields onto dataset sites", function()
		expectAt(Sites.FIELDS.soccer, "soccer_pitch")
		expectAt(Sites.FIELDS.basketball, "basketball_pavilion")
		expectAt(Sites.FIELDS.tennis, "tennis_court")
		expectAt(Sites.FIELDS.archery, "archery")
		expectAt(Sites.FIELDS.guitar, "guitar_clearing")
	end)

	it("lists 12 cabin slots: lodges 1-4 then cabins 1-8", function()
		expect(#Sites.CABINS).toBe(12)
		for i = 1, 4 do
			expectAt(Sites.CABINS[i], `lodge_{i}`)
		end
		for i = 1, 8 do
			expectAt(Sites.CABINS[4 + i], `cabin_{i}`)
		end
	end)

	it("places the workout field inside the camp, dry, and with the athletic pads", function()
		local w = Sites.FIELDS.workout
		expect(Boundary.inside(w.x, w.z)).toBe(true)
		expect(Heightmap.water(w.x, w.z)).toBe(nil)
		-- not on top of another dataset pad, except the open basketball pavilion
		for _, r in SITES do
			if r[1] ~= "basketball_pavilion" and r[9] ~= "water" then
				local hx, hz = r[7] / 2, r[8] / 2
				if math.abs(w.x - r[4]) < hx and math.abs(w.z - r[5]) < hz then
					error(`the workout field sits inside {r[1]}`)
				end
			end
		end
		-- within 30 studs of an athletic pad's rectangle
		local best = math.huge
		for _, id in { "basketball_pavilion", "soccer_pitch", "tennis_court" } do
			local r = row(id)
			local dx = math.max(math.abs(w.x - r[4]) - r[7] / 2, 0)
			local dz = math.max(math.abs(w.z - r[5]) - r[8] / 2, 0)
			best = math.min(best, math.sqrt(dx * dx + dz * dz))
		end
		expect(best <= 30).toBe(true)
	end)
end)

describe("Sites.flats", function()
	it("is every non-water dataset site and no water site", function()
		local flats: { [string]: Sites.Site } = {}
		for _, s in Sites.flats() do
			flats[norm(s.id)] = s
		end
		for _, r in SITES do
			if r[9] == "water" or r[9] == "bridge" then
				expect(flats[norm(r[1])]).toBe(nil)
			elseif flats[norm(r[1])] == nil then
				error(`{r[1]} is not flattened`)
			end
		end
	end)

	it("keeps the flattened pads from overlapping, with a quarter-turn swapping width and depth", function()
		local list = {}
		for _, s in Sites.flats() do
			for _, r in SITES do
				if norm(r[1]) == norm(s.id) then
					table.insert(list, s)
				end
			end
		end
		for i = 1, #list do
			for j = i + 1, #list do
				local a, b = list[i], list[j]
				local ahx, ahz = halves(a)
				local bhx, bhz = halves(b)
				if math.abs(a.x - b.x) < ahx + bhx and math.abs(a.z - b.z) < ahz + bhz then
					error(`pads {a.id} and {b.id} overlap`)
				end
			end
		end
	end)
end)

describe("Sites yaw", function()
	it("keeps yaw a number when present", function()
		for _, s in Sites.all() do
			local yaw = (s :: any).yaw
			expect(yaw == nil or type(yaw) == "number").toBe(true)
		end
	end)

	it("faces every walk-in door onto dry ground inside the boundary, clear of every walk-in pad", function()
		-- Walk-in shells: every lodge, cabin and building, plus the snack shack.
		local walkIns: { { any } } = {}
		for _, r in SITES do
			if r[9] == "lodge" or r[9] == "cabin" or r[9] == "building" or r[1] == "snack_shack" then
				table.insert(walkIns, r)
			end
		end
		local checked = 0
		for _, door in Paths.DOORS do
			local a = door.approach
			expect(Heightmap.water(a.x, a.z)).toBe(nil)
			expect(Boundary.inside(a.x, a.z)).toBe(true)
			for _, r in walkIns do
				if math.abs(a.x - r[4]) < r[7] / 2 + 1 and math.abs(a.z - r[5]) < r[8] / 2 + 1 then
					error(`{door.id}'s door approach ({a.x}, {a.z}) stands on {r[1]}`)
				end
			end
			checked += 1
		end
		expect(checked).toBe(#walkIns)
		-- Its -X side is the creek: the door faces +Z onto the athletics trail.
		expect((site("snack_shack") :: any).yaw).toBe(math.pi)
	end)
end)

describe("Sites: the flagpole", function()
	it("stands on the flagpole green's west side, clear of main street", function()
		expect(Sites.FLAGPOLE.x).toBe(-14)
		expect(Sites.FLAGPOLE.z).toBe(150)
	end)
end)

describe("Sites.labelRange", function()
	it("reaches the entrance arch from every named place in the front of camp", function()
		for _, id in
			{
				"flagpole_green",
				"camp_office",
				"welcome_bridge",
				"snack_shack",
				"basketball_pavilion",
				"mess_hall",
				"arts_crafts",
			}
		do
			local s = site(id) :: any
			local gate = math.sqrt((s.x - Sites.GATE.x) ^ 2 + (s.z - Sites.GATE.z) ^ 2)
			expect(Sites.labelRange(s.x, s.z) >= gate + 30).toBe(true)
		end
	end)

	it("stays short for the back of camp, and stretches to a reach asked for", function()
		local far = site("stargazing") :: any
		expect(Sites.labelRange(far.x, far.z)).toBe(85)
		expect(Sites.labelRange(far.x, far.z, 100)).toBe(130)
	end)
end)
