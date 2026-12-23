--!strict
local Decor = require("../src/shared/Decor")
local Entrance = require("../src/shared/Entrance")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local HidingSpots = require("../src/shared/HidingSpots")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Scale = require("../src/shared/Scale")
local Scatter = require("../src/shared/Scatter")
local Sites = require("../src/shared/Sites")
local WorldArt = require("../src/shared/WorldArt")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local CAMPER_HALF = 1.5

local function findPiece(pieces: { Entrance.Piece }, name: string): Entrance.Piece
	for _, p in pieces do
		if p.name == name then
			return p
		end
	end
	error(`missing entrance piece {name}`)
end

describe("Entrance archway", function()
	local arch = Entrance.archParts()
	local sign = Entrance.signParts()

	it("keeps a clear road opening at least 26 wide by 16 tall for arriving cars", function()
		expect(Entrance.CLEAR_WIDTH >= 26).toBe(true)
		expect(Entrance.CLEAR_HEIGHT >= 16).toBe(true)
		for _, p in arch do
			if not Entrance.clearsOpening(p, 13, 16) then
				error(`arch piece {p.name} intrudes into the 26x16 road opening`)
			end
		end
		for _, p in sign do
			if not Entrance.clearsOpening(p, 13, 16) then
				error(`sign piece {p.name} intrudes into the 26x16 road opening`)
			end
		end
		local lower = findPiece(arch, "ArchBeamLower")
		local _, _, lowerMinY = Entrance.bounds(lower)
		expect(lowerMinY >= 17).toBe(true)
		local _, westCapMaxX = Entrance.bounds(findPiece(arch, "WestPierCap"))
		local eastCapMinX = Entrance.bounds(findPiece(arch, "EastPierCap"))
		expect(eastCapMinX - westCapMaxX >= Entrance.CLEAR_WIDTH).toBe(true)
	end)

	it("grounds both stone pier bases at least 1 stud below y = 0", function()
		for _, name in { "WestPierBase", "EastPierBase" } do
			local _, _, minY = Entrance.bounds(findPiece(arch, name))
			expect(minY <= -1).toBe(true)
		end
	end)

	it("hangs the carved signboard cleanly between the lower and upper crossbeams", function()
		local _, _, _, lowerTop = Entrance.bounds(findPiece(arch, "ArchBeamLower"))
		local _, _, upperBottom = Entrance.bounds(findPiece(arch, "ArchBeamUpper"))
		local board = findPiece(sign, "Board")
		expect(board.sx >= 20).toBe(true)
		expect(Entrance.SIGN_SIZE.x >= 20).toBe(true)
		for _, name in { "Board", "SignNotch", "SignTrimTop", "SignTrimBottom" } do
			local _, _, y0, y1 = Entrance.bounds(findPiece(sign, name))
			if y0 <= lowerTop or y1 >= upperBottom then
				error(`sign piece {name} ({y0}..{y1}) overlaps crossbeams ({lowerTop}..{upperBottom})`)
			end
		end
		local _, _, h0, h1 = Entrance.bounds(findPiece(sign, "SignHangerLeft"))
		expect(h0 <= select(4, Entrance.bounds(board))).toBe(true)
		expect(h1 >= upperBottom).toBe(true)
	end)

	it("gives the gatehouse 5 studs door clearance and keeps its roof off the arch roof", function()
		local booth = Scale.BUILDINGS.gatehouse
		local _, eastCapMaxX = Entrance.bounds(findPiece(arch, "EastPierCap"))
		-- At yaw = pi/2 the door wall faces -X at half-depth + wall from GATEHOUSE_X.
		local doorWallX = Entrance.GATEHOUSE_X - (booth.depth / 2 + Scale.WALL)
		expect(doorWallX - eastCapMaxX >= 5).toBe(true)
		local _, archRoofMaxX = Entrance.bounds(findPiece(arch, "RoofSlope1"))
		local boothRoofMinX = doorWallX - 2 -- Greybox.exterior OVERHANG
		expect(boothRoofMinX > archRoofMaxX).toBe(true)
	end)
end)

