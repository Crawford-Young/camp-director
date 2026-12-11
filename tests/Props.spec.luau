--!strict
local Harness = require("./harness")
local Paths = require("../src/shared/Paths")
local Props = require("../src/shared/Props")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function site(id: string): Sites.Site
	for _, s in Sites.all() do
		if s.id == id then
			return s
		end
	end
	error(`no site {id}`)
end

-- Distance from (px, pz) to the axis-aligned rectangle of half sizes hx, hz centred on (cx, cz); 0 inside it.
local function toRect(px: number, pz: number, cx: number, cz: number, hx: number, hz: number): number
	local dx = math.max(math.abs(px - cx) - hx, 0)
	local dz = math.max(math.abs(pz - cz) - hz, 0)
	return math.sqrt(dx * dx + dz * dz)
end

local function count(id: string, name: string): number
	local n = 0
	for _, p in Props.all() do
		if p.site == id and p.name == name then
			n += 1
		end
	end
	return n
end

describe("Props.all", function()
	it("lists the solid props CampBuilder stands on each site", function()
		expect(count("campfire_ring", "Log")).toBe(6)
		expect(count("guitar_clearing", "Stump")).toBe(6)
		expect(count("hammocks", "HammockPost")).toBe(6)
		expect(count("tennis_court", "Net")).toBe(1)
		expect(count("soccer_pitch", "GoalPost")).toBe(4)
		expect(count("basketball_pavilion", "HoopPole")).toBe(2)
		expect(count("basketball_pavilion", "Post") >= 4).toBe(true)
		expect(count("arts_crafts", "Post") >= 4).toBe(true)
	end)

	it("bounds each prop inside its own site's pad", function()
		for _, p in Props.all() do
			local s = site(p.site)
			local hx, hz = Sites.halves(s)
			local px, pz = Props.halves(p)
			if math.abs(p.x - s.x) + px > hx + 1e-6 or math.abs(p.z - s.z) + pz > hz + 1e-6 then
				error(`{p.site}'s {p.name} at ({p.x}, {p.z}) stands outside its pad`)
			end
		end
	end)

	-- Every built strip at its full width, sampled every quarter stud along its centreline.
	it("keeps every solid prop off every built strip", function()
		for _, p in Props.all() do
			local hx, hz = Props.halves(p)
			for i, s in Paths.BUILT do
				local len = math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
				local n = math.max(1, math.ceil(len * 4))
				for k = 0, n do
					local x, z = s.a.x + (s.b.x - s.a.x) * k / n, s.a.z + (s.b.z - s.a.z) * k / n
					if toRect(x, z, p.x, p.z, hx, hz) < s.width / 2 then
						error(`{p.site}'s {p.name} at ({p.x}, {p.z}) stands on built segment {i} ({s.kind})`)
					end
				end
			end
		end
	end)
end)

describe("Props.halves", function()
	it("bounds a box turned by its yaw", function()
		local hx, hz = Props.halves({ site = "x", name = "Log", x = 0, z = 0, sx = 4, sz = 2, yaw = math.pi / 2 })
		expect(hx).toBeCloseTo(1, 1e-9)
		expect(hz).toBeCloseTo(2, 1e-9)
	end)
end)
