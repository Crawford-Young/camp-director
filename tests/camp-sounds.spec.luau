--!nocheck
-- Runs the real server code (src/server, on the stand-ins in tests/roblox.luau) with a camp that owns every activity,
-- and checks where each sound is and when it plays. It can't tell how one sounds, or whether Roblox still serves it.

local CampDay = require("../src/shared/CampDay")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")
local Sites = require("../src/shared/Sites")
local Sounds = require("../src/shared/Sounds")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FRAME = 1 / 4
local DAY = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
local DIRECTOR = 11
local TOYS = { "high_dive", "waterfront_dock", "water_blob", "waterslide" }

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
	local sounds = world.workspace.Sounds
	local block, bells = CampDay.at(CampDay.DEFAULT, 0).block.id, 0
	local wrong: { string } = {}
	local visited: { [string]: boolean } = {}
	-- By activity id: how often it may have played, at the shortest waits; how often it started from silence.
	local most: { [string]: number } = {}
	local starts: { [string]: number } = {}
	local soft = false -- one played under its full volume, as a small group's does
	local was: { [string]: boolean } = {}
	-- Campers in the air over the lake, and those who just came down on it, by when.
	local up: { [any]: boolean } = {}
	local down: { [any]: number } = {}
	local splashed: { [string]: number } = {}
	while world.now < opened + DAY and #world.errors == 0 do
		world.step(FRAME)
		local now = CampDay.at(CampDay.DEFAULT, world.now - opened).block.id
		if now ~= block then
			block = now
			bells += 1
		end
		local at: { [string]: number } = {}
		for _, camper in world.workspace.Camp.Campers:GetChildren() do
			local status = camper:GetAttribute("Status")
			local lost = prompt(camper, "Bring back")
			if lost then
				world.press(ann, lost)
			elseif status and not prompt(camper, "Call back") then
				at[status] = (at[status] or 0) + 1 -- one walking out of camp still shows where it was
			end
			local root = camper.HumanoidRootPart.Position
			local over = Heightmap.water(root.X, root.Z) ~= nil
			if over and root.Y > Heightmap.LAKE_WATER_Y + 4 then
				up[camper] = true
			elseif up[camper] and over then
				up[camper], down[camper] = nil, world.now
			end
		end
		for id in Sounds.ACTIVITIES do
			local clip, gap = Sounds.ACTIVITIES[id].clip, Sounds.ACTIVITIES[id].gap
			local heads = at[`At {Economy.activity(id).name}`] or 0
			local there = heads > 0
			visited[id] = visited[id] or there
			if gap then
				most[id] = (most[id] or 1) + FRAME * Sounds.pace(heads) / Sounds.wait(gap, 0)
			end
			if world.playing[id] then
				starts[id] = (starts[id] or 0) + (if was[id] then 0 else 1)
				local volume = sounds[id].Sound.Volume
				soft = soft or volume < clip.volume * 0.9
				if volume < clip.volume * Sounds.loudness(1) - 1e-3 or volume > clip.volume + 1e-3 then
					table.insert(wrong, `{world.now - opened} s: {id} is at volume {volume}`)
				end
			end
			was[id] = world.playing[id]
			if (world.playing[id] == true) and not there then
				table.insert(wrong, `{world.now - opened} s: {id} sounds with nobody there`)
			elseif there and gap == nil and not world.playing[id] then
				table.insert(wrong, `{world.now - opened} s: {id} is silent with a camper there`)
			end
		end
		for _, site in TOYS do
			local name = `{site} splash`
			for _ = (splashed[site] or 0) + 1, world.played[name] or 0 do
				-- One rider who came down by this toy, each for one splash.
				local rider
				for camper, when in down do
					local root = camper.HumanoidRootPart.Position
					local place = sounds[name].Position
					local near = math.sqrt((root.X - place.X) ^ 2 + (root.Z - place.Z) ^ 2) < 40
					if world.now - when <= 2 * FRAME and near then
						rider = camper
					end
				end
				if rider then
					down[rider] = nil
				else
					table.insert(wrong, `{world.now - opened} s: a splash at {site} with nobody landing`)
				end
			end
			splashed[site] = world.played[name] or 0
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
		expect(soft).toBe(true)
		local count = 0
		for id, been in visited do
			expect(`{id} {(world.played[id] or 0) > 0}`).toBe(`{id} {been}`)
			count += if been then 1 else 0
		end
		-- The snack shack serves only camps with no mess hall.
		expect(count >= 6).toBe(true)
	end)

	it("never repeats a sound sooner than its shortest wait, nor starts a loop over", function()
		for id, activity in Sounds.ACTIVITIES do
			local played = world.played[id] or 0
			if activity.gap then
				expect(`{id} {played <= most[id]}`).toBe(`{id} true`)
			else
				expect(`{id} {played}`).toBe(`{id} {starts[id] or 0}`)
			end
		end
	end)

	it("has one sound a place, where the activity is, fading with distance, for every client", function()
		expect(sounds.ModelStreamingMode.Name).toBe("Persistent")
		local function check(name: string, at: { x: number, z: number }, clip: Sounds.Clip, looped: boolean)
			local part = sounds[name]
			expect(#part:GetChildren()).toBe(1)
			expect(part.Position.X).toBeCloseTo(at.x, 0.01)
			expect(part.Position.Z).toBeCloseTo(at.z, 0.01)
			expect(part.Sound.SoundId).toBe(clip.id)
			expect(part.Sound.Looped == true).toBe(looped)
			expect(part.Sound.RollOffMinDistance).toBe(clip.near)
			expect(part.Sound.RollOffMaxDistance).toBe(clip.far)
		end
		check("Bell", Sounds.bellAt(), Sounds.BELL, false)
		local count = 1
		for id, activity in Sounds.ACTIVITIES do
			check(id, Sites.ACTIVITIES[id], activity.clip, activity.gap == nil)
			count += 1
		end
		for _, site in TOYS do
			for _, at in Sites.all() do
				if at.id == site then
					check(`{site} splash`, at, Sounds.SPLASH, false)
					count += 1
				end
			end
		end
		expect(#sounds:GetChildren()).toBe(count)
	end)

	it("splashes at the high dive, the blob and the slide", function()
		for _, site in { "high_dive", "water_blob", "waterslide" } do
			expect(`{site} {(world.played[`{site} splash`] or 0) > 0}`).toBe(`{site} true`)
		end
	end)

	it("falls silent when the director leaves", function()
		local function sounding(): number
			local count = 0
			for id in Sounds.ACTIVITIES do
				count += if world.playing[id] then 1 else 0
			end
			return count
		end
		local ends = world.now + 120
		while sounding() == 0 and world.now < ends do
			world.step(FRAME)
		end
		expect(sounding() > 0).toBe(true)
		world.leave(ann)
		world.step(1)
		expect(sounding()).toBe(0)
	end)
end)
