--!nocheck
-- Runs the real server code (src/server, on the stand-ins in tests/roblox.luau) with a camp that owns every activity,
-- and checks when each sound plays. It can't tell how one sounds, or whether Roblox still serves it.

local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Sounds = require("../src/shared/Sounds")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FRAME = 1 / 4
local DAY = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
local DIRECTOR = 11

local profile = SaveData.default(0, 1)
profile.rebirths = 4
profile.cabinLevels = { 3, 3, 3, 3, 3 }
for _, activity in Economy.ACTIVITIES do
	table.insert(profile.activities, activity.id)
end

local function prompt(camper: any, action: string): any
	for _, found in camper:GetDescendants() do
		if found.ClassName == "ProximityPrompt" and found.ActionText == action then
			return found
		end
	end
	return nil
end

describe("the camp's sounds", function()
	local world = Roblox.new(1, { [`player_{DIRECTOR}`] = profile })
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") do
		assert(#world.errors == 0 and world.now < 60, `the server didn't start: {world.errors[1]}`)
		world.step(FRAME)
	end
	local opened = world.now -- the camp day starts here
	local ann = world.join("Ann", DIRECTOR)
	local block, bells = CampDay.at(CampDay.DEFAULT, 0).block.id, 0
	local wrong: { string } = {}
	local visited: { [string]: boolean } = {}
	while world.now < opened + DAY and #world.errors == 0 do
		world.step(FRAME)
		local now = CampDay.at(CampDay.DEFAULT, world.now - opened).block.id
		if now ~= block then
			block = now
			bells += 1
		end
		local at: { [string]: boolean } = {}
		for _, camper in world.workspace.Camp.Campers:GetChildren() do
			local status = camper:GetAttribute("Status")
			local lost = prompt(camper, "Bring back")
			if lost then
				world.press(ann, lost)
			elseif not at[status] and not prompt(camper, "Call back") then
				at[status] = true -- one walking out of camp still shows where it was
			end
		end
		for id in Sounds.ACTIVITIES do
			local there = at[`At {Economy.activity(id).name}`] == true
			visited[id] = visited[id] or there
			if (world.playing[id] == true) and not there then
				table.insert(wrong, `{world.now - opened} s: {id} sounds with nobody there`)
			elseif there and Sounds.ACTIVITIES[id].gap == nil and not world.playing[id] then
				table.insert(wrong, `{world.now - opened} s: {id} is silent with a camper there`)
			end
		end
	end

	it("plays without a script error", function()
		expect(world.errors).toEqual({})
		expect(world.warnings).toEqual({})
	end)

	it("rings the bell at every new block and at no other time", function()
		expect(bells).toBe(#CampDay.DEFAULT.day + #CampDay.DEFAULT.night)
		expect(world.played.Bell).toBe(bells)
	end)

	it("sounds an activity while campers are at it and at no other time", function()
		expect(wrong).toEqual({})
		local count = 0
		for id, been in visited do
			expect(`{id} {(world.played[id] or 0) > 0}`).toBe(`{id} {been}`)
			count += if been then 1 else 0
		end
		-- The snack shack serves only camps with no mess hall.
		expect(count >= 6).toBe(true)
	end)

	it("splashes at the high dive, the blob and the slide", function()
		for _, site in { "high_dive", "water_blob", "waterslide" } do
			expect(`{site} {(world.played[`{site} splash`] or 0) > 0}`).toBe(`{site} true`)
		end
	end)
end)
