--!strict
local Boundary = require("../src/shared/Boundary")
local Decor = require("../src/shared/Decor")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Lots = require("../src/shared/Lots")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local Waterfront = require("../src/shared/Waterfront")
local WorldArt = require("../src/shared/WorldArt")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local PORCH_DEPTH, PORCH_EXTRA = 5, 4 -- Greybox.exterior's porch deck: 5 deep, the door's width + 4 wide
local LABEL_UP, EYE = 6.5, 5 -- CampBuilder.lot's label over the ground, and a standing player's eyes
local CAMERA_BACK = 12.5 -- the default camera stands this far behind the player, and a label's range counts from it
local TERRACE_JUNCTION = { x = 44, z = 47 } -- where the terrace 1 trail leaves main street's corridor (Paths)

local function site(id: string): Sites.Site
	for _, s in Sites.all() do
		if s.id == id then
			return s
		end
	end
	error(`no site {id}`)
end

local function ofKind(kind: string): { Decor.Entry }
	local out = {}
	for _, e in Decor.ALL do
		if e.kind == kind then
			table.insert(out, e)
		end
	end
	return out
end

-- The prop's footprint as generated times its scale, turned by its yaw: its edge sampled every half stud, and its
-- centre.
local function outline(e: Decor.Entry): { { number } }
	local art = WorldArt.PROPS[e.kind]
	local hx, hz = art.size.x * art.scale / 2, art.size.z * art.scale / 2
	local c, s = math.cos(e.yaw), math.sin(e.yaw)
	local points = { { e.x, e.z } }
	local function add(lx: number, lz: number)
		-- CFrame.Angles(0, yaw, 0): local X -> (cos, -sin), local Z -> (sin, cos).
		table.insert(points, { e.x + lx * c + lz * s, e.z - lx * s + lz * c })
	end
	local nx, nz = math.ceil(2 * hx / 0.5), math.ceil(2 * hz / 0.5)
	for k = 0, nx do
		add(-hx + 2 * hx * k / nx, -hz)
		add(-hx + 2 * hx * k / nx, hz)
	end
	for k = 0, nz do
		add(-hx, -hz + 2 * hz * k / nz)
		add(hx, -hz + 2 * hz * k / nz)
	end
	return points
end

-- Half the diagonal of the prop's scaled footprint: a circle holding it at any yaw.
local function radius(kind: string): number
	local art = WorldArt.PROPS[kind]
	return math.sqrt((art.size.x * art.scale) ^ 2 + (art.size.z * art.scale) ^ 2) / 2
end

-- Every walk-in shell's outer walls, the door side grown by the porch's depth.
local BUILDINGS: { { id: string, xMin: number, xMax: number, zMin: number, zMax: number } } = {}
for _, s in Sites.all() do
	local kind = Sites.shellKind(s.id)
	if kind then
		local shell = Scale.BUILDINGS[kind]
		local hw, hd = shell.width / 2 + Scale.WALL, shell.depth / 2 + Scale.WALL
		local yaw = s.yaw or 0
		-- The door is local -Z turned by yaw: out along (-sin yaw, -cos yaw).
		local fx, fz = -math.sin(yaw), -math.cos(yaw)
		local hx, hz = if math.abs(fx) > 0.7 then hd else hw, if math.abs(fx) > 0.7 then hw else hd
		local r = { id = s.id, xMin = s.x - hx, xMax = s.x + hx, zMin = s.z - hz, zMax = s.z + hz }
		if fx > 0.7 then
			r.xMax += PORCH_DEPTH
		elseif fx < -0.7 then
			r.xMin -= PORCH_DEPTH
		elseif fz > 0.7 then
			r.zMax += PORCH_DEPTH
		else
			r.zMin -= PORCH_DEPTH
		end
		table.insert(BUILDINGS, r)
	end
end

local function nearestStrip(x: number, z: number): (number, number, number)
	local best, bx, bz = math.huge, x, z
	for _, s in Paths.BUILT do
		local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
		local len2 = dx * dx + dz * dz
		local t = if len2 == 0 then 0 else math.clamp(((x - s.a.x) * dx + (z - s.a.z) * dz) / len2, 0, 1)
		local px, pz = s.a.x + t * dx, s.a.z + t * dz
		local d = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) - s.width / 2
		if d < best then
			best, bx, bz = d, px, pz
		end
	end
	return best, bx, bz
