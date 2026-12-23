--!strict
local Harness = require("./harness")
local Boundary = require("../src/shared/Boundary")
local Decor = require("../src/shared/Decor")
local Heightmap = require("../src/shared/Heightmap")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Props = require("../src/shared/Props")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")
local Waterfront = require("../src/shared/Waterfront")
local WorldArt = require("../src/shared/WorldArt")
local fingerprint = require("./fingerprint")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local SEED = 12345
local CAMPER_ROOM = 2 -- studs either side of a camper or a player (about 4 wide with arms)

local function halves(s: any): (number, number)
	local w, d = s.w or 0, s.d or 0
	if math.abs(math.sin(s.yaw or 0)) > 0.7 then
		return d / 2, w / 2
	end
	return w / 2, d / 2
end

describe("Scatter.points", function()
	it("returns at most count and at least 80% of 300", function()
		local pts = Scatter.points(SEED, 300)
		expect(#pts <= 300).toBe(true)
		expect(#pts >= 240).toBe(true)
		expect(#Scatter.points(SEED, 50) <= 50).toBe(true)
		expect(#Scatter.points(SEED, 0)).toBe(0)
	end)

	it("is deterministic per seed and differs between seeds", function()
		local a, b = Scatter.points(SEED, 120), Scatter.points(SEED, 120)
		expect(#a).toBe(#b)
		for i = 1, #a do
			expect(a[i].x).toBe(b[i].x)
			expect(a[i].z).toBe(b[i].z)
			expect(a[i].kind).toBe(b[i].kind)
			expect(a[i].scale).toBe(b[i].scale)
			expect(a[i].yaw).toBe(b[i].yaw)
		end
		local c, d = Scatter.points(1, 100), Scatter.points(2, 100)
		local same = 0
		for i = 1, math.min(#c, #d) do
			if c[i].x == d[i].x and c[i].z == d[i].z then
				same += 1
			end
		end
		expect(same < 10).toBe(true)
	end)

	it("stays inside the dataset's world bounds (x +-260, z +-360) with a 10 stud margin", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(math.abs(p.x) <= 250).toBe(true)
			expect(p.z >= -350 and p.z <= 350).toBe(true)
		end
	end)

	it("never sits in water", function()
		for _, p in Scatter.points(SEED, 300) do
			expect(Heightmap.water(p.x, p.z)).toBe(nil)
		end
	end)

	it("keeps 6 studs clear of every flat rectangle", function()
		local flats = Sites.flats()
		for _, p in Scatter.points(SEED, 300) do
			for _, s in flats do
				local hx, hz = halves(s)
				if math.abs(p.x - s.x) < hx + 6 and math.abs(p.z - s.z) < hz + 6 then
					error(`point ({p.x}, {p.z}) is within 6 of {s.id}`)
				end
			end
		end
	end)

	it("keeps clear of every path segment: centreline distance > width / 2 + 4", function()
		for _, p in Scatter.points(SEED, 300) do
			for i, s in Paths.SEGMENTS do
				local d = Paths.pointToSegment(p.x, p.z, s.a, s.b)
				if not (d > s.width / 2 + 4) then
					error(`point ({p.x}, {p.z}) is {d} from segment {i}, width {s.width}`)
				end
			end
		end
	end)

	it("uses trees and rocks, scale in [0.8, 1.4] and yaw in [0, 2*pi)", function()
		local trees = 0
		for _, p in Scatter.points(SEED, 300) do
			expect(p.kind == "tree" or p.kind == "rock").toBe(true)
			expect(p.scale >= 0.8 and p.scale <= 1.4).toBe(true)
			expect(p.yaw >= 0 and p.yaw < 2 * math.pi).toBe(true)
			if p.kind == "tree" then
				trees += 1
			end
		end
		expect(trees > 0).toBe(true)
	end)
end)

describe("Scatter.points over the built camp", function()
	local CLEAR = 4
	-- The scatter Scenery places.
	local points = Scatter.placed()

	local function near(p: Scatter.Point, x: number, z: number, hx: number, hz: number): boolean
		return math.abs(p.x - x) < hx + CLEAR and math.abs(p.z - z) < hz + CLEAR
	end

	it("scatters Scatter.COUNT = 300 points and Scatter.RIM_COUNT = 360 rim trees, or close to it", function()
		expect(Scatter.COUNT).toBe(300)
		expect(Scatter.RIM_COUNT).toBe(360)
		expect(#points >= 0.8 * 660 and #points <= 660).toBe(true)
	end)

	it("keeps 4 clear of every site pad, buy pads and the spawn included", function()
		for _, p in points do
			for _, s in Sites.all() do
				local hx, hz = Sites.halves(s)
				if near(p, s.x, s.z, hx, hz) then
					error(`point ({p.x}, {p.z}) is within 4 of the {s.id} pad`)
				end
			end
		end
	end)

	it("keeps 4 clear of every waterfront part, the canoe rack, the slide tower and its chute included", function()
		for _, p in points do
			for _, q in Waterfront.PARTS do
				if near(p, q.cx, q.cz, q.sx / 2, q.sz / 2) then
					error(`point ({p.x}, {p.z}) is within 4 of {q.site} {q.piece} {q.name}`)
				end
			end
		end
	end)

	it("keeps 4 clear of every prop", function()
		for _, p in points do
			for _, q in Props.all() do
				local hx, hz = Props.halves(q)
				if near(p, q.x, q.z, hx, hz) then
					error(`point ({p.x}, {p.z}) is within 4 of the {q.site} {q.name}`)
				end
			end
		end
	end)

	it("keeps 4 clear of every built path and door stub", function()
		for _, p in points do
			for _, list in { Paths.SEGMENTS, Paths.BUILT } do
				for _, s in list do
					if Paths.pointToSegment(p.x, p.z, s.a, s.b) <= s.width / 2 + CLEAR then
						error(`point ({p.x}, {p.z}) is on or within 4 of a {s.kind}`)
					end
				end
			end
		end
	end)
end)

describe("Scatter.riverBoulders", function()
	local boulders = Scatter.riverBoulders()

	local function over(b: Scatter.Boulder, x: number, z: number, hx: number, hz: number): boolean
		return math.abs(b.x - x) < hx + b.radius and math.abs(b.z - z) < hz + b.radius
	end

	-- Points over a boulder's footprint, one stud apart, out to `past` studs round it.
	local function round(b: Scatter.Boulder, past: number): { { number } }
		local out = {}
		local reach = b.radius + past
		for dx = -reach, reach do
			for dz = -reach, reach do
				if dx * dx + dz * dz <= reach * reach then
					table.insert(out, { b.x + dx, b.z + dz })
				end
			end
		end
		for a = 1, 360 do
			table.insert(out, { b.x + reach * math.cos(math.rad(a)), b.z + reach * math.sin(math.rad(a)) })
		end
		return out
	end

	it("lines the river with boulders", function()
		expect(#boulders >= 15).toBe(true)
	end)

	it("stands each on the bank as drawn: all of it out of the water, top showing, foot not floating", function()
		for _, b in boulders do
			local lowest, highest, wettest = math.huge, -math.huge, -math.huge
			for _, p in round(b, 0) do
				if Heightmap.water(p[1], p[2]) then
					error(`the boulder at {b.x}, {b.z} reaches into the water at {p[1]}, {p[2]}`)
				end
				local ground = Heightmap.drawn(p[1], p[2])
				lowest, highest = math.min(lowest, ground), math.max(highest, ground)
			end
			for _, p in round(b, Heightmap.GRID) do
				wettest = math.max(wettest, Heightmap.water(p[1], p[2]) or -math.huge)
			end
			local top = b.y + b.size.y
			if b.y > lowest then
				error(`the boulder at {b.x}, {b.z} floats {b.y - lowest} over the ground`)
			end
			if top < wettest + 1 or top < highest + 0.5 then
				error(`the boulder at {b.x}, {b.z} tops out at {top}, water {wettest}, ground {highest}`)
			end
		end
	end)

	it("keeps each off the paths, pads and props, clear of the waterfalls and of the other boulders", function()
		for i, b in boulders do
			for _, s in Paths.BUILT do
				expect(Paths.pointToSegment(b.x, b.z, s.a, s.b) > s.width / 2 + b.radius).toBe(true)
			end
			for _, s in Sites.all() do
				local hx, hz = Sites.halves(s)
				expect(over(b, s.x, s.z, hx, hz)).toBe(false)
			end
			for _, q in Props.all() do
				local hx, hz = Props.halves(q)
				expect(over(b, q.x, q.z, hx, hz)).toBe(false)
			end
			for _, f in Heightmap.FALLS do
				for n = 0, 8 do
					local x, _, z = Heightmap.fallPoint(f, n / 8)
					expect(math.sqrt((b.x - x) ^ 2 + (b.z - z) ^ 2) > f.width / 2 + b.radius).toBe(true)
				end
			end
			for j = i + 1, #boulders do
				local o = boulders[j]
				expect(math.sqrt((b.x - o.x) ^ 2 + (b.z - o.z) ^ 2) > b.radius + o.radius).toBe(true)
			end
		end
	end)

	it("keeps the scattered trees and rocks off them", function()
		for _, p in Scatter.placed() do
			for _, b in boulders do
				expect(math.sqrt((p.x - b.x) ^ 2 + (p.z - b.z) ^ 2) > b.radius + p.solid).toBe(true)
			end
		end
	end)
end)

local function apart(a: Sites.Point, b: Sites.Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function fenceDistance(p: Sites.Point): number
	local nearest = math.huge
	for i, a in Boundary.POLYGON do
		nearest = math.min(nearest, Paths.pointToSegment(p.x, p.z, a, Boundary.POLYGON[i % #Boundary.POLYGON + 1]))
	end
	return nearest
end

describe("Scatter.forestRim", function()
	local pts = Scatter.forestRim(Heightmap.SEED + 7, 120)

	it("places trees strictly outside the fence, dry, and below snow line", function()
		expect(#pts >= 60 and #pts <= 120).toBe(true)
		for _, p in pts do
			expect(p.kind).toBe("tree")
			expect(Boundary.inside(p.x, p.z)).toBe(false)
			expect(Heightmap.water(p.x, p.z)).toBe(nil)
			local h = Heightmap.height(p.x, p.z, Heightmap.SEED)
			expect(h > 18 and h < 128).toBe(true)
		end
	end)

	it("is the same each time", function()
		for i, p in Scatter.forestRim(Heightmap.SEED + 7, 120) do
			expect(p).toEqual(pts[i])
		end
	end)
end)

describe("Scatter.placed", function()
	local placed = Scatter.placed()

	it("is the scatter, then the rim, kept", function()
		local points = Scatter.points(Heightmap.SEED, Scatter.COUNT)
		for i, p in points do
			expect(placed[i]).toEqual(p)
		end
		for i = #points + 1, #placed do
			expect(placed[i].kind).toBe("tree")
			expect(Boundary.inside(placed[i].x, placed[i].z)).toBe(false)
		end
		expect(#placed > #points).toBe(true)
		expect(Scatter.placed()).toBe(placed)
	end)

	it("uses every mesh, each at its real size", function()
		local used = {}
		for _, p in placed do
			local art = (if p.kind == "tree" then WorldArt.NATURE.trees else WorldArt.NATURE.rocks)[p.mesh]
			used[art] = true
			local k = art.scale * p.scale
			expect(p.height).toBeCloseTo(art.size.y * k, 1e-6)
			-- Trees are round; a rock can be as wide as its box is across.
			local across = if p.kind == "tree"
				then math.max(art.size.x, art.size.z)
				else math.sqrt(art.size.x ^ 2 + art.size.z ^ 2)
			expect(p.reach).toBeCloseTo(across / 2 * k, 1e-6)
			expect(p.solid).toBeCloseTo(if p.kind == "tree" then 2 * p.reach * WorldArt.TRUNK.radius else p.reach, 1e-6)
		end
		for _, list in { WorldArt.NATURE.trees, WorldArt.NATURE.rocks } do
			for _, art in list do
				expect(used[art]).toBe(true)
			end
		end
	end)

	it("sets each foot in the ground, and a trunk too tall to jump onto", function()
		local JUMP = 7.2
		for _, p in placed do
			local radius = if p.kind == "tree" then p.solid else 0
			for k = 0, 7 do
				local x, z = p.x + radius * math.cos(k * math.pi / 4), p.z + radius * math.sin(k * math.pi / 4)
				local ground = Heightmap.height(x, z)
				if p.y > ground then
					error(`the {p.kind} at {p.x}, {p.z} floats {p.y - ground}`)
				end
				local top = p.y + (if p.kind == "tree" then p.height * WorldArt.TRUNK.height else p.height)
				if top < ground + (if p.kind == "tree" then JUMP else 0.5) then
					error(`the {p.kind} at {p.x}, {p.z} stands {top - ground} out of the ground`)
				end
			end
		end
	end)

	it("keeps every branch and rock out of the paths, pads, props and waterfront", function()
		local rects = {}
		for _, s in Sites.all() do
			local hx, hz = Sites.halves(s)
			table.insert(rects, { x = s.x, z = s.z, hx = hx, hz = hz })
		end
		for _, q in Waterfront.PARTS do
			table.insert(rects, { x = q.cx, z = q.cz, hx = q.sx / 2, hz = q.sz / 2 })
		end
		for _, q in Props.all() do
			local hx, hz = Props.halves(q)
			table.insert(rects, { x = q.x, z = q.z, hx = hx, hz = hz })
		end
		for _, p in placed do
			for _, s in Paths.BUILT do
				if Paths.pointToSegment(p.x, p.z, s.a, s.b) < s.width / 2 + p.reach then
					error(`the {p.kind} at {p.x}, {p.z} hangs over a {s.kind}`)
				end
			end
			for _, r in rects do
				local dx, dz = math.max(math.abs(p.x - r.x) - r.hx, 0), math.max(math.abs(p.z - r.z) - r.hz, 0)
				if math.sqrt(dx * dx + dz * dz) < p.reach then
					error(`the {p.kind} at {p.x}, {p.z} reaches what stands at {r.x}, {r.z}`)
				end
			end
		end
	end)

	it("keeps every branch and rock off the lamps, signs, maps and bells", function()
		for _, p in placed do
			for _, e in Decor.ALL do
				local art = WorldArt.PROPS[e.kind]
				if apart(p, e) < math.min(art.size.x, art.size.z) / 2 * art.scale + p.reach then
					error(`the {p.kind} at {p.x}, {p.z} reaches the {e.kind} at {e.x}, {e.z}`)
				end
			end
		end
	end)

	it("keeps every trunk and rock out of the water and off the fence, and branches off the waterfalls", function()
		for _, p in placed do
			for k = 0, 15 do
				local a = k * math.pi / 8
				if Heightmap.water(p.x + p.solid * math.cos(a), p.z + p.solid * math.sin(a)) ~= nil then
					error(`the {p.kind} at {p.x}, {p.z} stands in water`)
				end
			end
			if fenceDistance(p) < p.solid + 0.5 then
				error(`the {p.kind} at {p.x}, {p.z} stands in the fence`)
			end
			for _, f in Heightmap.FALLS do
				for n = 0, 8 do
					local x, _, z = Heightmap.fallPoint(f, n / 8)
					expect(apart(p, { x = x, z = z }) > f.width / 2 + p.reach).toBe(true)
				end
			end
		end
	end)

	it("never grows one trunk or rock into another", function()
		for i, p in placed do
			for j = i + 1, #placed do
				if apart(p, placed[j]) < p.solid + placed[j].solid then
					error(`{p.x}, {p.z} and {placed[j].x}, {placed[j].z} overlap`)
				end
			end
		end
	end)

	it("leaves open the narrow ways between steep ground and water that a player can walk", function()
		local function walkable(x: number, z: number): boolean
			local east = Heightmap.height(x + 2, z) - Heightmap.height(x - 2, z)
			local south = Heightmap.height(x, z + 2) - Heightmap.height(x, z - 2)
			return Heightmap.water(x, z) == nil
				and math.max(math.abs(east), math.abs(south)) / 4 <= Scale.WALK_GRADE_MAX
		end
		for _, p in placed do
			if walkable(p.x, p.z) then
				for k = 0, 7 do
					local a = k * math.pi / 4
					local r = p.solid + 6
					if not walkable(p.x + r * math.cos(a), p.z + r * math.sin(a)) then
						error(`the {p.kind} at {p.x}, {p.z} stands in a narrow way`)
					end
				end
			end
		end
	end)

	it("leaves room to stand round every landmark, clear of the branches", function()
		for _, spot in Sites.LANDMARKS do
			for _, p in placed do
				if apart(p, spot) < p.reach + CAMPER_ROOM then
					error(`the {p.kind} at {p.x}, {p.z} crowds {spot.x}, {spot.z}`)
				end
			end
		end
	end)

	it("leaves room to walk from every stop to every landmark", function()
		local legs, seen = {}, {}
		for _, id in Routes.STOP_IDS do
			local s = Routes.stop(id)
			for _, spot in Sites.LANDMARKS do
				local route = MissingRules.walkOut(s.x, s.z, { x = spot.x, z = spot.z })
				for i = 2, #route do
					local a, b = route[i - 1], route[i]
					local key = `{a.x},{a.z},{b.x},{b.z}`
					if not seen[key] then
						seen[key] = true
						table.insert(legs, { a = a, b = b })
					end
				end
			end
		end
		for _, p in placed do
			for _, leg in legs do
				if Paths.pointToSegment(p.x, p.z, leg.a, leg.b) < p.solid + CAMPER_ROOM then
					error(`the {p.kind} at {p.x}, {p.z} is in the way from {leg.a.x}, {leg.a.z}`)
				end
			end
		end
	end)
end)

-- Pinned so that a change meant only to be faster can't move a tree, a rock or a boulder. When one
-- is meant to (new terrain, trails, art or rules), check the world and put the number the failure prints here.
local PLACED, BOULDERS = 2289326277, 4288954394

describe("Scatter's fingerprint", function()
	it("has every tree and rock where it was, in the same order", function()
		expect(fingerprint(Scatter.placed())).toBe(PLACED)
	end)

	it("has every river boulder where it was, in the same order", function()
		local flat = {}
		for _, b in Scatter.riverBoulders() do
			local record: any = table.clone(b)
			record.size = string.format("%.6f %.6f %.6f", b.size.x, b.size.y, b.size.z)
			table.insert(flat, record)
		end
		expect(fingerprint(flat)).toBe(BOULDERS)
	end)
end)
