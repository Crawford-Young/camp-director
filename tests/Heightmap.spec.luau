--!strict
-- Terrain follows Gemini's reviewed layout dataset (valley_sites.json), embedded as literals (no JSON read: CI has no
-- docs folder). Cross-site properties the dataset itself violates are not asserted: see the skip rules inline.
local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Paths = require("../src/shared/Paths")
local Sites = require("../src/shared/Sites")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- sites[]: id, x, z, y, w, d, kind.
local SITES: { { any } } = {
	{ "entrance_arch", 0, 235, 14, 38, 18, "landmark" },
	{ "parking_bay", 42, 212, 15, 22, 28, "road" },
	{ "welcome_bridge", -26.5, 112.5, 18, 16, 10, "bridge" },
	{ "flagpole_green", 0, 150, 18, 46, 34, "hub" },
	{ "camp_office", 44, 142, 18.5, 32, 24, "building" },
	{ "mess_hall", 7, 77.1, 21, 61, 47.8, "building" },
	{ "arts_crafts", 74, 88, 21, 28, 22, "activity" },
	{ "snack_shack", -40, 98, 19.5, 18, 16, "activity" },
	{ "soccer_pitch", -168, 118, 18, 92, 62, "court" },
	{ "basketball_pavilion", -82, 118, 18, 54, 84, "court" },
	{ "tennis_court", -142, 45, 18, 44, 72, "court" },
	{ "campfire_ring", 0, -33, 18.5, 60, 60, "activity" },
	{ "waterfront_dock", -75.5, -55, 17, 63, 66, "water" },
	{ "high_dive", -172, -61.25, 16, 28, 22.5, "water" },
	{ "water_blob", -131.5, -53, 16, 23, 50, "water" },
	{ "waterslide", -124, -129, 20, 76, 56, "water" },
	{ "lodge_1", 70, 42, 26, 38, 28, "lodge" },
	{ "lodge_2", 112, 32, 26, 38, 28, "lodge" },
	{ "washhouse", 82, 2, 26, 22, 18, "building" },
	{ "lodge_3", 66, -32, 26, 38, 28, "lodge" },
	{ "lodge_4", 112, -40, 26, 38, 28, "lodge" },
	{ "stair_a", 132, 12, 33, 24, 12, "stair" },
	{ "cabin_1", 156, 40, 40, 22, 20, "cabin" },
	{ "cabin_2", 168, 8, 40, 22, 20, "cabin" },
	{ "cabin_3", 158, -24, 40, 22, 20, "cabin" },
	{ "hammocks", 142, 68, 38, 26, 22, "activity" },
	{ "archery", 88, -105, 32, 34, 54, "activity" },
	{ "stair_b", 54, -148, 35, 22, 12, "stair" },
	{ "cabin_4", 86, -162, 42, 22, 20, "cabin" },
	{ "cabin_5", 118, -172, 42, 22, 20, "cabin" },
	{ "cabin_6", 94, -196, 42, 22, 20, "cabin" },
	{ "guitar_clearing", 52, -182, 40, 24, 22, "activity" },
	{ "stair_c", 92, -220, 50, 16, 22, "stair" },
	{ "cabin_7", 116, -236, 58, 22, 20, "cabin" },
	{ "cabin_8", 82, -252, 58, 22, 20, "cabin" },
	{ "stargazing", 18, -282, 76, 30, 30, "activity" },
}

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

local LAKE_WATER_Y, LAKE_BED_Y = 16, 4
local LAKE_WATER_POLY: { { number } } = {
	{ -186, -125 },
	{ -145, -142 },
	{ -90, -138 },
	{ -55, -110 },
	{ -45, -60 },
	{ -45, -15 },
	{ -54, 6 },
	{ -85, 8 },
	{ -140, 4 },
	{ -182, -22 },
	{ -194, -75 },
}
local LAKE_BEACH_POLY: { { number } } = {
	{ -196, -135 },
	{ -150, -154 },
	{ -85, -152 },
	{ -42, -120 },
	{ -28, -65 },
	{ -30, -10 },
	{ -42, 18 },
	{ -82, 20 },
	{ -145, 16 },
	{ -195, -15 },
	{ -208, -75 },
}
local CREEK: { { number } } = {
	{ -12, -242 },
	{ -18, -195 },
	{ -34, -155 },
	{ -62, -128 },
	{ -55, -55 },
	{ -60, 9 },
	{ -60, 24 },
	{ -30, 48 },
	{ -26, 115 },
	{ -26, 182 },
	{ -28, 240 },
	{ -36, 358 },
}
local CREEK_HALF = 3 -- the creek's water reaches this far each side of its centreline

