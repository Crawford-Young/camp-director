--!strict
-- Where tools/look's pictures are taken from: a player's own camera, worked out from the camp's own modules, so a view
-- moves with the thing it shows.

local Heightmap = require("../../src/shared/Heightmap")
local Paths = require("../../src/shared/Paths")
local Sites = require("../../src/shared/Sites")
local Treads = require("../../src/shared/Treads")
local Waterfront = require("../../src/shared/Waterfront")

type Point = { x: number, z: number }
export type View = { name: string, title: string, from: { number }, to: { number } }

local Views = {}

Views.EYE = 5 -- a player's eyes over their feet
local BACK, UP = 12.5, 4 -- where Roblox's camera follows from: behind the head and a little over it

local function floor(p: Point): number
	return math.max(Treads.height(p.x, p.z) or Heightmap.height(p.x, p.z), Heightmap.water(p.x, p.z) or -math.huge)
end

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
		from = { x, over + Views.EYE + UP, z },
		to = { look.x, lookY or floor(look) + Views.EYE, look.z },
	}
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
		behind("footbridge", "Over the footbridge", along(deck.from, deck.to, -4), deck.to, deck.to.y + 2),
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

return Views
