--!strict
-- Where tools/look's pictures are taken from: a player's own camera, worked out from the camp's own modules, so a view
-- moves with the thing it shows.

local Heightmap = require("../../src/shared/Heightmap")
local Outfits = require("../../src/shared/Outfits")
local Paths = require("../../src/shared/Paths")
local Sites = require("../../src/shared/Sites")
local Treads = require("../../src/shared/Treads")
local Waterfront = require("../../src/shared/Waterfront")

type Point = { x: number, z: number }
-- `head` is the player's, for a view a player has.
export type View = { name: string, title: string, head: { number }?, from: { number }, to: { number } }
export type Solid = { size: { number }, cframe: { number }, transparency: number }

local Views = {}

Views.EYE = 5 -- a player's eyes over their feet
local BACK, UP = 12.5, 4 -- where Roblox's camera follows from: behind the head and a little over it

local function floor(p: Point): number
	return math.max(Treads.height(p.x, p.z) or Heightmap.height(p.x, p.z), Heightmap.water(p.x, p.z) or -math.huge)
end

Views.floor = floor -- what stands on a spot: a step, the ground or the water

-- The camera behind a player standing at `p` (on `y`, or whatever is underfoot) who faces `look`.
local function behind(name: string, title: string, p: Point, look: Point, lookY: number?, y: number?): View
	local feet = y or floor(p)
	local dx, dz = look.x - p.x, look.z - p.z
	local length = math.sqrt(dx * dx + dz * dz)
	local x, z = p.x - dx / length * BACK, p.z - dz / length * BACK
	local over = math.max(feet, floor({ x = x, z = z }))
	return {
		name = name,
		title = title,
		head = { p.x, feet + Views.EYE, p.z },
		from = { x, over + Views.EYE + UP, z },
		to = { look.x, lookY or floor(look) + Views.EYE, look.z },
	}
end

-- How far along the way from `a` to `b` (0 to 1) it goes into a part's box; nil if it misses, or starts inside.
local function enters(a: { number }, b: { number }, part: Solid): number?
	local c = part.cframe
	local first, last = -math.huge, math.huge
	for axis = 1, 3 do
		local x, y, z = c[3 + axis], c[6 + axis], c[9 + axis]
		local start = (a[1] - c[1]) * x + (a[2] - c[2]) * y + (a[3] - c[3]) * z
		local way = (b[1] - a[1]) * x + (b[2] - a[2]) * y + (b[3] - a[3]) * z
		local half = part.size[axis] / 2
		if math.abs(way) < 1e-9 then
			if math.abs(start) > half then
				return nil
			end
		else
			local t0, t1 = (-half - start) / way, (half - start) / way
			first, last = math.max(first, math.min(t0, t1)), math.min(last, math.max(t0, t1))
		end
	end
	return if first >= 0 and first <= 1 and first < last then first else nil
end

-- The view with its camera brought in front of whatever stands between it and the player's head, as Roblox does.
function Views.clear(view: View, parts: { Solid }): View
	local head = view.head
	if not head then
		return view
	end
	local from, reach = view.from, 1
	for _, part in parts do
		local t = if part.transparency < 0.5 then enters(head, from, part) else nil
		reach = if t then math.min(reach, t) else reach
	end
	if reach == 1 then
		return view
	end
	local dx, dy, dz = from[1] - head[1], from[2] - head[2], from[3] - head[3]
	local t = math.max(0, reach - 0.5 / math.sqrt(dx * dx + dy * dy + dz * dz))
	local clear = table.clone(view)
	clear.from = { head[1] + dx * t, head[2] + dy * t, head[3] + dz * t }
	return clear
end

local function along(a: Point, b: Point, studs: number): Point
	local dx, dz = b.x - a.x, b.z - a.z
	local length = math.sqrt(dx * dx + dz * dz)
	return { x = a.x + dx / length * studs, z = a.z + dz / length * studs }
end

