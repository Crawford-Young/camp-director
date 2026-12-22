--!strict
local Boundary = require("../src/shared/Boundary")
local Decor = require("../src/shared/Decor")
local Entrance = require("../src/shared/Entrance")
local Harness = require("./harness")
local Paths = require("../src/shared/Paths")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")
local WorldArt = require("../src/shared/WorldArt")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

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
	it("connects the west wing clear of every path edge to the west boundary fence post", function()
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
		-- Boundary.POLYGON has (-16, 224) -> (-42, 220), split into 2 spans so midpoint post is (-29, 222).
		local found = false
		local poly = Boundary.POLYGON
		for i, p in poly do
			local q = poly[i % #poly + 1]
			local mx, mz = (p.x + q.x) / 2, (p.z + q.z) / 2
			if math.abs(mx - b.x) < 1e-6 and math.abs(mz - b.z) < 1e-6 then
				found = true
			end
		end
		expect(found).toBe(true)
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
