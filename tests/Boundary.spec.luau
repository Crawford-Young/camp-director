--!strict
-- The boundary is the dataset's boundary_fence, embedded as a literal (CI has no docs folder, so no JSON read).
local Boundary = require("../src/shared/Boundary")
local Harness = require("./harness")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

type Point = { x: number, z: number }

-- boundary_fence from valley_sites.json, the duplicated closing point dropped.
local FENCE: { { number } } = {
	{ -218, 175 },
	{ -218, -185 },
	{ -145, -278 },
	{ 0, -312 },
	{ 145, -288 },
	{ 202, -210 },
	{ 202, 145 },
	{ 140, 212 },
	{ 38, 224 },
	{ 16, 224 },
	{ -16, 224 },
	{ -42, 220 },
	{ -145, 200 },
}

-- sites[] centres: id, x, z. The dataset puts only the entrance arch outside its own fence.
local SITES: { { any } } = {
	{ "entrance_arch", 0, 235 },
	{ "parking_bay", 42, 212 },
	{ "welcome_bridge", -26.5, 112.5 },
	{ "flagpole_green", 0, 150 },
	{ "camp_office", 44, 142 },
	{ "mess_hall", 7, 74.5 },
	{ "arts_crafts", 54, 88 },
	{ "snack_shack", -40, 98 },
	{ "soccer_pitch", -168, 118 },
	{ "basketball_pavilion", -82, 118 },
	{ "tennis_court", -142, 45 },
	{ "campfire_ring", -38, 2 },
	{ "waterfront_dock", -75.5, -55 },
	{ "high_dive", -172, -61.25 },
	{ "water_blob", -131.5, -53 },
	{ "waterslide", -124, -129 },
	{ "lodge_1", 66, 42 },
	{ "lodge_2", 112, 32 },
	{ "washhouse", 82, 2 },
	{ "lodge_3", 66, -32 },
	{ "lodge_4", 112, -40 },
	{ "stair_a", 132, 12 },
	{ "cabin_1", 156, 40 },
	{ "cabin_2", 168, 8 },
	{ "cabin_3", 158, -24 },
	{ "hammocks", 142, 68 },
	{ "archery", 88, -105 },
	{ "creek_bridge_upper", -26.5, 97 },
	{ "stair_b", 54, -148 },
	{ "cabin_4", 86, -162 },
	{ "cabin_5", 118, -172 },
	{ "cabin_6", 94, -196 },
	{ "guitar_clearing", 52, -182 },
	{ "stair_c", 92, -220 },
	{ "cabin_7", 116, -236 },
	{ "cabin_8", 82, -252 },
	{ "stargazing", 18, -282 },
}

local CAR_QUEUE: { { number } } = { { 5, 250 }, { 5, 272 }, { 5, 294 }, { 5, 316 }, { 5, 338 } }

local function cross(o: Point, a: Point, b: Point): number
	return (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x)
end

local function segmentsCross(a: Point, b: Point, c: Point, d: Point): boolean
	local d1, d2, d3, d4 = cross(c, d, a), cross(c, d, b), cross(a, b, c), cross(a, b, d)
	return ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0))
end

describe("Boundary.POLYGON", function()
	it("is the dataset's boundary_fence, point for point, without the duplicated closing point", function()
		local poly = Boundary.POLYGON
		expect(#poly).toBe(#FENCE)
		for i, p in FENCE do
			expect(poly[i].x).toBe(p[1])
			expect(poly[i].z).toBe(p[2])
		end
		local first, last = poly[1], poly[#poly]
		expect(first.x ~= last.x or first.z ~= last.z).toBe(true)
	end)

	it("is simple: no two non-adjacent edges cross", function()
		local poly = Boundary.POLYGON
		local n = #poly
		for i = 1, n do
			local a, b = poly[i], poly[i % n + 1]
			for j = i + 2, n do
				if not (i == 1 and j == n) then
					local c, d = poly[j], poly[j % n + 1]
					if segmentsCross(a, b, c, d) then
						error(`edges {i} and {j} cross`)
					end
				end
			end
		end
	end)
end)

describe("Boundary.inside", function()
	it("is even-odd on a probe: far outside points are out", function()
		expect(Boundary.inside(1e6, 0)).toBe(false)
		expect(Boundary.inside(0, -1e6)).toBe(false)
		expect(Boundary.inside(-1e6, 1e6)).toBe(false)
	end)

	it("contains the valley centre and excludes the walls at x = +-250", function()
		expect(Boundary.inside(0, 0)).toBe(true)
		expect(Boundary.inside(250, 0)).toBe(false)
		expect(Boundary.inside(-250, 0)).toBe(false)
	end)

	it("puts the county road beyond z 230 outside", function()
		for z = 232, 360, 8 do
			expect(Boundary.inside(0, z)).toBe(false)
			expect(Boundary.inside(-8, z)).toBe(false)
			expect(Boundary.inside(8, z)).toBe(false)
		end
	end)

	it("puts the car queue outside, on the county road", function()
		for _, slot in CAR_QUEUE do
			expect(Boundary.inside(slot[1], slot[2])).toBe(false)
		end
	end)

	it("agrees with the dataset fence on a sample grid away from its edges", function()
		-- independent even-odd over the literal fence
		local function reference(x: number, z: number): boolean
			local inside = false
			local j = #FENCE
			for i = 1, #FENCE do
				local a, b = FENCE[i], FENCE[j]
				if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
					inside = not inside
				end
				j = i
			end
			return inside
		end
		for x = -258, 258, 12 do
			for z = -358, 358, 12 do
				expect(Boundary.inside(x, z)).toBe(reference(x, z))
			end
		end
	end)

	it("contains every dataset site centre except the entrance arch, which the dataset puts outside", function()
		for _, s in SITES do
			local inside = Boundary.inside(s[2], s[3])
			if s[1] == "entrance_arch" then
				expect(inside).toBe(false)
			elseif not inside then
				error(`{s[1]} at ({s[2]}, {s[3]}) is outside the boundary`)
			end
		end
	end)
end)