end

describe("WorldArt.PROPS", function()
	it("names the published prop meshes with their as-generated sizes and the scales they stand at", function()
		local expected = {
			bellPost = { 87516563143967, 5, 8.2, 3.9, 1.4 },
			lampPost = { 81815525506293, 0.84, 4.0, 2, 3 },
			trailMap = { 97439826806195, 7.3, 7.1, 3, 1.2 },
			forSale = { 122847182865576, 3.6, 4.1, 1.5, 1.7 },
			campfire = { 96026876603370, 7.9, 6, 7.8, 1.1 },
		}
		local n = 0
		for kind, art in WorldArt.PROPS do
			n += 1
			local e = expected[kind]
			expect(e ~= nil).toBe(true)
			expect(art.id).toBe(e[1])
			expect(art.size.x).toBe(e[2])
			expect(art.size.y).toBe(e[3])
			expect(art.size.z).toBe(e[4])
			expect(art.scale).toBe(e[5])
		end
		expect(n).toBe(5)
	end)
end)

describe("Decor: every prop", function()
	it("is one of WorldArt.PROPS, on dry ground inside the fence", function()
		for _, e in Decor.ALL do
			expect(WorldArt.PROPS[e.kind] ~= nil).toBe(true)
			for _, p in outline(e) do
				if Heightmap.water(p[1], p[2]) ~= nil then
					error(`a {e.kind} at ({e.x}, {e.z}) stands in the water at ({p[1]}, {p[2]})`)
				end
				if not Boundary.inside(p[1], p[2]) then
					error(`a {e.kind} at ({e.x}, {e.z}) leaves the fence at ({p[1]}, {p[2]})`)
				end
			end
		end
	end)

	it("keeps its whole footprint at least 1 off every built strip's edge", function()
		for _, e in Decor.ALL do
			for _, p in outline(e) do
				for i, s in Paths.BUILT do
					local d = Paths.pointToSegment(p[1], p[2], s.a, s.b) - s.width / 2
					if d < 1 - 1e-6 then
						error(`a {e.kind} at ({e.x}, {e.z}) is {d} off built strip {i} ({s.kind})`)
					end
				end
			end
		end
	end)

	it("stands outside every walk-in's walls and porch", function()
		for _, e in Decor.ALL do
			for _, p in outline(e) do
				for _, b in BUILDINGS do
					-- Named exception: a shell's own prop (the bell post) is held to the walls and the porch deck by
					-- its own spec, since the mess hall's front has no room past a full-width porch band.
					if e.site ~= b.id and p[1] > b.xMin and p[1] < b.xMax and p[2] > b.zMin and p[2] < b.zMax then
						error(`a {e.kind} at ({e.x}, {e.z}) stands in {b.id}'s walls or porch`)
					end
				end
			end
		end
	end)

	it(
		"stands clear of every waterfront part (the canoe rack sits off the dock's pad, beside the shore trail)",
		function()
			for _, e in Decor.ALL do
				for _, p in outline(e) do
					for _, w in Waterfront.PARTS do
						if math.abs(p[1] - w.cx) < w.sx / 2 and math.abs(p[2] - w.cz) < w.sz / 2 then
							error(`a {e.kind} at ({e.x}, {e.z}) stands in {w.piece}'s {w.name}`)
						end
					end
				end
			end
		end
	)

	it("stands off every other open-air site's pad but the green's (a for-sale sign off its own lot's too)", function()
		for _, e in Decor.ALL do
			for _, s in Sites.all() do
				if s.w > 0 and s.id ~= "flagpole_green" and s.id ~= e.site and not Sites.shellKind(s.id) then
					local hx, hz = Sites.halves(s)
					for _, p in outline(e) do
						if math.abs(p[1] - s.x) < hx and math.abs(p[2] - s.z) < hz then
							error(`a {e.kind} at ({e.x}, {e.z}) stands on {s.id}'s pad`)
						end
					end
				end
			end
		end
	end)

	it("never overlaps another prop that can stand at the same time", function()
		for i, a in Decor.ALL do
			for j = i + 1, #Decor.ALL do
				local b = Decor.ALL[j]
				-- A lot's sign and its site's props never stand together: buying the lot swaps one for the other.
				local together = not ((a.lot and a.lot == b.site) or (b.lot and b.lot == a.site))
				local d = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
				if together and d < radius(a.kind) + radius(b.kind) then
					error(`a {a.kind} at ({a.x}, {a.z}) overlaps a {b.kind} at ({b.x}, {b.z})`)
				end
			end
		end
	end)
end)