describe("Entrance plaza connectors", function()
	it("connects the west wing clear of every path edge to the creek bank", function()
		local a, b = Entrance.WEST_WING[1], Entrance.WEST_WING[2]
		local samples = 24
		for i = 0, samples do
			local t = i / samples
			local x, z = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
			for sIdx, s in Paths.SEGMENTS do
				local clear = Paths.pointToSegment(x, z, s.a, s.b) - s.width / 2
				if clear < 1 then
					error(`WEST_WING comes {clear} off segment {sIdx} ({s.kind}) at ({x}, {z})`)
				end
			end
		end
		-- It ends dry, with less than a camper's width of bank left to the water.
		expect(Heightmap.water(b.x, b.z)).toBe(nil)
		expect(Heightmap.water(b.x - 2 * CAMPER_HALF, b.z) ~= nil).toBe(true)
	end)

	it("keeps the drop-off island inside the loop clear of every strip and prop", function()
		local isl = Entrance.ISLAND
		for i, s in Paths.SEGMENTS do
			local clear = Paths.pointToSegment(isl.x, isl.z, s.a, s.b) - s.width / 2 - isl.radius
			if clear < 2 then
				error(`ISLAND comes {clear} off segment {i} ({s.kind})`)
			end
		end
		for _, e in Decor.ALL do
			local art = WorldArt.PROPS[e.kind]
			local propR = math.sqrt((art.size.x * art.scale) ^ 2 + (art.size.z * art.scale) ^ 2) / 2
			local dist = math.sqrt((e.x - isl.x) ^ 2 + (e.z - isl.z) ^ 2)
			if dist < isl.radius + propR then
				error(`ISLAND overlaps {e.kind} at ({e.x}, {e.z})`)
			end
		end
		local gate = Sites.GATE
		expect(isl.z < gate.z).toBe(true)
	end)
end)

-- Every leg campers walk by the entrance: between stops, and out from every stop to every hiding spot.
local function camperLegs(): { { a: Routes.Point, b: Routes.Point } }
	local legs = {}
	local seen: { [string]: boolean } = {}
	local function add(route: { Routes.Point })
		for i = 2, #route do
			local a, b = route[i - 1], route[i]
			local key = `{a.x},{a.z},{b.x},{b.z}`
			if math.max(a.z, b.z) > 180 and not seen[key] then
				seen[key] = true
				table.insert(legs, { a = a, b = b })
			end
		end
	end
	for _, from in Routes.STOP_IDS do
		for _, to in Routes.STOP_IDS do
			add(Routes.between(from, to))
		end
		local s = Routes.stop(from)
		for _, h in HidingSpots.spots() do
			add(MissingRules.walkOut(s.x, s.z, h))
		end
	end
	return legs
end

-- How far (x, z) is outside a piece's footprint, which is turned by its yaw.
local function outside(p: Entrance.Piece, x: number, z: number): number
	local yaw = p.ry or 0
	local c, s = math.cos(yaw), math.sin(yaw)
	local dx, dz = x - p.cx, z - p.cz
	local u = math.max(math.abs(dx * c - dz * s) - p.sx / 2, 0)
	local v = math.max(math.abs(dx * s + dz * c) - p.sz / 2, 0)
	return math.sqrt(u * u + v * v)
end

-- The ground as it is built: Terrain joins one height every 4 studs.
local function builtGround(x: number, z: number): number
	local i, k = (x + 258) / 4, (z + 358) / 4
	local fi, fk = i % 1, k % 1
	local x0, z0 = x - fi * 4, z - fk * 4
	local near = Heightmap.height(x0, z0) * (1 - fi) + Heightmap.height(x0 + 4, z0) * fi
	local far = Heightmap.height(x0, z0 + 4) * (1 - fi) + Heightmap.height(x0 + 4, z0 + 4) * fi
	return near * (1 - fk) + far * fk
end

local function plaza(): { Entrance.Piece }
	local all = {}
	local post, boards = Entrance.baySignParts()
	for _, group in
		{
			Entrance.islandParts(),
			Entrance.curbParts(),
			{ post },
			boards,
			Entrance.westWingParts(),
			Entrance.bayFenceParts(),
		}
	do
		for _, p in group do
			table.insert(all, p)
		end
	end
	return all
end

