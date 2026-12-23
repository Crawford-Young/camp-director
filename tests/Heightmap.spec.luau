--!strict
-- Terrain follows Gemini's reviewed layout dataset (valley_sites.json), embedded as literals (no JSON read: CI has no
-- docs folder). Cross-site properties the dataset itself violates are not asserted: see the skip rules inline.
local roblox = require("@lune/roblox")

local Greybox = require("../src/shared/Greybox")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local HidingSpots = require("../src/shared/HidingSpots")
local MissingRules = require("../src/shared/MissingRules")
local Paths = require("../src/shared/Paths")
local Routes = require("../src/shared/Routes")
local Sites = require("../src/shared/Sites")
local plain = require("./plain")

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

	it("raises snow-line peaks outside the fence", function()
		local peak = 0
		for x = -256, 256, 16 do
			for z = -356, 356, 16 do
				peak = math.max(peak, Heightmap.height(x, z))
			end
		end
		expect(peak > 135).toBe(true)
	end)
end)

-- The river as TerrainBuilder builds it: every column of the grid, read through Heightmap.column.
describe("Heightmap river as built", function()
	local G = Heightmap.GRID
	local NX, NZ = 2 * Heightmap.X_HALF // G, (Heightmap.Z_MAX - Heightmap.Z_MIN) // G
	local FREEBOARD = 0.5 -- a surface may stand this far above dry ground beside it: an eighth of a voxel
	local LEVEL = 1 -- and this far above the water beside it, away from a waterfall
	local SHORE_EXPOSED = 1.6 -- the lake's and the outlet's flat shores, unchanged by the river

	local columns: { { Heightmap.Column } } = {}
	for i = 1, NX do
		columns[i] = {}
		for k = 1, NZ do
			columns[i][k] = Heightmap.column(-Heightmap.X_HALF + (i - 0.5) * G, Heightmap.Z_MIN + (k - 0.5) * G)
		end
	end
	local function centre(i: number, k: number): (number, number)
		return -Heightmap.X_HALF + (i - 0.5) * G, Heightmap.Z_MIN + (k - 0.5) * G
	end
	local function indexAt(x: number, z: number): (number, number)
		return (x + Heightmap.X_HALF) // G + 1, (z - Heightmap.Z_MIN) // G + 1
	end
	-- The drawn ground: straight between column centres.
	local function builtGround(x: number, z: number): number
		local u, v = (x + Heightmap.X_HALF) / G + 0.5, (z - Heightmap.Z_MIN) / G + 0.5
		local i, k = math.floor(u), math.floor(v)
		local fx, fz = u - i, v - k
		return (1 - fx) * ((1 - fz) * columns[i][k].ground + fz * columns[i][k + 1].ground)
			+ fx * ((1 - fz) * columns[i + 1][k].ground + fz * columns[i + 1][k + 1].ground)
	end
	-- Whether the face at (x, z) between two wet columns, the upper one at `surface`, is part of a waterfall.
	local function atFall(x: number, z: number, surface: number): boolean
		for _, f in Heightmap.FALLS do
			local dx, dz = f.foot.x - f.top.x, f.foot.z - f.top.z
			local run = math.sqrt(dx * dx + dz * dz)
			local t = ((x - f.top.x) * dx + (z - f.top.z) * dz) / run
			local off = math.abs((x - f.top.x) * dz - (z - f.top.z) * dx) / run
			if t >= -G and t <= run + G and off <= f.width / 2 + G / 2 and math.abs(surface - f.top.y) < 0.01 then
				return true
			end
		end
		return false
	end

	it("holds every river surface in: level water, higher ground or a waterfall on each side", function()
		local worst, at, faces = 0, "", 0
		for i = 2, NX - 1 do
			for k = 2, NZ - 1 do
				local surface = columns[i][k].water
				if surface then
					local x, z = centre(i, k)
					for _, step in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
						local beside = columns[i + step[1]][k + step[2]]
						local river = surface > LAKE_WATER_Y and z < Heightmap.CREEK[4].z
						local falling = beside.water ~= nil
							and atFall(x + step[1] * G / 2, z + step[2] * G / 2, surface)
						local over = surface - math.max(beside.ground, beside.water or -math.huge)
						local allowed = if falling
							then math.huge
							elseif not river then SHORE_EXPOSED
							elseif beside.water then LEVEL
							else FREEBOARD
						faces += 1
						if over > allowed and over > worst then
							worst, at = over, `({x}, {z}) stands {over} above the {step[1]}, {step[2]} side`
						end
					end
				end
			end
		end
		expect(faces > 1000).toBe(true)
		if worst > 0 then
			error(`the water at {at}`)
		end
	end)

	it("runs unbroken from the headwall to the lake", function()
		local queue, seen, reached = {}, {}, false
		local function push(i: number, k: number)
			local column = columns[i] and columns[i][k]
			if column and column.water and not seen[i * NZ + k] then
				seen[i * NZ + k] = true
				table.insert(queue, { i, k })
			end
		end
		-- Upstream end: the highest water north of the creek's first point.
		local top, ti, tk = -math.huge, 0, 0
		for i = 1, NX do
			for k = 1, NZ do
				local water = columns[i][k].water
				if water and water > top then
					top, ti, tk = water, i, k
				end
			end
		end
		expect(top >= 65).toBe(true) -- on the headwall, whose foot is at 50
		push(ti, tk)
		while #queue > 0 do
			local at = table.remove(queue) :: { number }
			local i, k = at[1], at[2]
			local water = columns[i][k].water :: number
			if water == LAKE_WATER_Y and inPoly(LAKE_WATER_POLY, centre(i, k)) then
				reached = true
				break
			end
			for _, step in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local beside = columns[i + step[1]] and columns[i + step[1]][k + step[2]]
				if beside and beside.water and beside.water <= water then
					push(i + step[1], k + step[2])
				end
			end
		end
		expect(reached).toBe(true)
	end)

	it("is drawn straight between its columns", function()
		for _, p in { { -14.3, -240.1 }, { 3.7, -221.9 }, { 101.2, 45.6 } } do
			expect(Heightmap.drawn(p[1], p[2])).toBeCloseTo(builtGround(p[1], p[2]))
		end
	end)

	it("hangs every waterfall from water to lower water, over the ground between", function()
		expect(#Heightmap.FALLS >= 2).toBe(true)
		for _, f in Heightmap.FALLS do
			for _, finish in { f.top, f.foot } do
				local i, k = indexAt(finish.x, finish.z)
				local water = columns[i][k].water
				if water == nil or math.abs(water - finish.y) > 0.01 then
					error(`{f.name} ends at {finish.x}, {finish.y}, {finish.z} over {water or "dry ground"}`)
				end
			end
			expect(f.top.y - f.foot.y > LEVEL).toBe(true)
			for n = 0, 16 do
				local x, y, z = Heightmap.fallPoint(f, n / 16)
				local over = builtGround(x, z) - y
				if over > 0 then
					error(`{f.name} runs {over} under the ground at {x}, {z}`)
				end
			end
		end
	end)

	it("wets no path, stair, pad, prop or lot, and leaves the ground there to its own profile", function()
		local raster =
			Paths.raster({ size = G, xHalf = Heightmap.X_HALF, zMin = Heightmap.Z_MIN, zMax = Heightmap.Z_MAX })
		for i = 1, NX do
			for k = 1, NZ do
				local x, z = centre(i, k)
				if columns[i][k].bank and raster[Paths.columnKey(i, k)] then
					error(`river bank on the network at {x}, {z}`)
				end
			end
		end
		for _, site in Sites.all() do
			local hx, hz = Sites.halves(site)
			for x = site.x - hx, site.x + hx, G / 2 do
				for z = site.z - hz, site.z + hz, G / 2 do
					if Heightmap.column(x, z).bank then
						error(`river bank on {site.id} at {x}, {z}`)
					end
				end
			end
		end
	end)
end)

-- The valley as TerrainBuilder writes it: Heightmap.columns' grid.
describe("Heightmap terrain as built", function()
	local G = Heightmap.GRID
	local NX, NZ = 2 * Heightmap.X_HALF // G, (Heightmap.Z_MAX - Heightmap.Z_MIN) // G
	local STEEP = 0.72 -- rise per run
	local PASS = 168 -- the county road's way out, each side of x = 0
	local built = Heightmap.columns()

	local function centre(i: number, k: number): (number, number)
		return -Heightmap.X_HALF + (i - 0.5) * G, Heightmap.Z_MIN + (k - 0.5) * G
	end
	-- The drawn ground: straight between column centres.
	local function ground(x: number, z: number): number
		local u, v = (x + Heightmap.X_HALF) / G + 0.5, (z - Heightmap.Z_MIN) / G + 0.5
		local i, k = math.clamp(math.floor(u), 1, NX - 1), math.clamp(math.floor(v), 1, NZ - 1)
		local fx, fz = u - i, v - k
		return (1 - fx) * ((1 - fz) * built.heights[i][k] + fz * built.heights[i][k + 1])
			+ fx * ((1 - fz) * built.heights[i + 1][k] + fz * built.heights[i + 1][k + 1])
	end
	local function steepness(i: number, k: number): number
		local h = built.heights
		return math.max(math.abs(h[i + 1][k] - h[i - 1][k]), math.abs(h[i][k + 1] - h[i][k - 1])) / (2 * G)
	end

	local flatById: { [string]: any } = {}
	for _, site in Sites.flats() do
		flatById[site.id] = site
	end
	local function onPad(x: number, z: number): boolean
		for _, site in Sites.flats() do
			local hx, hz = Sites.halves(site)
			if math.abs(x - site.x) <= hx and math.abs(z - site.z) <= hz then
				return true
			end
		end
		for _, door in Paths.DOORS do
			local site = flatById[door.id]
			local hx, hz = Sites.halves(site)
			local ax, az = door.approach.x - site.x, door.approach.z - site.z
			local dx, dz = x - site.x, z - site.z
			-- out: how far on the door's side; off: how far across its front
			local out, off, reach, half
			if math.abs(az) >= math.abs(ax) then
				out, off, reach, half = dz * math.sign(az), dx, math.abs(az), hx
			else
				out, off, reach, half = dx * math.sign(ax), dz, math.abs(ax), hz
			end
			if out > 0 and out <= reach + 1 and math.abs(off) <= half then
				return true
			end
		end
		return false
	end

	it("writes every column's own ground and water", function()
		expect(#built.heights).toBe(NX)
		for i = 1, NX do
			expect(#built.heights[i]).toBe(NZ)
			for k = 1, NZ do
				local column = Heightmap.column(centre(i, k))
				expect(built.heights[i][k]).toBe(column.ground)
				expect(built.waters[i][k]).toBe(column.water or false)
			end
		end
	end)

	it("bares steep ground's rock, but never a path's, a pad's, the river's, the creek's or a bed's", function()
		local raster =
			Paths.raster({ size = G, xHalf = Heightmap.X_HALF, zMin = Heightmap.Z_MIN, zMax = Heightmap.Z_MAX })
		local bared = 0
		for i = 1, NX do
			for k = 1, NZ do
				local x, z = centre(i, k)
				local column = Heightmap.column(x, z)
				local kind = if column.water then nil else raster[Paths.columnKey(i, k)]
				local own = if kind then Paths.MATERIAL[kind] else column.bank or Heightmap.material(column.ground)
				local kept = kind ~= nil
					or column.water ~= nil
					or column.bank ~= nil
					or onPad(x, z)
					or distLine(CREEK, x, z, false) < 9
				local steep = i > 1 and i < NX and k > 1 and k < NZ and steepness(i, k) > STEEP
				local got = built.topsoils[i][k]
				if kept or not steep then
					if got ~= own then
						error(`{got} instead of {own} at ({x}, {z})`)
					end
				elseif got ~= "Rock" and got ~= "Slate" and got ~= "Snow" then
					error(`{got} on the cliff at ({x}, {z})`)
				elseif got ~= own then
					bared += 1
				end
			end
		end
		expect(bared > 100).toBe(true)
	end)

	it("uses only materials that exist, each with a colour, and colours only what Terrain can", function()
		-- What Terrain:SetMaterialColor takes: every terrain material but Air and Water.
		local colourable = "Asphalt Basalt Brick Cobblestone Concrete CrackedLava Glacier Grass Ground Ice LeafyGrass "
			.. "Limestone Mud Pavement Rock Salt Sand Sandstone Slate Snow WoodPlanks"
		local allowed = {}
		for _, name in string.split(colourable, " ") do
			allowed[name] = true
		end
		for name, colour in Heightmap.PALETTE do
			expect(allowed[name]).toBe(true)
			expect((roblox.Enum :: any).Material[name].Name).toBe(name)
			expect(#colour).toBe(3)
			for _, part in colour do
				expect(part >= 0 and part <= 255 and part % 1 == 0).toBe(true)
			end
		end
		for _, row in built.topsoils do
			for _, name in row do
				if Heightmap.PALETTE[name] == nil then
					error(`{name} has no colour`)
				end
			end
		end
	end)

	it("tells a footpath from the grass and the bare rock beside it by lightness alone", function()
		local function luminance(name: string): number
			local out = 0
			for i, weight in { 0.2126, 0.7152, 0.0722 } do
				out += weight * (Heightmap.PALETTE[name][i] / 255) ^ 2.2
			end
			return out + 0.05
		end
		for _, beside in { "Grass", "LeafyGrass", "Rock" } do
			local a, b = luminance(Paths.MATERIAL.path), luminance(beside)
			expect(math.max(a, b) / math.min(a, b) >= 1.4).toBe(true)
		end
	end)

	it("rings the valley with snow-capped mountains, open where the county road leaves", function()
		local camp = 0 -- the highest ground inside the fence
		for i = 1, NX do
			for k = 1, NZ do
				if inPoly(FENCE, centre(i, k)) then
					camp = math.max(camp, built.heights[i][k])
				end
			end
		end
		local peaks = { 0, 0, 0 }
		for i = 1, NX do
			for k = 1, NZ do
				local x, z = centre(i, k)
				local h = built.heights[i][k]
				if (i == 1 or i == NX or k == 1 or k == NZ) and (z < 200 or math.abs(x) > PASS) and h <= camp then
					error(`the ring is only {h} high at ({x}, {z}), under the camp's {camp}`)
				end
				local side = if x < -200 then 1 elseif x > 200 then 2 elseif z < -320 then 3 else nil
				if side and built.topsoils[i][k] == "Snow" then
					peaks[side] += 1
				end
			end
		end
		for _, count in peaks do
			expect(count > 50).toBe(true)
		end
		for z = 236, Heightmap.Z_MAX - 2, 4 do
			for x = -12, 12, 4 do
				if ground(x, z) > ground(0, z) + 6 then
					error(`the road is {ground(x, z) - ground(0, z)} higher at ({x}, {z}) than in its middle`)
				end
			end
		end
	end)

	it("keeps the ground at every landmark walkable", function()
		for _, l in Sites.LANDMARKS do
			for a = 0, 7 do
				local x, z = l.x + 3 * math.cos(a * math.pi / 4), l.z + 3 * math.sin(a * math.pi / 4)
				if math.abs(ground(x, z) - ground(l.x, l.z)) / 3 > 1.1 then
					error(`{l.id} stands on a cliff`)
				end
			end
		end
	end)

	it("keeps the walk out to every hideout off the mountains' slopes", function()
		for _, id in Routes.STOP_IDS do
			local start = Routes.stop(id)
			for _, h in HidingSpots.spots() do
				local route = MissingRules.walkOut(start.x, start.z, h)
				for n = 2, #route do
					local a, b = route[n - 1], route[n]
					local run = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
					local steps = math.max(1, math.ceil(run / 0.5))
					for s = 1, steps do
						local x, z = a.x + (b.x - a.x) * s / steps, a.z + (b.z - a.z) * s / steps
						if run > 0 and not inPoly(FENCE, x, z) then
							local px, pz = a.x + (b.x - a.x) * (s - 1) / steps, a.z + (b.z - a.z) * (s - 1) / steps
							local grade = math.abs(ground(x, z) - ground(px, pz)) / (run / steps)
							if grade > 1.1 then
								error(`{id} -> {h.x}, {h.z} climbs {grade} at ({x}, {z})`)
							end
						end
					end
				end
			end
		end
	end)
end)

describe("Heightmap.edgeWalls", function()
	local JUMP = 30 -- well over a jump, from the highest ground beside the wall
	local walls = Heightmap.edgeWalls()

	local function solid(x: number, y: number, z: number): boolean
		for _, w in walls do
			if math.abs(x - w.x) <= w.sx / 2 and math.abs(y - w.y) <= w.sy / 2 and math.abs(z - w.z) <= w.sz / 2 then
				return true
			end
		end
		return false
	end

	it("closes the terrain's whole edge, from under the ground to out of reach", function()
		local function check(x: number, z: number, inX: number, inZ: number)
			local top = Heightmap.height(x - inX * 6, z - inZ * 6) + JUMP
			for y = -8, top, 2 do
				if not solid(x, y, z) then
					error(`a gap in the edge at ({x}, {y}, {z})`)
				end
			end
		end
		for x = -Heightmap.X_HALF, Heightmap.X_HALF, 2 do
			check(x, Heightmap.Z_MIN + 2, 0, -1)
			check(x, Heightmap.Z_MAX - 2, 0, 1)
		end
		for z = Heightmap.Z_MIN, Heightmap.Z_MAX, 2 do
			check(-Heightmap.X_HALF + 2, z, -1, 0)
			check(Heightmap.X_HALF - 2, z, 1, 0)
		end
	end)

	it("stands clear of the camp, the waiting cars and the hideouts", function()
		local function clear(what: string, x: number, z: number, reach: number)
			for dx = -reach, reach, reach do
				for dz = -reach, reach, reach do
					if solid(x + dx, Heightmap.height(x, z) + 3, z + dz) then
						error(`{what} is in the wall`)
					end
				end
			end
		end
		for _, p in Sites.CAR_QUEUE do
			clear("a car", p.x, p.z, 12)
		end
		for _, p in HidingSpots.spots() do
			clear("a hideout", p.x, p.z, 12)
		end
		for _, p in FENCE do
			clear("the fence", p[1], p[2], 12)
		end
	end)
end)

-- height, water and inflowBank ask what is near once per square of ground and leave the rest out.
describe("Heightmap's shortcuts", function()
	local slow = plain("Heightmap", "ROUND", "math.huge") -- leaves nothing out
	-- Asks anew all but at the point itself, so a shortcut that forgets how wide a square is shows.
	local fine = plain("Heightmap", "CELL", "1 / 8")
	local SQUARE = 8 -- its CELL

	-- A point in every square of the map and of a border round it, somewhere else in each: `at` picks among the
	-- square's corners, where a shortcut that looks too near shows first, and points inside.
	local AT = { { 0, 0 }, { 7.99, 7.99 }, { 0.01, 7.99 }, { 7.99, 0.01 }, { 4, 4 }, { 1.3, 5.9 }, { 6.1, 2.7 } }
	local function everySquare(first: number, body: (x: number, z: number) -> ())
		local at = first
		for x = -Heightmap.X_HALF - 5 * SQUARE, Heightmap.X_HALF + 4 * SQUARE, SQUARE do
			for z = Heightmap.Z_MIN - 5 * SQUARE, Heightmap.Z_MAX + 4 * SQUARE, SQUARE do
				local p = AT[at % #AT + 1]
				at += 1
				body((x // SQUARE) * SQUARE + p[1], (z // SQUARE) * SQUARE + p[2])
			end
		end
	end

	it("change nothing: the same heights, water and banks as looking at everything everywhere", function()
		for first = 0, 1 do
			everySquare(first, function(x: number, z: number)
				for _, name in { "height", "water", "inflowBank" } do
					local quick = (Heightmap :: any)[name](x, z)
					for _, copy in { slow, fine } do
						local full = copy[name](x, z)
						if quick ~= full then
							error(`{name} at {x}, {z} is {quick}, not {full}`)
						end
					end
				end
			end)
		end
	end)

	it("hold for another seed's hills", function()
		everySquare(3, function(x: number, z: number)
			expect(Heightmap.height(x, z, 5)).toBe(slow.height(x, z, 5))
		end)
	end)

	it("draw the ground from the heights, the first time and the next", function()
		local function middle(at: number): number
			return (at + 0.5) * Heightmap.GRID
		end
		for _ = 1, 2 do
			for n = 0, 2000 do
				local x, z = (n * 37.7) % 540 - 270, (n * 91.3) % 740 - 370
				local i, k = math.floor(x / Heightmap.GRID - 0.5), math.floor(z / Heightmap.GRID - 0.5)
				local fx, fz = (x - middle(i)) / Heightmap.GRID, (z - middle(k)) / Heightmap.GRID
				local west = (1 - fz) * slow.height(middle(i), middle(k)) + fz * slow.height(middle(i), middle(k + 1))
				local east = (1 - fz) * slow.height(middle(i + 1), middle(k))
					+ fz * slow.height(middle(i + 1), middle(k + 1))
				expect(Heightmap.drawn(x, z)).toBeCloseTo((1 - fx) * west + fx * east)
			end
		end
	end)
end)
