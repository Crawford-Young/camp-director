--!nocheck
-- Ground cut away for a building and put back once it is gone (TerrainBuilder.refill), on a few cuts laid out by hand:
-- tests/placement.spec.luau does it once to the whole camp. What the server writes to the terrain is read out as drawn
-- (tools/look/terrain). Not --!strict: the stand-ins take any property.

local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Roblox = require("./roblox")
local Terrain = require("../tools/look/terrain")
local lune = require("@lune/roblox")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local SIZE = lune.Vector3.new(10, 40, 10) -- a building's cut, from DEEP studs under the ground
local DEEP = 4
-- A row of buildings, west to east over the green: each cut's reach meets the next one's and no other's.
local ROW = { -48, -32, -16, 0, 16, 32 }
local WEST, EAST = ROW[1], ROW[#ROW]

-- A valley with a building's cut at each of `standing` (x, on the z = 0 line).
local function valley(standing: { number }): any
	local world = Roblox.new(1)
	world.drawing = { writes = {}, fills = {}, colours = {}, welds = {} }
	local builder = world.module("TerrainBuilder")
	local building = coroutine.create(builder.build)
	assert(coroutine.resume(building))
	while coroutine.status(building) ~= "dead" do
		world.step(1 / 60)
	end
	assert(#world.errors == 0, world.errors[1])

	local at = { drawing = world.drawing, refill = builder.refill }
	local owners = {}
	function at.put(x: number)
		owners[x] = world.create("Folder", `Building at {x}`, world.workspace)
		local middle = Heightmap.height(x, 0) - DEEP + SIZE.Y / 2
		builder.clear(owners[x], lune.CFrame.new(x, middle, 0), SIZE)
	end
	function at.take(x: number)
		owners[x]:Destroy()
	end
	for _, x in standing do
		at.put(x)
	end
	return at
end

local function without(gone: number): { number }
	local left = table.clone(ROW)
	table.remove(left, table.find(left, gone))
	return left
end

-- How many columns are drawn differently (Terrain.columns).
local function apart(one: any, other: any): number
	local n = 0
	for at in one.ground do
		if
			one.ground[at] ~= other.ground[at]
			or one.water[at] ~= other.water[at]
			or one.materials[at] ~= other.materials[at]
		then
			n += 1
		end
	end
	return n
end

local function onGround(x: number): any
	return lune.Vector3.new(x, Heightmap.height(x, 0), 0)
end

describe("putting the ground back", function()
	local noWest = Terrain.columns(valley(without(WEST)).drawing)
	local noEast = Terrain.columns(valley(without(EAST)).drawing)

	it("reads a cut as a change to the ground", function()
		expect(apart(noWest, noEast) > 0).toBe(true)
	end)
	-- From either end, so no order the owners come up in can follow the whole row in one pass.
	it("spreads from neighbour to neighbour, making every cut in the row again", function()
		for gone, never in { [WEST] = noWest, [EAST] = noEast } do
			local camp = valley(ROW)
			camp.take(gone)
			local cuts = #camp.drawing.fills
			camp.refill()
			expect(#camp.drawing.fills - cuts).toBe(#ROW - 1)
			expect(apart(Terrain.columns(camp.drawing), never)).toBe(0)
		end
	end)
	it("does it again a season later, for what went since and nothing else", function()
		local camp = valley(ROW)
		camp.take(WEST)
		expect(camp.refill()(onGround(WEST))).toBe(true)

		-- Nothing has gone since: nothing to write.
		local writes, cuts = #camp.drawing.writes, #camp.drawing.fills
		expect(camp.refill()(onGround(WEST))).toBe(false)
		expect(#camp.drawing.writes).toBe(writes)
		expect(#camp.drawing.fills).toBe(cuts)

		-- Built again, and another one gone.
		camp.put(WEST)
		camp.take(EAST)
		local back = camp.refill()
		expect(back(onGround(EAST))).toBe(true)
		expect(back(onGround(WEST))).toBe(false)
		expect(apart(Terrain.columns(camp.drawing), noEast)).toBe(0)
	end)
end)
