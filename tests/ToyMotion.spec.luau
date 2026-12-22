--!strict
-- Each water toy's one motion: from the toy's launch point, along a jump arc or down the chute, into deep water.
-- Every expectation is read from Waterfront and Heightmap, so a reshaped valley keeps these honest.
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local ToyMotion = require("../src/shared/ToyMotion")
local Waterfront = require("../src/shared/Waterfront")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = ToyMotion.DEFAULT
local W = Heightmap.LAKE_WATER_Y
local DT = 1 / 240
local EPS = 1e-6
local SITES = { waterfront_dock = 1, high_dive = 3, water_blob = 1, waterslide = 1 }

local function all(): { ToyMotion.Motion }
	local out: { ToyMotion.Motion } = {}
	for _, motions in ToyMotion.BY_SITE do
		for _, m in motions do
			table.insert(out, m)
		end
	end
	return out
end

local function entry(name: string): Waterfront.Entry
	for _, e in Waterfront.ENTRIES do
		if e.name == name then
			return e
		end
	end
	error(`no entry {name}`)
end

local function named(name: string): { Waterfront.Part }
	local out = {}
	for _, p in Waterfront.PARTS do
		if p.name == name then
			table.insert(out, p)
		end
	end
	return out
end

local function at(m: ToyMotion.Motion, t: number): Waterfront.Point3
	return ToyMotion.position(config, m, t)
end

local function dist(a: Waterfront.Point3, b: Waterfront.Point3): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function samples(m: ToyMotion.Motion): { Waterfront.Point3 }
	local d = ToyMotion.duration(config, m)
	local out = {}
	for i = 0, math.ceil(d / DT) do
		table.insert(out, at(m, math.min(i * DT, d)))
	end
	return out
end

local function apex(m: ToyMotion.Motion): number
	local best = -math.huge
	for _, p in samples(m) do
		best = math.max(best, p.y)
	end
	return best
end

local function slideTime(): number
	local pts = Waterfront.CHUTE.points
	local len = 0
	for i = 2, #pts do
		len += dist(pts[i - 1], pts[i])
	end
	return len / config.slideSpeed
end

local function startsAt(m: ToyMotion.Motion, x: number, y: number, z: number)
	local p = at(m, 0)
	expect(p.x).toBeCloseTo(x)
	expect(p.y).toBeCloseTo(y)
	expect(p.z).toBeCloseTo(z)
end

