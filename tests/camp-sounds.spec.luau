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
local SLACK = 2 -- seconds a wait may look off by: the server counts campers once a tick
local BELL_SLACK = 2 * FRAME -- a bell and its new block may be seen a frame or so apart, either way
local TOYS = {
	high_dive = "At High Dive",
	waterfront_dock = "At Swim Dock", -- the low dive
	water_blob = "At Water Blob",
	waterslide = "At Waterslide",
}

local profile = SaveData.default(0, 1)
profile.rebirths = 4
profile.cabinLevels = { 3, 3, 3, 3, 3 }
for _, activity in Economy.ACTIVITIES do
	table.insert(profile.activities, activity.id)
end

local function prompt(within: any, action: string): any
	for _, found in within:GetDescendants() do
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
	-- Ann runs the camp: she breaks up every fight and brings back every camper. Returns who she just brought back.
	local function tend(): { [any]: boolean }
		local fight = prompt(world.workspace.Camp.Fights, "Break up")
		if fight then
			world.press(ann, fight)
		end
		local back = {}
		for _, camper in world.workspace.Camp.Campers:GetChildren() do
			local lost = prompt(camper, "Bring back")
			if lost then
				world.press(ann, lost)
				back[camper] = true
			end
		end
		return back
	end
	local block = CampDay.at(CampDay.DEFAULT, 0).block.id
	-- When each new block began and each bell rang; `rung` starts at 0 so a bell at the start counts too.
	local changes: { number }, rings: { number }, rung = {}, {}, 0
	local wrong: { string } = {}
	local visited: { [string]: boolean } = {}
	-- By activity id: the most and the least its wait can have run down since it last played, and how many times that was;
	-- how many campers stood there at each of the last frames, latest first; how often it started from silence.
	local waited: { [string]: number } = {}
	local quiet: { [string]: number } = {}
	local heard: { [string]: number } = {}
	local before: { [string]: { { least: number, most: number } } } = {}
	local stood: { [any]: { at: any, frames: number } } = {} -- where each camper last was, for how many frames
	local volumes: { [string]: number } = {} -- of each sound that played, a frame ago
	local starts: { [string]: number } = {}
	local soft = false -- one played under its full volume, as a small group's does
	local was: { [string]: boolean } = {}
	-- Campers up over the lake, by the last place they were at while up there (a bell can change their status on the way
	-- down). Then those who just came down on it and have not splashed yet: when, where from, and whether they are surely
	-- riding a toy, not walking down from one.
	local up: { [any]: string } = {}
	local down: { [any]: { at: number, was: string, rider: boolean } } = {}
	local splashed: { [string]: number } = {}
	-- A day, and up to three more until everything has been heard: some days nobody picks the low dive.
	local days = 1
	local function unheard(): boolean
		for id in Sounds.ACTIVITIES do
			if not world.played[id] then
				return true
			end
		end
		for site in TOYS do
			if not world.played[`{site} splash`] then
				return true
			end
		end
		return false
	end
	local function hearBell()
		for _ = rung + 1, world.played.Bell or 0 do
			table.insert(rings, world.now - opened)
		end
		rung = world.played.Bell or 0
	end
	while #world.errors == 0 do
		if world.now >= opened + days * DAY then
			if days == 4 or not unheard() then
				break
			end
			days += 1
		end
		world.step(FRAME)
		local now = CampDay.at(CampDay.DEFAULT, world.now - opened).block.id
		if now ~= block then
			block = now
			table.insert(changes, world.now - opened)
		end
		hearBell()
		local at: { [string]: number } = {}
		-- Standing there for two frames, which is one of the server's ticks, or for one: a rider moves again after one.
		local settled: { [string]: number } = {}
		local still: { [string]: number } = {}
		local back = tend()
		for _, camper in world.workspace.Camp.Campers:GetChildren() do
			local status = camper:GetAttribute("Status")
			local root = camper.HumanoidRootPart.Position
			local stand = stood[camper]
			local frames = if stand and stand.at == root then stand.frames + 1 else 0
			stood[camper] = { at = root, frames = frames }
			if not back[camper] and status and not prompt(camper, "Call back") then
				at[status] = (at[status] or 0) + 1 -- one walking out of camp still shows where it was
				settled[status] = (settled[status] or 0) + (if frames >= 2 then 1 else 0)
				still[status] = (still[status] or 0) + (if frames >= 1 then 1 else 0)
			end
			local over = Heightmap.water(root.X, root.Z) ~= nil
			if over and root.Y > Heightmap.LAKE_WATER_Y + 4 then
				up[camper] = if status and string.find(status, "^At ") then status else up[camper] or ""
			elseif up[camper] and over then
				up[camper], down[camper] =
					nil,
					{ at = world.now, was = up[camper], rider = status ~= nil and string.find(status, "^At ") ~= nil }
			end
		end
		for id in Sounds.ACTIVITIES do
			local clip, gap = Sounds.ACTIVITIES[id].clip, Sounds.ACTIVITIES[id].gap
			local status = `At {Economy.activity(id).name}`
			-- A rider on the low dive is at the swim dock too, but its sound counts only the campers standing there.
			local heads, standing = at[status] or 0, settled[status] or 0
			local there = heads > 0
			visited[id] = visited[id] or there
			if gap and there then
				local shortest, longest = Sounds.wait(gap, 0), Sounds.wait(gap, 1)
				waited[id] = (waited[id] or longest) + FRAME * Sounds.pace(heads)
				quiet[id] = (quiet[id] or 0) + (if standing > 0 then FRAME * Sounds.pace(standing) else 0)
				if world.played[id] ~= heard[id] then
					if waited[id] < shortest - SLACK then
						table.insert(
							wrong,
							`{world.now - opened} s: {id} played again after {waited[id]} s of {shortest}`
						)
					end
					waited[id], quiet[id], heard[id] = 0, 0, world.played[id]
				elseif quiet[id] > longest + SLACK then
					table.insert(wrong, `{world.now - opened} s: {id} is silent after {quiet[id]} s of {longest}`)
				end
			end
			-- Last frame's volume fits the campers there about then. A rider whose turn has just come moves a frame later.
			local counts = before[id] or {}
			before[id] = { { least = standing, most = still[status] or 0 }, counts[1], counts[2] }
			local volume = volumes[id]
			volumes[id] = if world.playing[id] then sounds[id].Sound.Volume else nil
			if volume then
				soft = soft or volume < clip.volume * 0.9
				local fits = false
				for _, count in before[id] do
					fits = fits
						or volume >= clip.volume * Sounds.loudness(count.least) - 1e-6
							and volume <= clip.volume * Sounds.loudness(count.most) + 1e-6
				end
				if not fits then
					table.insert(wrong, `{world.now - opened} s: {id} was at volume {volume} with {heads} there`)
				end
			end
			if world.playing[id] and not was[id] then
				starts[id] = (starts[id] or 0) + 1
			end
			was[id] = world.playing[id]
			if (world.playing[id] == true) and not there then
				table.insert(wrong, `{world.now - opened} s: {id} sounds with nobody there`)
			elseif there and gap == nil and not world.playing[id] then
				table.insert(wrong, `{world.now - opened} s: {id} is silent with a camper there`)
			end
		end
		for site, toy in TOYS do
			local name = `{site} splash`
			for _ = (splashed[site] or 0) + 1, world.played[name] or 0 do
				-- A rider of this toy who came down by it, each for one splash.
				local rider
				for camper, landing in down do
					local root = camper.HumanoidRootPart.Position
					local place = sounds[name].Position
					local near = math.sqrt((root.X - place.X) ^ 2 + (root.Z - place.Z) ^ 2) < 40
					if landing.was == toy and world.now - landing.at <= 2 * FRAME and near then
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
		for camper, landing in down do
			if world.now - landing.at > 2 * FRAME then
				down[camper] = nil
				if landing.rider then
					table.insert(wrong, `{world.now - opened} s: {camper} landed with no splash`)
				end
			end
		end
	end

	-- The last block's bell may be a frame or so behind it too.
	for _ = 1, BELL_SLACK / FRAME do
		world.step(FRAME)
		hearBell()
	end
	-- Each bell answers one new block close by, and each new block gets one.
	local unrung = table.clone(changes)
	local offBeat: { string } = {}
	for _, rang in rings do
		local answered = false
		for i, changed in unrung do
			if math.abs(rang - changed) <= BELL_SLACK then
				table.remove(unrung, i)
				answered = true
				break
			end
		end
		if not answered then
			table.insert(offBeat, `{rang} s: the bell rang with no new block`)
		end
	end
	for _, changed in unrung do
		table.insert(offBeat, `{changed} s: a new block with no bell`)
	end

	it("plays without a script error", function()
		expect(world.errors).toEqual({})
		expect(world.warnings).toEqual({})
	end)

	it("rings the bell at every new block and at no other time", function()
		expect(offBeat).toEqual({})
		expect(#changes).toBe(days * (#CampDay.DEFAULT.day + #CampDay.DEFAULT.night))
	end)

	it("sounds an activity while campers are at it and at no other time", function()
		expect(wrong).toEqual({})
		for id in Sounds.ACTIVITIES do
			expect(visited[id] or world.played[id] == nil).toBe(true)
		end
		expect(soft).toBe(true)
	end)

	it("sounds every activity that has a sound", function()
		for id in Sounds.ACTIVITIES do
			expect(`{id} {(world.played[id] or 0) > 0}`).toBe(`{id} true`)
		end
	end)

	it("starts a loop only when campers turn up", function()
		for id, activity in Sounds.ACTIVITIES do
			if not activity.gap then
				expect(`{id} {world.played[id] or 0}`).toBe(`{id} {starts[id] or 0}`)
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
		for site in TOYS do
			for _, at in Sites.all() do
				if at.id == site then
					check(`{site} splash`, at, Sounds.SPLASH, false)
					count += 1
				end
			end
		end
		expect(#sounds:GetChildren()).toBe(count)
	end)

	it("splashes at every water toy", function()
		for site in TOYS do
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
			tend()
		end
		expect(sounding() > 0).toBe(true)
		world.leave(ann)
		world.step(1)
		expect(sounding()).toBe(0)
	end)
end)
