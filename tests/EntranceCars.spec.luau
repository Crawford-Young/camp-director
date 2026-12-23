--!strict
local Cars = require("../src/shared/Cars")
local Entrance = require("../src/shared/Entrance")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Scale = require("../src/shared/Scale")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local CAR_TALL = 8
local CLEAR = 0.5
local LANES: { Cars.Lane } = { "arrivals", "rides" }

type Rect = { name: string, x: number, z: number, hx: number, hz: number }

-- The drop-off pad is left out: cars stop on it, and Entrance.spec holds it to 0.55 off the ground.
-- Upright bounds of everything at the entrance a car could hit: solid, and between the road and the car's roof.
local function obstacles(): { Rect }
	local out: { Rect } = {}
	local function add(p: Entrance.Piece, ox: number, oy: number, oz: number)
		local x0, x1, y0, y1, z0, z1 = Entrance.bounds(p)
		local x, z = ox + (x0 + x1) / 2, oz + (z0 + z1) / 2
		local ground = Heightmap.height(x, z)
		if oy + y1 > ground + 0.5 and oy + y0 < ground + CAR_TALL then
			table.insert(out, { name = p.name, x = x, z = z, hx = (x1 - x0) / 2, hz = (z1 - z0) / 2 })
		end
	end
	local gate = Sites.GATE
	local y = Heightmap.height(gate.x, gate.z)
	for _, group in { Entrance.archParts(), Entrance.signParts() } do
		for _, p in group do
			add(p, gate.x, y, gate.z)
		end
	end
	local post, boards = Entrance.baySignParts()
	for _, group in
		{
			Entrance.westWingParts(),
			Entrance.islandParts(),
			Entrance.curbParts(),
			Entrance.bayFenceParts(),
			{ post },
			boards,
		}
	do
		for _, p in group do
			add(p, 0, 0, 0)
		end
	end
	local booth = Scale.BUILDINGS.gatehouse
	table.insert(out, {
		name = "Gatehouse",
		x = Entrance.GATEHOUSE_X,
		z = gate.z,
		hx = booth.depth / 2 + Scale.WALL,
		hz = booth.width / 2 + Scale.WALL + 2, -- and its counter
	})
	return out
end

describe("Arrival cars at the entrance", function()
	it("pass every solid part with room to spare the whole way in and out", function()
		local parts = obstacles()
		expect(#parts > 20).toBe(true)
		for _, lane in LANES do
			local first, last = Cars.span(lane)
			for at = first, last, 1 do
				local front, back = Cars.axles(lane, at)
				local cx, cz = (front.x + back.x) / 2, (front.z + back.z) / 2
				local d = math.sqrt((front.x - back.x) ^ 2 + (front.z - back.z) ^ 2)
				local dx, dz = (front.x - back.x) / d, (front.z - back.z) / d
				local near = {}
				for _, r in parts do
					if math.abs(cx - r.x) < r.hx + Cars.LENGTH and math.abs(cz - r.z) < r.hz + Cars.LENGTH then
						table.insert(near, r)
					end
				end
				for i = 0, 11 do
					for k = 0, 6 do
						local along = Cars.LENGTH * (i / 11 - 0.5)
						local side = Cars.WIDTH * (k / 6 - 0.5)
						local x, z = cx + along * dx - side * dz, cz + along * dz + side * dx
						for _, r in near do
							local gap = math.max(math.abs(x - r.x) - r.hx, math.abs(z - r.z) - r.hz)
							if gap < CLEAR then
								error(`a car in {lane} at {at} comes {gap} off {r.name} at ({r.x}, {r.z})`)
							end
						end
					end
				end
			end
		end
	end)

	it("leave the kerb's standing spots and the get-out spot clear", function()
		local spots = table.clone(Cars.KERB)
		table.insert(spots, Cars.GET_OUT)
		for _, r in obstacles() do
			for _, s in spots do
				local gap = math.max(math.abs(s.x - r.x) - r.hx, math.abs(s.z - r.z) - r.hz)
				if gap < 1 then
					error(`{r.name} comes {gap} off a camper's spot at ({s.x}, {s.z})`)
				end
			end
		end
	end)
end)
