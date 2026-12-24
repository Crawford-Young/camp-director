--!nocheck
-- Things the camp stands on the ground, held to the ground as it is drawn: the terrain slopes straight between its
-- columns' middles, so a flat pad's edge is up to a few studs off the height it was given (Heightmap.drawn). Two whole
-- camps from tools/look's capture: season 5 with nothing bought but what a camp starts with, and one with everything.
-- Not --!strict, like whole-camp.spec: the stand-ins take any property.

local Decor = require("../src/shared/Decor")
local Harness = require("./harness")
local Lots = require("../src/shared/Lots")
local Scene = require("../tools/look/scene")
local WorldArt = require("../src/shared/WorldArt")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local WALKER = 7 -- a camper's own name hangs about this far over the floor

local selling = Scene.capture({ season = 5, hour = 12, full = false })
local owned = Scene.capture({ season = 5, hour = 12, full = true })

-- The drawn parts of `scene` called `name`, under a path holding `within`.
local function named(scene: any, name: string, within: string?): { any }
	local found = {}
	for _, p in scene.parts do
		if string.match(p.path, "[^/]+$") == name and (not within or string.find(p.path, within, 1, true)) then
			table.insert(found, p)
		end
	end
	assert(#found > 0, `no {name} in {within or "the camp"}`)
	return found
end
local function top(p: any): number
	return p.cframe[2] + p.size[2] / 2
end
local function bottom(p: any): number
	return p.cframe[2] - p.size[2] / 2
end

-- The drawn ground at (x, z), what the server cut away left out.
local function groundAt(scene: any, x: number, z: number): number
	local t = scene.terrain
	local u, v = (x - t.x0) / t.voxel - 0.5, (z - t.z0) / t.voxel - 0.5
	local i, k = math.floor(u), math.floor(v)
	local fx, fz = u - i, v - k
	local function at(di: number, dk: number): number
		return t.ground[(i + di) * t.nz + k + dk + 1]
	end
	return (1 - fx) * ((1 - fz) * at(0, 0) + fz * at(0, 1)) + fx * ((1 - fz) * at(1, 0) + fz * at(1, 1))
end

-- The drawn ground's lowest and highest under a level part, a sample a stud.
local function groundUnder(scene: any, p: any): (number, number)
	local low, high = math.huge, -math.huge
	local nx, nz = math.ceil(p.size[1]), math.ceil(p.size[3])
	for a = 0, nx do
		for b = 0, nz do
			local x = p.cframe[1] + (a / nx - 0.5) * p.size[1]
			local z = p.cframe[3] + (b / nz - 0.5) * p.size[3]
			local y = groundAt(scene, x, z)
			low, high = math.min(low, y), math.max(high, y)
		end
	end
	return low, high
end

describe("things standing on the camp's ground", function()
	it("lays an empty lot's outline on the grass, neither under it nor over it", function()
		local lines = named(selling, "LotLine")
		local lots = {}
		for _, line in lines do
			local low, high = groundUnder(selling, line)
			lots[string.match(line.path, "Sites/([^/]+)")] = true
			expect(high < top(line)).toBe(true)
			expect(bottom(line) - low <= 0.5).toBe(true) -- a stair cut beside a lot may dip under its line
		end
		local drawn = 0
		for id in lots do
			expect(Lots.lot(id).outline).toBe(true)
			drawn += 1
		end
		expect(#lines).toBe(4 * drawn)
		expect(drawn > 15).toBe(true)
	end)

	it("plants every banner's pole in the ground", function()
		for _, pole in named(owned, "BannerPole") do
			expect(bottom(pole) < groundUnder(owned, pole)).toBe(true)
		end
	end)

	it("hangs each hoop on its board and each board on its pole", function()
		local function near(p: any, others: { any }): number
			local best = math.huge
			for _, q in others do
				best = math.min(best, math.abs(p.cframe[3] - q.cframe[3]) - (p.size[3] + q.size[3]) / 2)
			end
			return best
		end
		local boards = named(owned, "Backboard")
		expect(#boards).toBe(2)
		for _, board in boards do
			expect(near(board, named(owned, "HoopPole")) <= 1e-3).toBe(true)
			expect(near(board, named(owned, "Rim")) <= 1e-3).toBe(true)
		end
	end)

	it("keeps the slide stair's foot landing clear of the bank", function()
		local foot = nil
		for _, landing in named(owned, "Landing", "Sites/waterslide/") do
			foot = if foot == nil or top(landing) < top(foot) then landing else foot
		end
		local _, high = groundUnder(owned, foot)
		expect(high <= top(foot) + 0.05).toBe(true)
	end)

	it("shows the whole floor of every open-air court and pavilion", function()
		for _, path in
			{
				"soccer_pitch/Pitch",
				"tennis_court/Court",
				"basketball_pavilion/Floor",
				"arts_crafts/Floor",
			}
		do
			local floors = named(owned, string.match(path, "[^/]+$"), `Sites/{path}`)
			expect(#floors).toBe(1)
			local _, high = groundUnder(owned, floors[1])
			expect(`{path} {high < top(floors[1]) + 0.05}`).toBe(`{path} true`)
		end
	end)

	it("puts a water site's buy pad on level ground clear of its for-sale sign", function()
		local art = WorldArt.PROPS.forSale
		local room = art.scale * math.sqrt(art.size.x ^ 2 + art.size.z ^ 2) / 2
		local pads = named(selling, "BuyPad")
		for _, id in { "waterfront_dock", "high_dive", "water_blob", "waterslide" } do
			local sign = Decor.forLot(id)
			local best, pad = math.huge, nil
			for _, p in pads do
				local far = math.max(math.abs(p.cframe[1] - sign.x), math.abs(p.cframe[3] - sign.z))
				if far < best then
					best, pad = far, p
				end
			end
			local dx = math.max(math.abs(pad.cframe[1] - sign.x) - pad.size[1] / 2, 0)
			local dz = math.max(math.abs(pad.cframe[3] - sign.z) - pad.size[3] / 2, 0)
			expect(math.sqrt(dx * dx + dz * dz) >= room).toBe(true)
			local low, high = groundUnder(selling, pad)
			expect(high < top(pad)).toBe(true)
			expect(bottom(pad) - low <= 0.5).toBe(true)
		end
	end)

	it("hangs the name of a floor campers walk on over their own names and its rails", function()
		local over = {
			"Greybox/welcome_bridge/Footbridge",
			"Sites/soccer_pitch/Pitch",
			"Sites/tennis_court/Court",
			"Sites/waterfront_dock/Gangway",
			"Sites/high_dive/Platform",
			"Sites/water_blob/LaunchPlatform",
			"Sites/waterslide/TopPlatform",
			"Sites/archery/ShootingLine",
			"Sites/stargazing/Deck",
		}
		for _, path in over do
			local seen = false
			for _, b in owned.billboards do
				if b.path == `Camp/{path}` then
					seen = true
					expect(b.offset[2] > WALKER + 2).toBe(true)
				end
			end
			expect(`{path} {seen}`).toBe(`{path} true`)
		end
	end)
end)