describe("ToyMotion by site", function()
	it("gives the dock, blob and slide one motion each and the high dive one a board", function()
		local sites = 0
		for id, motions in ToyMotion.BY_SITE do
			sites += 1
			expect(`{id} {#motions}`).toBe(`{id} {(SITES :: any)[id]}`)
		end
		expect(sites).toBe(4)
	end)

	it("gives every ENTRIES row exactly one motion", function()
		local count: { [string]: number } = {}
		for _, m in all() do
			count[m.name] = (count[m.name] or 0) + 1
		end
		for _, e in Waterfront.ENTRIES do
			expect(`{e.name} {count[e.name]}`).toBe(`{e.name} 1`)
		end
		expect(#all()).toBe(#Waterfront.ENTRIES)
	end)
end)

describe("ToyMotion starts on the toy", function()
	it("starts the low dive on the outer end of its board", function()
		local b = named("LowDive")[1]
		startsAt(ToyMotion.BY_SITE.waterfront_dock[1], b.cx + b.sx / 2, b.cy + b.sy / 2, b.cz)
	end)

	it("starts each high dive on the outer end of its own board, lowest first", function()
		local boards = named("Board")
		table.sort(boards, function(a, b)
			return a.cy < b.cy
		end)
		for k, b in boards do
			local m = ToyMotion.BY_SITE.high_dive[k]
			expect(m.name).toBe(`high dive {k}`)
			startsAt(m, b.cx + b.sx / 2, b.cy + b.sy / 2, b.cz)
		end
	end)

	it("starts the blob launch on top of the blob's south end", function()
		local b = named("Blob")[1]
		startsAt(ToyMotion.BY_SITE.water_blob[1], b.cx, b.cy + b.sy / 2, b.cz - b.sz / 2)
	end)

	it("starts the slide at the top of the chute", function()
		local p = Waterfront.CHUTE.points[1]
		startsAt(ToyMotion.BY_SITE.waterslide[1], p.x, p.y, p.z)
	end)
end)

describe("ToyMotion path", function()
	it("never jumps: each step is within the top speed", function()
		-- The fastest thing here: the highest dive's fall, plus the slide's speed for the sideways part.
		local top = math.sqrt(2 * config.gravity * (30 + config.diveRise + config.dip)) + config.slideSpeed
		for _, m in all() do
			local pts = samples(m)
			for i = 2, #pts do
				if dist(pts[i - 1], pts[i]) > top * DT then
					error(`{m.name} jumps {dist(pts[i - 1], pts[i])} at step {i}`)
				end
			end
		end
	end)

	it("ends at its entry, just under the surface, in water deep enough", function()
		expect(config.minDepth >= 8).toBe(true)
		expect(config.dip > 0 and config.dip <= 3).toBe(true)
		for _, m in all() do
			local e = entry(m.name)
			local p = at(m, ToyMotion.duration(config, m))
			expect(p.x).toBeCloseTo(e.x)
			expect(p.z).toBeCloseTo(e.z)
			local surface = Heightmap.water(p.x, p.z)
			assert(surface, `{m.name} ends on dry land`)
			expect(p.y).toBeCloseTo(surface - config.dip)
			expect(surface - Heightmap.height(p.x, p.z) >= config.minDepth).toBe(true)
		end
	end)

	it("never passes through a solid waterfront part or the ground", function()
		for _, m in all() do
			for _, p in samples(m) do
				if p.y < Heightmap.height(p.x, p.z) - EPS then
					error(`{m.name} is under the ground at ({p.x}, {p.y}, {p.z})`)
				end
				for _, q in Waterfront.PARTS do
					if
						q.solid
						and math.abs(p.x - q.cx) < q.sx / 2 - EPS
						and math.abs(p.y - q.cy) < q.sy / 2 - EPS
						and math.abs(p.z - q.cz) < q.sz / 2 - EPS
					then
						error(`{m.name} passes through {q.piece} {q.name} at ({p.x}, {p.y}, {p.z})`)
					end
				end
			end
		end
	end)

	it("jumps up and then falls under the one gravity number", function()
		for _, m in all() do
			if m.site ~= "waterslide" then
				local pts = samples(m)
				expect(pts[2].y > pts[1].y).toBe(true)
				-- The last sample is clamped to the end, so its step is shorter.
				for i = 3, #pts - 1 do
					expect(pts[i].y - 2 * pts[i - 1].y + pts[i - 2].y).toBeCloseTo(-config.gravity * DT * DT)
				end
			end
		end
	end)

	it("throws the blob rider higher than the low dive", function()
		local low = apex(ToyMotion.BY_SITE.waterfront_dock[1])
		expect(apex(ToyMotion.BY_SITE.water_blob[1]) > low + 5).toBe(true)
	end)

	it("rides the chute at the slide speed, never leaving it", function()
		local m = ToyMotion.BY_SITE.waterslide[1]
		local pts = Waterfront.CHUTE.points
		local travelled = 0
		for i = 2, #pts do
			local a, b = pts[i - 1], pts[i]
			local len = dist(a, b)
			for u = 0, 1, 0.05 do
				local p = at(m, (travelled + u * len) / config.slideSpeed)
				local want = { x = a.x + (b.x - a.x) * u, y = a.y + (b.y - a.y) * u, z = a.z + (b.z - a.z) * u }
				expect(dist(p, want) < 1e-3).toBe(true)
			end
			travelled += len
		end
	end)

	it("drops off the chute's end, never rising", function()
		local m = ToyMotion.BY_SITE.waterslide[1]
		local last = at(m, slideTime())
		local t = slideTime() + DT
		while t < ToyMotion.duration(config, m) do
			local p = at(m, t)
			expect(p.y < last.y).toBe(true)
			last, t = p, t + DT
		end
		expect(ToyMotion.duration(config, m) - slideTime() < 1).toBe(true)
	end)
end)

describe("ToyMotion time", function()
	it("takes a moment to a few seconds", function()
		for _, m in all() do
			local d = ToyMotion.duration(config, m)
			expect(d >= 0.5 and d <= 8).toBe(true)
		end
	end)

	it("clamps t to the motion", function()
		for _, m in all() do
			local d = ToyMotion.duration(config, m)
			expect(dist(at(m, -5), at(m, 0))).toBe(0)
			expect(dist(at(m, d + 5), at(m, d))).toBe(0)
		end
	end)
end)
