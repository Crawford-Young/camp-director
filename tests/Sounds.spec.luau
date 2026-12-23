--!strict
local Decor = require("../src/shared/Decor")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Sites = require("../src/shared/Sites")
local Sounds = require("../src/shared/Sounds")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

describe("Sounds", function()
	it("gives every activity a sound, a splash or a place among the silent", function()
		local known = 0
		for _, activity in Economy.ACTIVITIES do
			local id = activity.id
			local ways = 0
			ways += if Sounds.ACTIVITIES[id] then 1 else 0
			ways += if table.find(Sounds.SILENT, id) then 1 else 0
			ways += if not Sounds.ACTIVITIES[id] and Sounds.splashes(Sites.activitySite(id) or "") then 1 else 0
			expect(`{id} {ways}`).toBe(`{id} 1`)
			known += if Sounds.ACTIVITIES[id] then 1 else 0
		end
		local listed = 0
		for _ in Sounds.ACTIVITIES do
			listed += 1
		end
		expect(listed).toBe(known)
	end)

	it("plays only Roblox assets, no louder than they are, that fade out inside the camp", function()
		local clips = { Sounds.BELL, Sounds.SPLASH }
		for _, activity in Sounds.ACTIVITIES do
			table.insert(clips, activity.clip)
			expect(activity.gap == nil or activity.gap > 0).toBe(true)
		end
		for _, clip in clips do
			expect(string.match(clip.id, "^rbxassetid://[1-9]%d+$")).toBe(clip.id)
			expect(clip.volume > 0 and clip.volume <= 1).toBe(true)
			expect(clip.near > 0 and clip.near < clip.far).toBe(true)
			expect(clip.far <= Sounds.BELL.far).toBe(true)
		end
	end)

	it("gets louder with a crowd, never past the clip's own volume", function()
		expect(Sounds.loudness(0)).toBe(0)
		expect(Sounds.loudness(1)).toBe(0.5)
		expect(Sounds.loudness(4) > Sounds.loudness(3)).toBe(true)
		expect(Sounds.loudness(8)).toBe(1)
		expect(Sounds.loudness(88)).toBe(1)
	end)

	it("comes more often with a crowd, three times as often at most", function()
		expect(Sounds.wait(30, 1, 0.5)).toBe(30)
		expect(Sounds.wait(30, 2, 0.5)).toBe(15)
		expect(Sounds.wait(30, 3, 0.5)).toBe(10)
		expect(Sounds.wait(30, 88, 0.5)).toBe(10)
		expect(Sounds.wait(30, 1, 0)).toBe(15)
		expect(Sounds.wait(30, 1, 1)).toBe(45)
	end)

	it("hangs the bell where the bell post stands", function()
		local at = Sounds.bellAt()
		local posts = 0
		for _, prop in Decor.ALL do
			if prop.kind == "bellPost" then
				posts += 1
				expect(prop.x).toBe(at.x)
				expect(prop.z).toBe(at.z)
			end
		end
		expect(posts).toBe(1)
	end)

	it("splashes at the water toys alone", function()
		expect(Sounds.splashes("water_blob")).toBe(true)
		expect(Sounds.splashes("campfire_ring")).toBe(false)
	end)
end)
