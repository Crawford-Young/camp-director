--!strict
-- A lodge going up levels round whoever is in it, many random crowds at once: nobody comes out sharing a spot, or
-- standing in a wall or a piece of furniture.
local Harness = require("./harness")
local Economy = require("../src/shared/Economy")
local Furniture = require("../src/shared/Furniture")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Spots = require("../src/shared/Spots")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local ROUNDS = 400
-- A body is 2 studs wide: centres nearer than that overlap, and share a spot.
local BODY = 1
local SHARED = 2 * BODY
local EPS = 1e-6

local BEDS = Economy.DEFAULT.lodgeBeds
local LODGES = { "lodge_1", "lodge_2", "lodge_3", "lodge_4" }

local byId: { [string]: Sites.Site } = {}
for _, s in Sites.all() do
	byId[s.id] = s
end

local function world(site: Sites.Site, lx: number, lz: number): (number, number)
	local c, s = math.cos(site.yaw or 0), math.sin(site.yaw or 0)
	return site.x + lx * c + lz * s, site.z - lx * s + lz * c
end

local function local_(site: Sites.Site, x: number, z: number): (number, number)
	local c, s = math.cos(site.yaw or 0), math.sin(site.yaw or 0)
	local dx, dz = x - site.x, z - site.z
	return dx * c - dz * s, dx * s + dz * c
end

local function dist(a: { x: number, z: number }, b: { x: number, z: number }): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Whether a body standing at `p` (its root `y` up) is into a wall or a piece of furniture of lodge `id` with `beds`
-- beds. The front wall is the same at every level, so a rebuild traps nobody in it.
local function stuck(id: string, beds: number, floor: number, p: Spots.Position): boolean
	local lx, lz = local_(byId[id], p.x, p.z)
	local level = Scale.lodgeShell(beds)
	local side, front = Scale.BUILDINGS.lodge.width / 2, -Scale.BUILDINGS.lodge.depth / 2
	local back = front + level.depth
	local outer = Scale.WALL + BODY - EPS
	if not (math.abs(lx) < side + outer and lz > front and lz < back + outer and p.y < floor + level.ceiling) then
		return false
	end
	if math.abs(lx) > side - BODY + EPS or lz > back - BODY + EPS then
		return true
	end
	for _, f in Furniture.forSite(id, beds) do
		local dx = math.max(math.abs(lx - f.cx) - f.sx / 2, 0)
		local dz = math.max(math.abs(lz - f.cz) - f.sz / 2, 0)
		if math.sqrt(dx * dx + dz * dz) < BODY - EPS then
			return true
		end
	end
	return false
end

-- One upgrade with a random crowd; returns what went wrong.
local function round(seed: number): { string }
	math.randomseed(seed)
	local id = LODGES[math.random(#LODGES)]
	local site = byId[id]
	local low = math.random(#BEDS - 1)
	local before, after = BEDS[low], BEDS[math.random(low + 1, #BEDS)]
	local first = Spots.bunks(id, before)[1].stand
	local floor = first.y :: number
	local wrong: { string } = {}

	-- Campers, by bed: those there before hold their old bunk (asleep, walking to it or just up), new ones take free
	-- beds of the new level. Each ends up standing on its bunk's stand.
	local campers: { Spots.Spot } = {}
	local taken: { [number]: boolean } = {}
	for i, bunk in Spots.bunks(id, before) do
		if math.random() < 0.7 then
			taken[i] = true
			table.insert(campers, bunk.stand)
		end
	end
	for i, bunk in Spots.bunks(id, after) do
		if not taken[i] and math.random() < 0.7 then
			table.insert(campers, bunk.stand)
		end
	end

	-- Players anywhere in and round the lodge, some at an earlier one's depth, its mirror or its very point.
	local players: { Spots.Position } = {}
	local spots: { { number } } = {}
	local side, front = Scale.BUILDINGS.lodge.width / 2, -Scale.BUILDINGS.lodge.depth / 2
	local back = front + Scale.lodgeShell(after).depth
	local function between(a: number, b: number): number
		return a + (b - a) * math.random()
	end
	for n = 1, math.random(1, 8) do
		local lx, lz = between(-side - 3, side + 3), between(front - 3, back + 3)
		if math.random() < 0.3 then
			lx = (side + between(-0.5, 1)) * (if math.random() < 0.5 then -1 else 1)
		end
		if n > 1 and math.random() < 0.4 then
			local other = spots[math.random(n - 1)]
			local how = math.random(3)
			lx = if how == 1 then other[1] elseif how == 2 then -other[1] else lx
			lz = other[2]
		end
		spots[n] = { lx, lz }
		local x, z = world(site, lx, lz)
		local y = floor + (if math.random() < 0.1 then 30 else 3)
		players[n] = { x = x, y = y, z = z }
	end

	local moves = Spots.makeRoom(id, after, players)
	local ends: { Spots.Position } = {}
	for i, p in players do
		local to = moves[i]
		ends[i] = if to then { x = to.x, y = p.y, z = to.z } else p
		if (to ~= nil) ~= stuck(id, after, floor, p) then
			table.insert(wrong, if to then "a free player was moved" else "a stuck player was left")
		end
		if stuck(id, after, floor, ends[i]) then
			table.insert(wrong, "a player stands in a wall or furniture")
		end
	end

	for i, a in campers do
		if stuck(id, after, floor, { x = a.x, y = floor + 3, z = a.z }) then
			table.insert(wrong, "a camper stands in a wall or furniture")
		end
		for j = 1, i - 1 do
			if dist(a, campers[j]) < SHARED - EPS then
				table.insert(wrong, "two campers share a spot")
			end
		end
	end
	for i in moves do
		for j, other in ends do
			if i ~= j and dist(ends[i], other) < SHARED - EPS then
				table.insert(wrong, "a moved player shares a player's spot")
			end
		end
		for _, camper in campers do
			if dist(ends[i], camper) < SHARED - EPS then
				table.insert(wrong, "a moved player shares a camper's spot")
			end
		end
	end
	return wrong
end

describe("a lodge rebuilt round a random crowd", function()
	it("leaves nobody sharing a spot or standing in anything", function()
		-- The first failing seed and the number of failing rounds, by what went wrong.
		local first: { [string]: number } = {}
		local count: { [string]: number } = {}
		for seed = 1, ROUNDS do
			local seen: { [string]: boolean } = {}
			for _, what in round(seed) do
				if not seen[what] then
					seen[what] = true
					first[what] = first[what] or seed
					count[what] = (count[what] or 0) + 1
				end
			end
		end
		local report: { string } = {}
		for what, seed in first do
			table.insert(report, `{what}: seed {seed}, {count[what]} of {ROUNDS} rounds`)
		end
		table.sort(report)
		expect(table.concat(report, "; ")).toBe("")
	end)
end)