-- contours: label, y, lo, hi (from the label), polygon.
local CONTOURS: { { any } } = {
	{ "Outer Peaks (Y=90+)", 90, 999, { { -260, -360 }, { 260, -360 }, { 260, 360 }, { -260, 360 } } },
	{
		"Ridges & Forest (Y=60-85)",
		60,
		85,
		{ { -238, -338 }, { 238, -338 }, { 238, 300 }, { 160, 355 }, { -160, 355 }, { -238, 300 } },
	},
	{
		"Upper Terraces (Y=40-58)",
		40,
		58,
		{ { -215, -305 }, { 215, -305 }, { 215, 225 }, { 125, 345 }, { -125, 345 }, { -215, 225 } },
	},
	{
		"Terrace 1 & Mid Slopes (Y=25-35)",
		25,
		35,
		{ { -195, -245 }, { 165, -245 }, { 165, 190 }, { 95, 340 }, { -95, 340 }, { -195, 190 } },
	},
	{
		"Valley Floor & Meadow (Y=17-22)",
		17,
		22,
		{ { -190, -145 }, { 82, -145 }, { 82, 185 }, { 65, 355 }, { -65, 355 }, { -190, 185 } },
	},
	{ "Valley Mouth Apron (Y=14-16)", 14, 16, { { -58, 185 }, { 58, 185 }, { 58, 360 }, { -58, 360 } } },
}

type Poly = { { number } }

local function norm(id: string): string
	return (string.gsub(string.lower(id), "[_%.%s]", ""))
end

local function inPoly(poly: Poly, x: number, z: number): boolean
	local inside = false
	local j = #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
			inside = not inside
		end
		j = i
	end
	return inside
end

local function distSeg(px: number, pz: number, a: { number }, b: { number }): number
	local dx, dz = b[1] - a[1], b[2] - a[2]
	local len2 = dx * dx + dz * dz
	local t = if len2 == 0 then 0 else math.clamp(((px - a[1]) * dx + (pz - a[2]) * dz) / len2, 0, 1)
	return math.sqrt((px - a[1] - t * dx) ^ 2 + (pz - a[2] - t * dz) ^ 2)
end