describe("Decor.world", function()
	it("has nothing that waits for its site to be bought", function()
		local built = Decor.world()
		expect(#built > 0).toBe(true)
		for _, e in built do
			expect(e.site).toBe(nil)
		end
	end)
end)

describe("Decor: for-sale signs", function()
	it("stands exactly one on every lot and none anywhere else", function()
		local seen: { [string]: number } = {}
		for _, e in ofKind("forSale") do
			expect(e.lot ~= nil).toBe(true)
			expect(Lots.isLot(e.lot :: string)).toBe(true)
			expect(e.site).toBe(nil)
			seen[e.lot :: string] = (seen[e.lot :: string] or 0) + 1
		end
		for _, id in Lots.PURCHASABLE do
			expect(seen[id]).toBe(1)
			expect(Decor.forLot(id).lot).toBe(id)
			expect(Decor.forLot(id).kind).toBe("forSale")
		end
		expect(#ofKind("forSale")).toBe(#Lots.PURCHASABLE)
		for _, e in Decor.ALL do
			if e.kind ~= "forSale" then
				expect(e.lot).toBe(nil)
			end
		end
	end)

	it("stands near its lot's outline", function()
		for _, id in Lots.PURCHASABLE do
			local lot, e = Lots.lot(id, nil), Decor.forLot(id)
			local out = math.max(math.abs(e.x - lot.x) - lot.hx, math.abs(e.z - lot.z) - lot.hz)
			if out > 25 then
				error(`{id}'s for-sale sign stands {out} outside its outline`)
			end
		end
	end)
end)

describe("Decor: facing", function()
	it("turns every sign and trail map's front (local -Z) to the nearest built strip", function()
		for _, e in Decor.ALL do
			if e.kind == "forSale" or e.kind == "trailMap" then
				local _, px, pz = nearestStrip(e.x, e.z)
				local dx, dz = px - e.x, pz - e.z
				local len = math.sqrt(dx * dx + dz * dz)
				local dot = (-math.sin(e.yaw) * dx - math.cos(e.yaw) * dz) / len
				if dot < 0.99 then
					error(`a {e.kind} at ({e.x}, {e.z}) faces away from the path (cos {dot})`)
				end
			end
		end
	end)
end)

describe("Decor: for-sale labels", function()
	it("stand by a trail, all but the ones across the lake", function()
		for _, id in Lots.PURCHASABLE do
			local e = Decor.forLot(id)
			if id ~= "high_dive" and id ~= "water_blob" and id ~= "waterslide" then
				expect((nearestStrip(e.x, e.z)) < 10).toBe(true)
			end
		end
	end)

	it("show to a player on a stretch of trail, camera behind them, with no ground in the way", function()
		local bad: { string } = {}
		for _, id in Lots.PURCHASABLE do
			local e, range = Decor.forLot(id), Decor.labelRange(id)
			local top = Heightmap.height(e.x, e.z) + LABEL_UP
			-- How many points 2 apart along the trails a player at eye height reads it from.
			local seen = 0
			for _, s in Paths.BUILT do
				local length = math.sqrt((s.b.x - s.a.x) ^ 2 + (s.b.z - s.a.z) ^ 2)
				for along = 0, length, 2 do
					local x, z = s.a.x + (s.b.x - s.a.x) * along / length, s.a.z + (s.b.z - s.a.z) * along / length
					local eye = Heightmap.height(x, z) + EYE
					local flat = math.sqrt((x - e.x) ^ 2 + (z - e.z) ^ 2)
					local clear = math.sqrt((flat + CAMERA_BACK) ^ 2 + (top - eye) ^ 2) < range
					for k = 1, if clear then math.floor(flat) else 0 do
						local t = k / flat
						if Heightmap.height(x + (e.x - x) * t, z + (e.z - z) * t) > eye + (top - eye) * t then
							clear = false
							break
						end
					end
					seen += if clear then 1 else 0
				end
			end
			if seen < 5 then
				table.insert(bad, `{id} reads from {seen} points`)
			end
		end
		expect(bad).toEqual({})
	end)

	it("show from the gate for the lots nearest it, which a new camp sees first", function()
		for _, id in { "mess_hall", "snack_shack", "basketball_pavilion", "arts_crafts", "soccer_pitch" } do
			local e = Decor.forLot(id)
			local gate = math.sqrt((e.x - Sites.GATE.x) ^ 2 + (e.z - Sites.GATE.z) ^ 2)
			expect(Decor.labelRange(id) >= gate + 30).toBe(true)
		end
		expect(Decor.labelRange("stargazing")).toBe(85)
	end)

	it("the campfire ring's sign faces the ring's own trail", function()
		local e, stop = Decor.forLot("campfire_ring"), Routes.stop("campfire_ring")
		local dx, dz = stop.x - e.x, stop.z - e.z
		local cos = (-math.sin(e.yaw) * dx - math.cos(e.yaw) * dz) / math.sqrt(dx * dx + dz * dz)
		expect(cos > 0.9).toBe(true)
	end)
end)

describe("Decor: the campfire", function()
	it("stands one fire at the campfire ring's centre, built with the ring", function()
		local fires = ofKind("campfire")
		expect(#fires).toBe(1)
		local ring = site("campfire_ring")
		expect(fires[1].x).toBe(ring.x)
		expect(fires[1].z).toBe(ring.z)
		expect(fires[1].site).toBe("campfire_ring")
		expect(#Decor.at("campfire_ring")).toBe(1)
	end)
end)

describe("Decor: the bell post", function()
	it(
		"stands one within 14 of the mess hall door, off every path, outside the walls and porch, with the hall",
		function()
			local bells = ofKind("bellPost")
			expect(#bells).toBe(1)
			local bell, hall = bells[1], site("mess_hall")
			expect(bell.site).toBe("mess_hall")
			local shell = Scale.BUILDINGS.messHall
			local yaw = hall.yaw or 0
			local fx, fz = -math.sin(yaw), -math.cos(yaw) -- out of the door
			local ax, az = -fz, fx -- along the door wall
			local porchHalf = Scale.doorSize(shell.door :: Scale.Door).width / 2 + PORCH_EXTRA / 2
			local wallHalf, face = shell.width / 2 + Scale.WALL, shell.depth / 2 + Scale.WALL
			local near = math.huge
			for _, p in outline(bell) do
				local rx, rz = p[1] - hall.x, p[2] - hall.z
				local along, out = rx * ax + rz * az, rx * fx + rz * fz
				near = math.min(near, math.sqrt(along * along + (out - face) ^ 2))
				if math.abs(along) < wallHalf and math.abs(out) < face then
					error(`the bell post at ({bell.x}, {bell.z}) stands in the mess hall's walls`)
				end
				if math.abs(along) < porchHalf and out > face and out < face + PORCH_DEPTH then
					error(`the bell post at ({bell.x}, {bell.z}) stands on the mess hall's porch`)
				end
				if nearestStrip(p[1], p[2]) < 1 then
					error(`the bell post at ({bell.x}, {bell.z}) stands within 1 of a path`)
				end
			end
			if near > 14 then
				error(`the bell post's near edge is {near} from the mess hall door, not within 14`)
			end
		end
	)
end)

describe("Decor: trail maps", function()
	local function nearest(maps: { Decor.Entry }, p: Sites.Point): number
		local best = math.huge
		for _, m in maps do
			best = math.min(best, math.sqrt((m.x - p.x) ^ 2 + (m.z - p.z) ^ 2))
		end
		return best
	end

	it("stands one at the drop-off and one where the terrace trail leaves main street, with the world", function()
		local maps = ofKind("trailMap")
		expect(#maps).toBe(2)
		expect(nearest(maps, Paths.DROP_OFF) <= 20).toBe(true)
		expect(nearest(maps, TERRACE_JUNCTION) <= 20).toBe(true)
		for _, m in maps do
			expect(m.site).toBe(nil)
		end
	end)
end)

describe("Decor: lamp posts", function()
	-- The main trails lit besides main street and the drive, as runs of Paths segments' end points: the terrace 1
	-- trails to the lodges, the waterfront trail past the dock and the campfire ring's trail.
	local TRAILS: { [string]: { { { number } } } } = {
		terrace = {
			{ { 44, 68 }, { 48, 68 }, { 70, 68 }, { 92, 68 }, { 104, 59 }, { 112, 55 } },
			{ { 44, 47 }, { 44, 25 }, { 48, 21 }, { 82, 21 } },
			{ { 44, 25 }, { 43, -2 }, { 47, -6 }, { 62, -6 } },
		},
		dock = { { { -24, 4 }, { -34, 2 }, { -39, -4 }, { -42, -55 } } },
		campfire = { { { -2, 17 }, { 0, -3 } } },
	}

	-- How far (x, z) stands past the edge of the Paths segment from a to b.
	local function offSegment(x: number, z: number, a: { number }, b: { number }): number
		for _, s in Paths.SEGMENTS do
			local fwd = s.a.x == a[1] and s.a.z == a[2] and s.b.x == b[1] and s.b.z == b[2]
			local back = s.a.x == b[1] and s.a.z == b[2] and s.b.x == a[1] and s.b.z == a[2]
			if fwd or back then
				return Paths.pointToSegment(x, z, s.a, s.b) - s.width / 2
			end
		end
		error(`no Paths segment ({a[1]}, {a[2]}) - ({b[1]}, {b[2]})`)
	end

	it("lights the camp with 14 to 24 lamps, at least 25 apart, each within 4 of a path's edge", function()
		local lamps = ofKind("lampPost")
		expect(#lamps >= 14 and #lamps <= 24).toBe(true)
		for i, a in lamps do
			expect(a.site).toBe(nil)
			expect(a.lot).toBe(nil)
			for j = i + 1, #lamps do
				local b = lamps[j]
				local d = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
				if d < 25 then
					error(`lamps at ({a.x}, {a.z}) and ({b.x}, {b.z}) stand {d} apart`)
				end
			end
			local near = math.huge
			for _, s in Paths.SEGMENTS do
				near = math.min(near, Paths.pointToSegment(a.x, a.z, s.a, s.b) - s.width / 2)
			end
			if near > 4 then
				error(`a lamp at ({a.x}, {a.z}) stands {near} off every path`)
			end
		end
	end)

	it("lines main street, the drive and the trails to the lodges, the dock and the campfire", function()
		local by: { [string]: number } = { street = 0, drive = 0, terrace = 0, dock = 0, campfire = 0 }
		for _, e in ofKind("lampPost") do
			for _, s in Paths.SEGMENTS do
				if
					(s.kind == "street" or s.kind == "drive")
					and Paths.pointToSegment(e.x, e.z, s.a, s.b) - s.width / 2 <= 4
				then
					by[s.kind] += 1
					break
				end
			end
			for name, runs in TRAILS do
				local lit = false
				for _, pts in runs do
					for i = 1, #pts - 1 do
						lit = lit or offSegment(e.x, e.z, pts[i], pts[i + 1]) <= 4
					end
				end
				if lit then
					by[name] += 1
				end
			end
		end
		-- The mess hall stands across main street from z 53 to its porch: no lamp there.
		expect(by.street >= 3).toBe(true)
		expect(by.drive >= 2).toBe(true)
		expect(by.terrace >= 2).toBe(true)
		expect(by.dock >= 1).toBe(true)
		expect(by.campfire >= 1).toBe(true)
	end)

	it("alternates sides along main street", function()
		local sides = {}
		for _, e in ofKind("lampPost") do
			-- Main street's straight run (x = 0 from z 188 to 85).
			if e.z < 188 and e.z > 85 then
				table.insert(sides, { z = e.z, side = math.sign(e.x) })
			end
		end
		table.sort(sides, function(p, q)
			return p.z > q.z
		end)
		expect(#sides >= 2).toBe(true)
		local flips = 0
		for i = 2, #sides do
			if sides[i].side ~= sides[i - 1].side then
				flips += 1
			end
		end
		expect(flips >= 1).toBe(true)
	end)
end)