function Views.all(): { View }
	local gate, flag = Sites.GATE, Sites.FLAGPOLE
	local summit = Treads.FLIGHTS[1]
	for _, f in Treads.FLIGHTS do
		summit = if f.yHigh > summit.yHigh then f else summit
	end
	local deck = Treads.DECKS.welcome_bridge
	local blob, dock = nil :: Waterfront.Part?, nil :: Waterfront.Part?
	for _, p in Waterfront.PARTS do
		blob = if p.name == "LaunchPlatform" then p else blob
		dock = if p.name == "Arm" and (dock == nil or p.cx < dock.cx) then p else dock
	end
	assert(blob and dock, "the waterfront has no launch platform or dock")
	local shore = { x = -Heightmap.X_HALF * 0.77, z = blob.cz }
	local middle = floor(flag)
	return {
		behind("county-road", "County road, at the arch", { x = gate.x, z = gate.z + 70 }, gate, floor(gate) + 12),
		behind("arch", "Under the arch, into camp", gate, Paths.DROP_OFF),
		behind("flagpole-green", "Flagpole green, from the spawn", Sites.SPAWN, flag, floor(flag) + 8),
		behind(
			"stairs-foot",
			"Foot of the summit stairs",
			along(summit.low, summit.high, -4),
			summit.high,
			(summit.yLow + summit.yHigh) / 2
		),
		behind("stairs-top", "Top of the summit stairs", along(summit.high, summit.low, -2), summit.low, summit.yLow),
		behind("footbridge", "Over the footbridge", along(deck.to, deck.from, -4), deck.from, deck.from.y + 2),
		behind(
			"blob-tower",
			"The blob tower, from the dock",
			{ x = dock.cx, z = dock.cz },
			{ x = blob.cx, z = blob.cz - 14 },
			blob.cy - 4,
			dock.cy + 0.5
		),
		behind("lake", "Across the lake", shore, { x = dock.cx, z = dock.cz }, Heightmap.LAKE_WATER_Y + 12),
		{
			name = "overview",
			title = "From above",
			from = { Heightmap.X_HALF * 0.9, middle + 230, Heightmap.Z_MAX * 0.95 },
			to = { flag.x - 20, middle, flag.z - 110 },
		},
	}
end

-- Where the outfit scenes (Scene.outfitRow) stand their counselors: a row on open, flat ground by the flagpole green,
-- within reach of its lamps at night, facing +Z. `apart` is studs from one to the next.
Views.OUTFITS = table.freeze({ x = 7, z = 138, apart = 5.5 })

-- The x of figure `i` of `count` in that row.
function Views.outfitX(i: number, count: number): number
	return Views.OUTFITS.x + (i - (count + 1) / 2) * Views.OUTFITS.apart
end

-- The whole row head on, as near as keeps it in a 16:9 picture, and each outfit from nearer. The row is aimed at from
-- low down, which puts it high in the picture, clear of the page's fly buttons on a phone.
function Views.outfits(): { View }
	local row, count = Views.OUTFITS, #Outfits.CATALOG
	local y = floor(row)
	local far = count * row.apart / 2 / (math.tan(math.rad(35)) * 16 / 9) * 1.1
	local out: { View } = {
		{
			name = "outfits",
			title = "Every outfit",
			from = { row.x, y + 6, row.z + far },
			to = { row.x, y + 0.5, row.z },
		},
	}
	for i, outfit in Outfits.CATALOG do
		local x = Views.outfitX(i, count)
		table.insert(out, {
			name = `outfit-{outfit.id}`,
			title = outfit.name,
			from = { x, y + 5, row.z + 9 },
			to = { x, y + 3.5, row.z },
		})
	end
	return out
end

-- Where the scenes that show a lodge at each level (Scene.lodgeRow) stand lodge 1 to lodge 4: in a row on flat ground,
-- their doors to +Z.
Views.ROW = table.freeze({
	{ x = -171, y = 18.5, z = 118 },
	{ x = -127, y = 18.5, z = 118 },
	{ x = -83, y = 18.5, z = 118 },
	{ x = -39, y = 18.5, z = 118 },
})

-- The whole row head on and from one side, filling the picture, and each lodge of it from nearer.
function Views.lodges(): { View }
	local middle = (Views.ROW[1].x + Views.ROW[#Views.ROW].x) / 2
	local y, z = Views.ROW[1].y, Views.ROW[1].z
	local out: { View } = {
		{
			name = "levels",
			title = "Lodge levels 1 to 4",
			from = { middle, y + 30, z + 96 },
			to = { middle, y + 28, z },
		},
		{
			name = "levels-angle",
			title = "The levels from one side",
			from = { middle - 100, y + 34, z + 78 },
			to = { middle - 6, y + 19, z },
		},
	}
	for level, spot in Views.ROW do
		table.insert(out, {
			name = `level-{level}`,
			title = `Lodge level {level}`,
			from = { spot.x - 34, spot.y + 24, spot.z + 64 },
			to = { spot.x, spot.y + 22, spot.z },
		})
	end
	return out
end

-- Lodge 1 where it stands in the camp: by a player at the flagpole, and from about 150 studs between the mess hall and the arts pavilion.
function Views.lodgeCamp(): { View }
	local lodge
	for _, site in Sites.all() do
		lodge = if site.id == "lodge_1" then site else lodge
	end
	local y = floor(lodge)
	return {
		{
			name = "lodge-150",
			title = "Lodge 1 from 150 studs",
			from = { lodge.x - 70, y + 55, lodge.z + 133 },
			to = { lodge.x, y + 15, lodge.z },
		},
		-- Past the pole, or it splits the picture.
		behind("lodge-centre", "Lodge 1 from the flagpole", along(Sites.FLAGPOLE, lodge, 18), lodge, y + 18),
	}
end

return Views