-- Distance to a polyline, or to a closed polygon's edge when closed.
local function distLine(pts: Poly, x: number, z: number, closed: boolean): number
	local best = math.huge
	for i = 1, #pts - 1 do
		best = math.min(best, distSeg(x, z, pts[i], pts[i + 1]))
	end
	if closed then
		best = math.min(best, distSeg(x, z, pts[#pts], pts[1]))
	end
	return best
end

-- Distance from a point to a site's pad (bridges span the creek, unflattened), measured with the larger half extent so a quarter turn cannot matter.
local function padDistance(x: number, z: number): number
	local best = math.huge
	for _, r in SITES do
		if r[7] ~= "water" and r[7] ~= "bridge" then
			local half = math.max(r[5], r[6]) / 2
			local dx = math.max(math.abs(x - r[2]) - half, 0)
			local dz = math.max(math.abs(z - r[3]) - half, 0)
			best = math.min(best, math.sqrt(dx * dx + dz * dz))
		end
	end
	return best
end

local function samePoly(got: { { x: number, z: number } }, want: Poly)
	expect(#got).toBe(#want)
	for i, p in want do
		expect(got[i].x).toBe(p[1])
		expect(got[i].z).toBe(p[2])
	end
end

describe("Heightmap constants", function()
	it("covers the dataset's world bounds on the grid", function()
		expect(Heightmap.GRID).toBe(4)
		expect(Heightmap.X_HALF).toBe(260)
		expect(Heightmap.Z_MIN).toBe(-360)
		expect(Heightmap.Z_MAX).toBe(360)
		expect(Heightmap.X_HALF % Heightmap.GRID).toBe(0)
		expect(Heightmap.Z_MIN % Heightmap.GRID).toBe(0)
		expect(Heightmap.Z_MAX % Heightmap.GRID).toBe(0)
	end)

	it("transcribes the lake and the creek", function()
		expect(Heightmap.LAKE_WATER_Y).toBe(LAKE_WATER_Y)
		expect(Heightmap.LAKE_BED_Y).toBe(LAKE_BED_Y)
		samePoly(Heightmap.LAKE_WATER_POLY, LAKE_WATER_POLY)
		samePoly(Heightmap.LAKE_BEACH_POLY, LAKE_BEACH_POLY)
		samePoly(Heightmap.CREEK, CREEK)
	end)
end)

describe("Heightmap.noise", function()
	it("is deterministic, within [-1, 1] and differs between seeds", function()
		expect(Heightmap.noise(10.5, -3.25, 9)).toBe(Heightmap.noise(10.5, -3.25, 9))
		local differs = false
		for x = -200, 200, 40 do
			for z = -300, 300, 40 do
				local n = Heightmap.noise(x, z, 9)
				expect(n >= -1 and n <= 1).toBe(true)
				if n ~= Heightmap.noise(x, z, 10) then
					differs = true
				end
			end
		end
		expect(differs).toBe(true)
	end)
end)

describe("Heightmap.height", function()
	it("is flat at each non-water, non-bridge site's dataset y across its pad", function()
		local flats: { [string]: Sites.Site } = {}
		for _, s in Sites.flats() do
			flats[norm(s.id)] = s
		end
		for _, r in SITES do
			if r[7] ~= "water" and r[7] ~= "bridge" then
				local s: any = flats[norm(r[1])]
				if s == nil then
					error(`{r[1]} is not a flat`)
				end
				local hx, hz = s.w / 2, s.d / 2
				if math.abs(math.sin(s.yaw or 0)) > 0.7 then
					hx, hz = hz, hx
				end
				-- Open interior only: pads of different heights may share an edge,
				-- where a closed-rectangle sample would have to be both heights.
				local inset = 0.5
				local function samples(centre: number, half: number): { number }
					local lo, hi = centre - half + inset, centre + half - inset
					local out = {}
					local v = lo
					while v < hi do
						table.insert(out, v)
						v += 6
					end
					table.insert(out, hi)
					return out
				end
				local zs = samples(s.z, hz)
				for _, x in samples(s.x, hx) do
					for _, z in zs do
						local h = Heightmap.height(x, z)
						if math.abs(h - r[4]) > 0.1 then
							error(`{r[1]} height {h} at ({x}, {z}), dataset y {r[4]}`)
						end
					end
				end
			end
		end
	end)

	it("is deterministic", function()
		expect(Heightmap.height(-77.5, 31.25, 3)).toBe(Heightmap.height(-77.5, 31.25, 3))
	end)

	it("follows the contour bands away from pads, water and band edges, inside the fence", function()
		local checked = 0
		for x = -250, 250, 8 do
			for z = -350, 350, 8 do
				local innermost: { any }? = nil
				for _, c in CONTOURS do
					if inPoly(c[4], x, z) then
						innermost = c
					end
				end
				local skip = innermost == nil or not inPoly(FENCE, x, z) or padDistance(x, z) < 32
				if not skip then
					local c = innermost :: { any }
					-- the lake and beach have their own specs
					skip = inPoly(LAKE_BEACH_POLY, x, z)
						or distLine(LAKE_BEACH_POLY, x, z, true) < 24
						or distLine(CREEK, x, z, false) < 24
					for _, other in CONTOURS do
						if distLine(other[4], x, z, true) < 24 then
							skip = true
						end
					end
					if not skip then
						checked += 1
						local h = Heightmap.height(x, z)
						if h < c[2] - 1 or h > c[3] + 1 then
							error(`height {h} at ({x}, {z}) is outside {c[1]}`)
						end
					end
				end
			end
		end
		expect(checked > 200).toBe(true)
	end)

	it("puts noise only outside the boundary fence", function()
		local insideSame, outsideDiffers = true, 0
		for x = -250, 250, 10 do
			for z = -350, 350, 10 do
				if padDistance(x, z) > 24 then
					local d = distLine(FENCE, x, z, true)
					if d > 12 then
						local a, b = Heightmap.height(x, z, 1), Heightmap.height(x, z, 2)
						if inPoly(FENCE, x, z) then
							if a ~= b then
								insideSame = false
							end
						elseif a ~= b then
							outsideDiffers += 1
						end
					end
				end
			end
		end
		expect(insideSame).toBe(true)
		expect(outsideDiffers >= 20).toBe(true)
	end)
end)

describe("Heightmap lake", function()
	it("sinks below the water level inside the water polygon, reaching the bed depth in the middle", function()
		local lowest = math.huge
		local count = 0
		for x = -200, -40, 4 do
			for z = -145, 10, 4 do
				if
					inPoly(LAKE_WATER_POLY, x, z)
					and distLine(LAKE_WATER_POLY, x, z, true) >= 4
					and padDistance(x, z) > 2
				then
					count += 1
					local h = Heightmap.height(x, z)
					if not (h < LAKE_WATER_Y) then
						error(`lake bed {h} at ({x}, {z}) is not below {LAKE_WATER_Y}`)
					end
					lowest = math.min(lowest, h)
					expect(Heightmap.water(x, z)).toBe(LAKE_WATER_Y)
				end
			end
		end
		expect(count > 100).toBe(true)
		expect(lowest <= LAKE_BED_Y + 0.5).toBe(true)
		expect(lowest >= LAKE_BED_Y - 0.5).toBe(true)
	end)

	it("holds the beach between the polygons at 16 to 18, dry", function()
		local count = 0
		for x = -210, -26, 4 do
			for z = -156, 22, 4 do
				if
					inPoly(LAKE_BEACH_POLY, x, z)
					and not inPoly(LAKE_WATER_POLY, x, z)
					and distLine(LAKE_WATER_POLY, x, z, true) >= 3
					and padDistance(x, z) > 6
					and distLine(CREEK, x, z, false) > 14
				then
					count += 1
					local h = Heightmap.height(x, z)
					if h < LAKE_WATER_Y - 1 or h > 19 then
						error(`beach height {h} at ({x}, {z})`)
					end
					expect(Heightmap.water(x, z)).toBe(nil)
				end
			end
		end
		expect(count > 50).toBe(true)
	end)
end)

describe("Heightmap.water", function()
	it("keeps every non-water, non-bridge site's centre dry", function()
		for _, r in SITES do
			if r[7] ~= "water" and r[7] ~= "bridge" and Heightmap.water(r[2], r[3]) ~= nil then
				error(`{r[1]} is wet at its centre`)
			end
		end
	end)

	it(
		"runs a channel along the creek, wet throughout and never rising downstream, from about 60 to about 12",
		function()
			local prev = math.huge
			for i = 1, #CREEK - 1 do
				local a, b = CREEK[i], CREEK[i + 1]
				local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
				local steps = math.ceil(len / 2)
				for k = 0, steps - 1 do
					local x, z = a[1] + (b[1] - a[1]) * k / steps, a[2] + (b[2] - a[2]) * k / steps
					local w = Heightmap.water(x, z)
					if w == nil then
						error(`creek is dry at ({x}, {z})`)
					elseif w > prev + 0.05 then
						error(`creek rises to {w} from {prev} at ({x}, {z})`)
					end
					prev = w
				end
			end
			local head = Heightmap.water(CREEK[1][1], CREEK[1][2])
			local mouth = Heightmap.water(CREEK[#CREEK][1], CREEK[#CREEK][2])
			expect(head ~= nil and head >= 45 and head <= 75).toBe(true)
			expect(mouth ~= nil and mouth >= 8 and mouth <= 16).toBe(true)
		end
	)

	it("keeps every flattened pad off the creek's channel", function()
		for _, site in Sites.flats() do
			local hx, hz = Sites.halves(site)
			for i = 1, #CREEK - 1 do
				local a, b = CREEK[i], CREEK[i + 1]
				local steps = math.ceil(math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2))
				for k = 0, steps do
					local x, z = a[1] + (b[1] - a[1]) * k / steps, a[2] + (b[2] - a[2]) * k / steps
					local dx = math.max(math.abs(x - site.x) - hx, 0)
					local dz = math.max(math.abs(z - site.z) - hz, 0)
					if math.sqrt(dx * dx + dz * dz) < CREEK_HALF and not inPoly(LAKE_WATER_POLY, x, z) then
						error(`{site.id}'s pad reaches the creek channel at ({x}, {z})`)
					end
				end
			end
		end
	end)

	it("bridges every built path's creek crossing, and puts creek water under every bridge's middle", function()
		local bridges: { Sites.Site } = {}
		for _, s in Sites.all() do
			if s.kind == "bridge" then
				table.insert(bridges, s)
				if Heightmap.water(s.x, s.z) == nil then
					error(`{s.id} stands on dry ground at ({s.x}, {s.z})`)
				end
			end
		end
		expect(#bridges >= 1).toBe(true)
		local crossings = 0
		for _, s in Paths.BUILT do
			local dx, dz = s.b.x - s.a.x, s.b.z - s.a.z
			local n = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 0.5))
			for k = 0, n do
				local x, z = s.a.x + dx * k / n, s.a.z + dz * k / n
				if Heightmap.water(x, z) ~= nil and not inPoly(LAKE_WATER_POLY, x, z) then
					crossings += 1
					local covered = false
					for _, b in bridges do
						local hx, hz = Sites.halves(b)
						covered = covered or (math.abs(x - b.x) <= hx and math.abs(z - b.z) <= hz)
					end
					if not covered then
						error(`{s.kind} crosses creek water at ({x}, {z}) with no bridge`)
					end
				end
			end
		end
		expect(crossings > 0).toBe(true)
	end)

	it("is dry away from the lake and the creek", function()
		for x = -250, 250, 10 do
			for z = -350, 350, 10 do
				if
					not inPoly(LAKE_BEACH_POLY, x, z)
					and distLine(CREEK, x, z, false) > 30
					and distLine(LAKE_BEACH_POLY, x, z, true) > 8
				then
					if Heightmap.water(x, z) ~= nil then
						error(`unexpected water at ({x}, {z})`)
					end
				end
			end
		end
	end)
end)

describe("Heightmap door aprons", function()
	local function siteOf(id: string): Sites.Site
		for _, s in Sites.all() do
			if s.id == id then
				return s
			end
		end
		error(`no site {id}`)
	end

	it("holds every walk-in's door approach point at its pad height", function()
		expect(#Paths.DOORS).toBe(16)
		for _, d in Paths.DOORS do
			local site = siteOf(d.id)
			local h = Heightmap.height(d.approach.x, d.approach.z)
			if math.abs(h - site.y) > 0.75 then
				error(`{d.id}'s approach is at {h}, its pad at {site.y}`)
			end
		end
	end)

	-- A stub to a pad on another terrace too close for the walk grade is a flight from pad height to pad height that
	-- fits Scale's rise and tread (Greybox.stairs) in its run.
	it("climbs a door stub's flight from one pad's height to another's within its run", function()
		local flights = {}
		for _, d in Paths.DOORS do
			for _, l in d.segments do
				if l.kind == "stairs" then
					flights[d.id] = true
					local ya, yb = Heightmap.height(l.a.x, l.a.z), Heightmap.height(l.b.x, l.b.z)
					expect(ya).toBeCloseTo(siteOf(d.id).y, 1e-6)
					local _, run = Greybox.stairs(math.abs(yb - ya))
					local len = math.sqrt((l.b.x - l.a.x) ^ 2 + (l.b.z - l.a.z) ^ 2)
					if run > len + 1e-6 then
						error(`{d.id}'s door flight needs {run} of run and has {len}`)
					end
					local onPad = false
					for _, s in Sites.flats() do
						local hx, hz = Sites.halves(s)
						if
							s.id ~= d.id
							and math.abs(l.b.x - s.x) <= hx
							and math.abs(l.b.z - s.z) <= hz
							and math.abs(yb - s.y) < 1e-6
						then
							onPad = true
						end
					end
					expect(onPad).toBe(true)
				end
			end
		end
		expect(flights.lodge_2).toBe(true)
		expect(flights.cabin_8).toBe(true)
	end)

	it("keeps every door stub at the walk grade beyond the apron", function()
		for _, d in Paths.DOORS do
			local site = siteOf(d.id)
			-- The apron: the pad's width on the door side, from the pad out to the approach point.
			local fx, fz = d.approach.x - site.x, d.approach.z - site.z
			local reach = math.sqrt(fx * fx + fz * fz)
			fx, fz = fx / reach, fz / reach
			local hx, hz = Sites.halves(site)
			local halfWidth = math.abs(fz) * hx + math.abs(fx) * hz
			local function inApron(x: number, z: number): boolean
				local along = (x - site.x) * fx + (z - site.z) * fz
				local across = math.abs((x - site.x) * fz - (z - site.z) * fx)
				return along <= reach + 0.01 and across <= halfWidth
			end
			for _, l in d.segments do
				if l.kind == "stairs" then
					continue
				end
				local dx, dz = l.b.x - l.a.x, l.b.z - l.a.z
				local len = math.sqrt(dx * dx + dz * dz)
				local n = math.max(1, math.ceil(len))
				for k = 0, n - 1 do
					local x0, z0 = l.a.x + dx * k / n, l.a.z + dz * k / n
					local x1, z1 = l.a.x + dx * (k + 1) / n, l.a.z + dz * (k + 1) / n
					if not (inApron(x0, z0) and inApron(x1, z1)) then
						local grade = math.abs(Heightmap.height(x1, z1) - Heightmap.height(x0, z0)) / (len / n)
						if grade > 0.35 + 1e-6 then
							error(`{d.id}'s door stub climbs {grade} at ({x0}, {z0})`)
						end
					end
				end
			end
		end
	end)
end)

describe("Heightmap.material", function()
	it("is sand at the lake bed and the mouth, grass on the meadow, rock on the peaks", function()
		expect(Heightmap.material(4)).toBe("Sand")
		expect(Heightmap.material(14)).toBe("Sand")
		expect(Heightmap.material(20)).toBe("Grass")
		expect(Heightmap.material(30)).toBe("Grass")
		expect(Heightmap.material(95)).toBe("Rock")
	end)
end)

describe("Heightmap inflow waterfall & river", function()
	it("keeps the plunge pool deep and wet at the base of the headwall", function()
		local pool = Heightmap.PLUNGE_POOL
		expect(Heightmap.height(pool.x, pool.z) <= pool.bedY + 0.5).toBe(true)
		expect(Heightmap.water(pool.x, pool.z)).toBe(pool.waterY)
	end)

	it("keeps every 4-stud column within 4 of the inflow centerline continuously wet and deep", function()
		local checked = 0
		for i = 1, 3 do
			local a, b = CREEK[i], CREEK[i + 1]
			local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
			local steps = math.ceil(len / 4)
			for k = 0, steps do
				local x, z = a[1] + (b[1] - a[1]) * k / steps, a[2] + (b[2] - a[2]) * k / steps
				for _, ox in { -4, 0, 4 } do
					local gx = math.floor((x + ox) / 4) * 4 + 2
					local gz = math.floor(z / 4) * 4 + 2
					local w = Heightmap.water(gx, gz)
					if w == nil then
						error(`inflow column ({gx}, {gz}) is dry`)
					end
					local depth = w - Heightmap.height(gx, gz)
					if depth < 2.0 and not inPoly(LAKE_WATER_POLY, gx, gz) then
						error(`inflow column ({gx}, {gz}) is too shallow ({depth})`)
					end
					checked += 1
				end
			end
		end
		expect(checked > 60).toBe(true)
	end)

	it("exposes monotonic inflowSamples ending at LAKE_WATER_Y", function()
		local samples = Heightmap.inflowSamples(8)
		expect(#samples >= 10).toBe(true)
		local prev = math.huge
		for _, s in samples do
			expect(s.waterY <= prev + 1e-6).toBe(true)
			expect(s.half >= 9).toBe(true)
			prev = s.waterY
		end
		expect(samples[#samples].waterY).toBe(LAKE_WATER_Y)
	end)

	it(
		"keeps MID_POOL flat and wet, flags steep drops with isCascade, and raises snow-line peaks outside the fence",
		function()
			local mp = Heightmap.MID_POOL
			expect(Heightmap.water((mp.ax + mp.bx) / 2, (mp.az + mp.bz) / 2)).toBe(mp.waterY)
			expect(Heightmap.isCascade(-15, -216)).toBe(true)
			expect(Heightmap.isCascade(-48, -141)).toBe(true)
			expect(Heightmap.isCascade(-12, -242)).toBe(false)
			expect(Heightmap.isCascade(-26, -176)).toBe(false)
			local peak = 0
			for x = -256, 256, 16 do
				for z = -356, 356, 16 do
					peak = math.max(peak, Heightmap.height(x, z))
				end
			end
			expect(peak > 135).toBe(true)
		end
	)
end)
