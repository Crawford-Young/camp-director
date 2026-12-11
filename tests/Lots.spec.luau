--!strict
-- A camp starts as its fixed camp plus empty lots: every activity site, lodge and small cabin is a lot until it is
-- bought. A lot is a low outline of the building's pad and a for-sale sign standing off the trail.
local Boundary = require("../src/shared/Boundary")
local Format = require("../src/shared/Format")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Lots = require("../src/shared/Lots")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- Written from the issue, not from Lots: every purchasable thing, priced or not yet.
local PURCHASABLE = {
	"mess_hall",
	"arts_crafts",
	"snack_shack",
	"soccer_pitch",
	"basketball_pavilion",
	"tennis_court",
	"campfire_ring",
	"lodge_1",
	"lodge_2",
	"lodge_3",
	"lodge_4",
	"cabin_1",
	"cabin_2",
	"cabin_3",
	"hammocks",
	"archery",
	"cabin_4",
	"cabin_5",
	"cabin_6",
	"guitar_clearing",
	"cabin_7",
	"cabin_8",
	"stargazing",
}
local FIXED = {
	"entrance_arch",
	"parking_bay",
	"flagpole_green",
	"camp_office",
	"creek_bridge_upper",
	"welcome_bridge",
	"waterfront_dock",
	"high_dive",
	"water_blob",
	"waterslide",
	"washhouse",
	"stair_a",
	"stair_b",
	"stair_c",
	"spawn",
	"pad.cabin",
	"pad.counselor",
	"pad.rebirth",
}
local WALK_INS = { mess_hall = true, snack_shack = true }
local SIGN_CLEAR = 1 -- a sign stands at least this far past a trail's edge

local function site(id: string): Sites.Site
	for _, s in Sites.all() do
		if s.id == id then
			return s
		end
	end
	error(`no site {id}`)
end

local function walkIn(id: string): boolean
	return WALK_INS[id] == true or string.match(id, "^lodge_") ~= nil or string.match(id, "^cabin_") ~= nil
end

local function sorted(list: { string }): { string }
	local out = table.clone(list)
	table.sort(out)
	return out
end

-- How far a point stands past the nearest built trail's edge.
local function trailClearance(x: number, z: number): number
	local best = math.huge
	for _, s in Paths.BUILT do
		best = math.min(best, Paths.pointToSegment(x, z, s.a, s.b) - s.width / 2)
	end
	return best
end

local function insideSite(x: number, z: number): string?
	for _, s in Sites.all() do
		if s.w > 0 then
			local hx, hz = Sites.halves(s)
			if math.abs(x - s.x) < hx and math.abs(z - s.z) < hz then
				return s.id
			end
		end
	end
	return nil
end

describe("Lots: fixed or purchasable", function()
	it("lists exactly the activity sites, lodges and small cabins, in dataset order", function()
		expect(sorted(Lots.PURCHASABLE)).toEqual(sorted(PURCHASABLE))
		for _, id in PURCHASABLE do
			expect(`{id}: {Lots.isLot(id)}`).toBe(`{id}: true`)
		end
	end)

	it("keeps every other site fixed: office, washhouse, waterfront, bridges, stairs, spawn and pads", function()
		for _, id in FIXED do
			expect(`{id}: {Lots.isLot(id)}`).toBe(`{id}: false`)
		end
		expect(#PURCHASABLE + #FIXED).toBe(#Sites.all())
	end)

	it("refuses to describe a lot for a fixed site", function()
		expect(function()
			Lots.lot("camp_office", nil)
		end).toThrow("camp_office")
	end)
end)

describe("Lots: the outline", function()
	it("outlines a lodge's lodge pad, a cabin's small cabin pad and any other site's own footprint", function()
		for _, id in PURCHASABLE do
			local s = site(id)
			local lot = Lots.lot(id, nil)
			local w, d = s.w, s.d
			if string.match(id, "^lodge_") then
				w, d = Scale.LODGE_PAD.width, Scale.LODGE_PAD.depth
			elseif string.match(id, "^cabin_") then
				w, d = Scale.SMALL_CABIN_PAD.width, Scale.SMALL_CABIN_PAD.depth
			end
			expect(`{id} {lot.x},{lot.z},{lot.y} {lot.hx}x{lot.hz}`).toBe(`{id} {s.x},{s.z},{s.y} {w / 2}x{d / 2}`)
		end
	end)
end)

describe("Lots: the for-sale sign", function()
	it("stands off every built trail, outside every site's footprint, on dry ground inside the fence", function()
		local bad: { string } = {}
		for _, id in PURCHASABLE do
			local sign = Lots.lot(id, nil).sign
			local clear = trailClearance(sign.x, sign.z)
			local inside = insideSite(sign.x, sign.z)
			if clear < SIGN_CLEAR then
				table.insert(bad, `{id} {clear} from a trail`)
			end
			if inside then
				table.insert(bad, `{id} inside {inside}`)
			end
			if Heightmap.water(sign.x, sign.z) ~= nil or not Boundary.inside(sign.x, sign.z) then
				table.insert(bad, `{id} wet or outside the fence`)
			end
		end
		expect(bad).toEqual({})
	end)

	it("stands beside a walk-in's door approach point", function()
		local bad: { string } = {}
		local seen = 0
		for _, door in Paths.DOORS do
			if Lots.isLot(door.id) then
				seen += 1
				local sign = Lots.lot(door.id, nil).sign
				local d = math.sqrt((sign.x - door.approach.x) ^ 2 + (sign.z - door.approach.z) ^ 2)
				if d > Scale.FOOTPATH_WIDTH + 2 then
					table.insert(bad, `{door.id} {d}`)
				end
			end
		end
		expect(bad).toEqual({})
		local walkIns = 0
		for _, id in PURCHASABLE do
			if walkIn(id) then
				walkIns += 1
			end
		end
		expect(seen).toBe(walkIns)
	end)

	it("stands just outside an open-air lot's outline", function()
		local bad: { string } = {}
		for _, id in PURCHASABLE do
			if not walkIn(id) then
				local lot = Lots.lot(id, nil)
				local out = math.max(math.abs(lot.sign.x - lot.x) - lot.hx, math.abs(lot.sign.z - lot.z) - lot.hz)
				if out <= 0 or out > Scale.FOOTPATH_WIDTH then
					table.insert(bad, `{id} {out}`)
				end
			end
		end
		expect(bad).toEqual({})
	end)

	it("reads the site's name without its dataset note, and the price only where one is given", function()
		expect(Lots.lot("lodge_2", nil).text).toBe("Lodge 2\nFor sale")
		expect(Lots.lot("archery", nil).text).toBe("Archery\nFor sale")
		expect(Lots.lot("hammocks", 75).text).toBe(`Hammock Grove\nFor sale {Format.cash(75)}`)
		expect(Lots.lot("stargazing", 6000).text).toBe(`Summit Stargazing Deck\nFor sale {Format.cash(6000)}`)
	end)

	it("names a site without its dataset note", function()
		expect(Lots.name(site("mess_hall"))).toBe("Mess Hall")
		expect(Lots.name(site("cabin_3"))).toBe("Cabin 3")
		expect(Lots.name(site("snack_shack"))).toBe("Snack Shack")
	end)
end)