describe("Entrance plaza pieces", function()
	it("leave every camper route room to walk past", function()
		local legs = camperLegs()
		expect(#legs > 0).toBe(true)
		for _, p in plaza() do
			if p.collide ~= false and p.name ~= "IslandMulch" then
				for _, leg in legs do
					local dx, dz = leg.b.x - leg.a.x, leg.b.z - leg.a.z
					local steps = math.ceil(math.sqrt(dx * dx + dz * dz) / 0.25)
					for i = 0, steps do
						local x, z = leg.a.x + dx * i / steps, leg.a.z + dz * i / steps
						local gap = outside(p, x, z)
						if gap < CAMPER_HALF then
							error(`{p.name} at ({p.cx}, {p.cz}) is {gap} from a route at ({x}, {z})`)
						end
					end
				end
			end
		end
	end)

	it("lay the drop-off pad and its stripes on the ground, not under or over it", function()
		local pieces = Entrance.padParts()
		expect(#pieces).toBe(5)
		for _, p in pieces do
			for i = 0, 24 do
				for k = 0, 24 do
					local x, z = p.cx + p.sx * (i / 24 - 0.5), p.cz + p.sz * (k / 24 - 0.5)
					local top = Entrance.topAt(p, z)
					-- The loop falls away to both sides of the pad, so its corners stand up to half a stud proud.
					-- Height has dips narrower than Terrain can show, so only the built ground says what hovers.
					local built = builtGround(x, z)
					local low, high = top - math.max(built, Heightmap.height(x, z)), top - built
					if low < 0.02 or high > 0.55 then
						error(`{p.name} is {low} to {high} above the ground at ({x}, {z})`)
					end
					-- The slab reaches into the ground all round, so there is no gap beneath it.
					if p.name == "DropOff" and top - p.sy > built - 1 then
						error(`DropOff hangs over the ground at ({x}, {z})`)
					end
				end
			end
		end
	end)

	it("stand on the ground with nothing buried", function()
		for _, p in plaza() do
			local isCurb = string.find(p.name, "Curb") ~= nil
			if isCurb or string.find(p.name, "Post$") then
				local yaw = p.ry or 0
				for _, u in { -0.5, -0.25, 0, 0.25, 0.5 } do
					for _, v in { -0.5, -0.25, 0, 0.25, 0.5 } do
						local x = p.cx + u * p.sx * math.cos(yaw) + v * p.sz * math.sin(yaw)
						local z = p.cz - u * p.sx * math.sin(yaw) + v * p.sz * math.cos(yaw)
						for _, ground in { Heightmap.height(x, z), builtGround(x, z) } do
							local up, down = p.cy + p.sy / 2 - ground, ground - (p.cy - p.sy / 2)
							if up < 0.3 or down < 0.3 then
								error(`{p.name} is {up} over and {down} under the ground at ({x}, {z})`)
							end
						end
					end
				end
			end
		end
	end)

	it("keep out of the creek", function()
		for _, p in plaza() do
			for i = -2, 2 do
				local yaw = p.ry or 0
				local x, z = p.cx + p.sz * i / 4 * math.sin(yaw), p.cz + p.sz * i / 4 * math.cos(yaw)
				if Heightmap.water(x, z) then
					error(`{p.name} is in the water at ({x}, {z})`)
				end
			end
		end
	end)

	it("hang the parking boards in front of the post, not through it", function()
		local post, boards = Entrance.baySignParts()
		expect(#boards >= 1).toBe(true)
		for _, b in boards do
			-- How far the board's back is in front of the post, along the way its lettering faces.
			local yaw = b.ry or 0
			local turn = yaw - (post.ry or 0)
			local reach = post.sx / 2 * math.abs(math.sin(turn)) + post.sz / 2 * math.abs(math.cos(turn))
			local ahead = (b.cx - post.cx) * math.sin(yaw) + (b.cz - post.cz) * math.cos(yaw)
			local gap = ahead - b.sz / 2 - reach
			expect(gap >= 0 and gap < 0.1).toBe(true)
			expect(b.cy + b.sy / 2 <= post.cy + post.sy / 2 + 0.5).toBe(true)
		end
	end)

	it("close the boundary behind the parking bay", function()
		local post = nil
		for _, p in Entrance.bayFenceParts() do
			if
				p.name == "BayFencePost"
				and Paths.pointToSegment(p.cx, p.cz, { x = 38, z = 224 }, { x = 140, z = 212 }) < 0.1
			then
				post = p
			end
		end
		expect(post ~= nil).toBe(true)
	end)

	it("have no tree or bush growing into them", function()
		local rects = Entrance.footprints()
		for seed = 1, 20 do
			for _, e in Scatter.points(seed, Scatter.COUNT) do
				for _, r in rects do
					if math.abs(e.x - r.x) < r.hx + 2 and math.abs(e.z - r.z) < r.hz + 2 then
						error(`{e.kind} at ({e.x}, {e.z}) grows into the entrance at ({r.x}, {r.z})`)
					end
				end
			end
		end
	end)
end)
