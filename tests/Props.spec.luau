--!strict
local Harness = require("./harness")
local Paths = require("../src/shared/Paths")
local Props = require("../src/shared/Props")
local Scale = require("../src/shared/Scale")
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
		expect(count("campfire_ring", "Log") > 0).toBe(true)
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

-- The campfire ring's log benches: world corners of a prop turned by its yaw (local X -> (cos, -sin), Z -> (sin, cos)).
local function corners(p: Props.Prop): { { number } }
	local c, s = math.cos(p.yaw), math.sin(p.yaw)
	local out = {}
	for _, u in { -1, 1 } do
		for _, v in { -1, 1 } do
			local lx, lz = u * p.sx / 2, v * p.sz / 2
			table.insert(out, { p.x + lx * c + lz * s, p.z - lx * s + lz * c })
		end
	end
	return out
end

-- Whether two turned boxes overlap by more than a hair (separating axes).
local function overlap(p: Props.Prop, q: Props.Prop): boolean
	local cp, cq = corners(p), corners(q)
	for _, r in { p, q } do
		for _, axis in { { math.cos(r.yaw), -math.sin(r.yaw) }, { math.sin(r.yaw), math.cos(r.yaw) } } do
			local function range(list: { { number } }): (number, number)
				local lo, hi = math.huge, -math.huge
				for _, k in list do
					local d = k[1] * axis[1] + k[2] * axis[2]
					lo, hi = math.min(lo, d), math.max(hi, d)
				end
				return lo, hi
			end
			local plo, phi = range(cp)
			local qlo, qhi = range(cq)
			if phi <= qlo + 1e-6 or qhi <= plo + 1e-6 then
				return false
			end
		end
	end
	return true
end

describe("Props: the campfire ring seats the whole camp", function()
	local ring = site("campfire_ring")
	local logs = Props.at("campfire_ring")
	-- Nearest and farthest distance from the fire to a tangential log (its long side faces the fire).
	local function near(p: Props.Prop): number
		return math.sqrt((p.x - ring.x) ^ 2 + (p.z - ring.z) ^ 2) - p.sz / 2
	end
	local function far(p: Props.Prop): number
		local best = 0
		for _, k in corners(p) do
			best = math.max(best, math.sqrt((k[1] - ring.x) ^ 2 + (k[2] - ring.z) ^ 2))
		end
		return best
	end

	it("seats Scale.CAPACITY.campfire on log benches 1.5 deep at 3 studs a seat", function()
		local seats = 0
		for _, p in logs do
			expect(p.name).toBe("Log")
			expect(p.sz).toBe(Scale.BENCH_DEPTH)
			seats += math.floor(p.sx / Scale.SEAT_WIDTH + 1e-9)
		end
		expect(seats >= Scale.CAPACITY.campfire).toBe(true)
	end)

	it("turns every log's long side to the fire", function()
		for _, p in logs do
			local rx, rz = p.x - ring.x, p.z - ring.z
			local len = math.sqrt(rx * rx + rz * rz)
			expect(math.abs((rx * math.cos(p.yaw) - rz * math.sin(p.yaw)) / len) < 1e-6).toBe(true)
		end
	end)

	it("keeps a clear circle 10 across round the fire and 4 walk-in gaps 6 wide", function()
		for _, p in logs do
			for _, k in corners(p) do
				local dx, dz = k[1] - ring.x, k[2] - ring.z
				if math.sqrt(dx * dx + dz * dz) < 5 - 1e-6 then
					error(`a log corner at ({k[1]}, {k[2]}) stands in the clear circle`)
				end
				if math.abs(dx) < 3 - 1e-6 or math.abs(dz) < 3 - 1e-6 then
					error(`a log corner at ({k[1]}, {k[2]}) stands in a walk-in gap`)
				end
			end
			-- All four corners in one quadrant: no log spans a gap.
			local c = corners(p)
			for _, k in c do
				expect(math.sign(k[1] - ring.x)).toBe(math.sign(c[1][1] - ring.x))
				expect(math.sign(k[2] - ring.z)).toBe(math.sign(c[1][2] - ring.z))
			end
		end
	end)

	it("sets the logs in concentric rows a row aisle apart, no two touching", function()
		for i, p in logs do
			for j = i + 1, #logs do
				local q = logs[j]
				if overlap(p, q) then
					error(`campfire logs at ({p.x}, {p.z}) and ({q.x}, {q.z}) overlap`)
				end
				local inner, outer = p, q
				if near(q) < near(p) then
					inner, outer = q, p
				end
				if near(outer) - near(inner) > 1 and near(outer) - far(inner) < Scale.ROW_AISLE - 1e-6 then
					error(`campfire rows at {near(inner)} and {near(outer)} are under a row aisle apart`)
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
