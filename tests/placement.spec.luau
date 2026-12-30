--!nocheck
-- Things the camp stands on the ground, held to the ground as it is drawn: the terrain slopes straight between its
-- columns' middles, so a flat pad's edge is up to a few studs off the height it was given (Heightmap.drawn). Two whole
-- camps from tools/look's capture: season 5 with nothing bought but what a camp starts with, and one with everything.
-- Not --!strict, like whole-camp.spec: the stand-ins take any property.

local Decor = require("../src/shared/Decor")
local Economy = require("../src/shared/Economy")
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Lots = require("../src/shared/Lots")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Scene = require("../tools/look/scene")
local Sites = require("../src/shared/Sites")
local WorldArt = require("../src/shared/WorldArt")
local lune = require("@lune/roblox")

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

	it("shows the whole floor of both courts and the basketball pavilion", function()
		for _, path in
			{
				"soccer_pitch/Pitch",
				"tennis_court/Court",
				"basketball_pavilion/Floor",
			}
		do
			local floors = named(owned, string.match(path, "[^/]+$"), `Sites/{path}`)
			expect(#floors).toBe(1)
			local _, high = groundUnder(owned, floors[1])
			expect(`{path} {high < top(floors[1]) + 0.05}`).toBe(`{path} true`)
		end
	end)

	it("leaves no lamp post or trail map hanging where the ground beside it is cut back", function()
		local checked = 0
		for _, e in Decor.world() do
			for _, p in owned.parts do
				local dx, dz = p.cframe[1] - e.x, p.cframe[3] - e.z
				if string.find(p.path, "Greybox/Props/", 1, true) and p.mesh ~= nil and dx * dx + dz * dz < 0.01 then
					checked += 1
					expect(bottom(p) - groundAt(owned, e.x, e.z) <= 0.5).toBe(true)
				end
			end
		end
		expect(checked).toBe(#Decor.world())
	end)

	it("puts a water site's buy pad on level ground off its for-sale sign, the paths and other sites", function()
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
			for a = -1, 1 do
				for b = -1, 1 do
					local x, z = pad.cframe[1] + a * pad.size[1] / 2, pad.cframe[3] + b * pad.size[3] / 2
					expect(Paths.surface(x, z)).toBe(nil)
					for _, site in Sites.all() do
						local hx, hz = Sites.halves(site)
						local on = not site.water and math.abs(x - site.x) < hx and math.abs(z - site.z) < hz
						expect(`{id}'s pad on {site.id}: {on}`).toBe(`{id}'s pad on {site.id}: false`)
					end
				end
			end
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
		local clearings = { campfire_ring = false, hammocks = false, guitar_clearing = false }
		for _, b in owned.billboards do
			local id = string.match(b.path, "Sites/([^/]+)/")
			if clearings[id] ~= nil then
				clearings[id] = true
				expect(b.at[2] + b.offset[2] - groundAt(owned, b.at[1], b.at[3]) > WALKER + 2).toBe(true)
			end
		end
		for id, seen in clearings do
			expect(`{id} {seen}`).toBe(`{id} true`)
		end
	end)

	it("stands a site that is a lot again on the ground as it was, and whoever is there on top of it", function()
		-- Where people stand at the New Season: on each floor that is cut into its bank, at the buried spot nearest
		-- a stair that stays (its cut mustn't stop the lift), and on each stair whose top is under the uncut ground.
		local steps, spots, lots = {}, {}, {}
		for _, line in named(selling, "LotLine") do
			lots[string.match(line.path, "Sites/([^/]+)")] = true
		end
		for _, p in owned.parts do
			if string.find(p.path, "/Stairs%d+/") then
				table.insert(steps, p)
				if Heightmap.drawn(p.cframe[1], p.cframe[3]) > top(p) + 0.05 then
					table.insert(spots, { x = p.cframe[1], y = top(p), z = p.cframe[3], stays = true })
				end
			end
		end
		expect(#spots > 0).toBe(true)
		for _, floor in named(owned, "Floor", "Sites/") do
			local nearest, spot = math.huge, nil
			for a = 1, math.floor(floor.size[1]) - 1 do
				for b = 1, math.floor(floor.size[3]) - 1 do
					local x = floor.cframe[1] - floor.size[1] / 2 + a
					local z = floor.cframe[3] - floor.size[3] / 2 + b
					if groundAt(selling, x, z) > top(floor) + 0.25 then
						for _, step in steps do
							local away = math.sqrt((x - step.cframe[1]) ^ 2 + (z - step.cframe[3]) ^ 2)
							if away < nearest then
								nearest, spot = away, { x = x, y = top(floor), z = z }
							end
						end
					end
				end
			end
			if spot and lots[string.match(floor.path, "Sites/([^/]+)/")] then
				table.insert(spots, spot)
			end
		end
		local reborn = Scene.capture({
			season = 4, -- so the New Season starts season 5, as `selling`
			hour = 12,
			full = true,
			act = function(world, ann)
				for n, spot in spots do
					local character = world.join(`Camper{n}`, 100 + n).Character
					local root = character.HumanoidRootPart
					spot.lift = character.Humanoid.HipHeight + root.Size.Y / 2
					character:PivotTo(lune.CFrame.new(spot.x, spot.y + spot.lift, spot.z))
					spot.root = root
				end
				world.ask(ann, "rebirth")
				for _, spot in spots do
					spot.feet = spot.root.Position.Y - spot.lift
				end
			end,
		})
		local lifted = 0
		for _, spot in spots do
			expect(spot.feet).toBeCloseTo(if spot.stays then spot.y else groundAt(reborn, spot.x, spot.z), 1e-3)
			lifted += if spot.feet > spot.y + 0.2 then 1 else 0
		end
		expect(lifted > 1).toBe(true)
		expect(#named(reborn, "LotLine")).toBe(#named(selling, "LotLine"))
		local off = 0
		for column, ground in selling.terrain.ground do
			local same = math.abs(reborn.terrain.ground[column] - ground) < 1e-6
				and reborn.terrain.water[column] == selling.terrain.water[column]
				and reborn.terrain.materials[column] == selling.terrain.materials[column]
			off += if same then 0 else 1
		end
		expect(off).toBe(0)
	end)
end)

local LODGES = {}
for _, site in Sites.all() do
	if Sites.shellKind(site.id) == "lodge" then
		table.insert(LODGES, site)
	end
end

-- The full camp with all four lodges rebuilt at one level, as a purchase rebuilds them.
local function lodgesAt(level: number): any
	return Scene.capture({
		season = 5,
		hour = 12,
		full = true,
		act = function(world)
			local builder = world.module("CampBuilder")
			for _, site in LODGES do
				local old = assert(world.workspace:FindFirstChild(site.id, true), `no {site.id} built`)
				local folder = old.Parent
				old:Destroy()
				builder.site(site.id, folder, Economy.DEFAULT.lodgeBeds[level])
			end
		end,
	})
end

-- A drawn part as the box round it, turned and tilted as it is.
local function span(p: any): any
	local c = p.cframe
	local half = {}
	for axis = 1, 3 do
		local reach = 0
		for side = 1, 3 do
			reach += math.abs(c[3 * axis + side]) * p.size[side] / 2
		end
		half[axis] = reach
	end
	return {
		name = string.match(p.path, "[^/]+$"),
		x0 = c[1] - half[1],
		x1 = c[1] + half[1],
		y0 = c[2] - half[2],
		y1 = c[2] + half[2],
		z0 = c[3] - half[3],
		z1 = c[3] + half[3],
	}
end

local function meet(a: any, b: any, by: number): boolean
	return a.x0 < b.x1 + by
		and a.x1 > b.x0 - by
		and a.y0 < b.y1 + by
		and a.y1 > b.y0 - by
		and a.z0 < b.z1 + by
		and a.z1 > b.z0 - by
end

local function isRoof(s: any): boolean
	return string.find(s.name, "Roof", 1, true) ~= nil
end

describe("a lodge at each of its levels on each of its four sites", function()
	for level, beds in Economy.DEFAULT.lodgeBeds do
		local camp = lodgesAt(level)
		local shell = Scale.lodgeShell(beds)
		local built = {}
		for _, site in LODGES do
			local list = {}
			for _, p in camp.parts do
				if string.find(p.path, `Sites/{site.id}/`, 1, true) and p.transparency < 1 then
					table.insert(list, span(p))
				end
			end
			local floor = nil
			for _, s in list do
				floor = if s.name == "Floor" then s else floor
			end
			built[site.id] = { parts = list, floor = assert(floor, `no floor in {site.id}`) }
		end

		it(`is level {level}'s size on every site`, function()
			expect(#LODGES).toBe(4)
			for _, site in LODGES do
				local b = built[site.id]
				expect(b.floor.z1 - b.floor.z0).toBeCloseTo(shell.depth + 2, 1e-3)
				local ridge = Greybox.lodge(shell, {}).ridge
				local high = 0
				for _, s in b.parts do
					high = if isRoof(s) then math.max(high, s.y1) else high
				end
				expect(high - b.floor.y1).toBeCloseTo(ridge, 0.5)
			end
		end)

		it(`has nothing of level {level} floating or buried`, function()
			for _, site in LODGES do
				local b = built[site.id]
				local stood, waiting = {}, {}
				for _, s in b.parts do
					local low = groundAt(camp, (s.x0 + s.x1) / 2, (s.z0 + s.z1) / 2)
					table.insert(if s.y0 <= low + 0.5 then stood else waiting, s)
				end
				local i = 1
				while i <= #stood do
					for k = #waiting, 1, -1 do
						if meet(stood[i], waiting[k], 0.06) then
							table.insert(stood, table.remove(waiting, k))
						end
					end
					i += 1
				end
				expect(`{site.id}: {if waiting[1] then waiting[1].name else "all held"}`).toBe(`{site.id}: all held`)
				for _, s in b.parts do
					if s.name == "Floor" or s.name == "PorchDeck" or s.name == "Lantern" then
						local ground = groundAt(camp, (s.x0 + s.x1) / 2, (s.z0 + s.z1) / 2)
						expect(s.y1 > ground - 0.05).toBe(true)
					end
				end
			end
		end)

		it(`paints every piece of level {level}'s front wall as its back wall`, function()
			local id = LODGES[1].id
			local wood = {}
			local checked = 0
			for _, p in camp.parts do
				local name = string.match(p.path, "[^/]+$")
				if string.find(p.path, `Sites/{id}/`, 1, true) then
					wood = if name == "WallBack" then p.color else wood
				end
			end
			for _, p in camp.parts do
				local name = string.match(p.path, "[^/]+$")
				if string.find(p.path, `Sites/{id}/`, 1, true) and string.sub(name, 1, 6) == "Lintel" then
					checked += 1
					expect(p.color).toEqual(wood)
				end
			end
			expect(checked > 0).toBe(true)
		end)

		it(`keeps level {level}'s doorway, upgrade pad, trails and props clear`, function()
			for _, site in LODGES do
				local b = built[site.id]
				local floor = b.floor.y1
				-- every lodge faces the same way (yaw pi): its front is +Z in the world, its own +X the world's -X
				local face = site.z + Scale.BUILDINGS.lodge.depth / 2 + Scale.WALL
				local half = Scale.DOOR_DOUBLE.width / 2 - 0.05
				local door = {
					x0 = site.x - half,
					x1 = site.x + half,
					y0 = floor + 0.05,
					y1 = floor + Scale.DOOR_DOUBLE.height - 0.05,
					z0 = face - 3,
					z1 = face + 10,
				}
				local pad = {
					x0 = site.x - 14,
					x1 = site.x - 8,
					y0 = floor,
					y1 = floor + 8,
					z0 = site.z + 15,
					z1 = site.z + 21,
				}
				for _, s in b.parts do
					expect(`{s.name} in the door: {meet(s, door, 0)}`).toBe(`{s.name} in the door: false`)
					if level < 4 then
						expect(`{s.name} on the pad: {meet(s, pad, -0.01)}`).toBe(`{s.name} on the pad: false`)
					end
					-- what a walker would meet: not the roofs overhead nor what lies under the floor
					if not isRoof(s) and s.y0 < floor + 8 and s.y1 > floor + 0.05 then
						for _, x in { s.x0, (s.x0 + s.x1) / 2, s.x1 } do
							for _, z in { s.z0, (s.z0 + s.z1) / 2, s.z1 } do
								if Paths.surface(x, z) then
									error(
										`{site.id}: {s.name} over the trail at {x - site.x}, {z - site.z}, y {s.y0 - floor}`
									)
								end
							end
						end
						for _, e in Decor.world() do
							local under = e.x > s.x0 - 0.5
								and e.x < s.x1 + 0.5
								and e.z > s.z0 - 0.5
								and e.z < s.z1 + 0.5
							expect(`{s.name} on a prop: {under}`).toBe(`{s.name} on a prop: false`)
						end
					end
				end
			end
		end)

		it(`keeps level {level} off its neighbours and no more than 10 lights a lodge`, function()
			for _, site in LODGES do
				local lit = 0
				for _, thing in camp.world.workspace:FindFirstChild(site.id, true):GetDescendants() do
					lit += if thing.ClassName == "PointLight" then 1 else 0
				end
				expect(lit).toBe(#Greybox.lodge(shell, {}).lamps + #shell.lanterns)
				expect(lit <= 10).toBe(true)
				for _, other in LODGES do
					if other.id ~= site.id then
						for _, s in built[site.id].parts do
							for _, t in built[other.id].parts do
								if not isRoof(s) and meet(s, t, -0.01) then
									error(`{site.id}'s {s.name} is in {other.id}'s {t.name}`)
								end
							end
						end
					end
				end
			end
		end)
	end
end)
