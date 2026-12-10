--!strict
-- The one table of every position in the camp (studs, camp centre at the origin, lake towards -Z).

export type Point = { x: number, z: number }
export type Site = { id: string, x: number, z: number, water: boolean }

local Sites = {}

Sites.GATE = { x = -40, z = -95 } :: Point
Sites.SPAWN = { x = -20, z = -75 } :: Point

Sites.PADS = {
	cabin = { x = -34, z = -60 },
	counselor = { x = -22, z = -60 },
	rebirth = { x = -10, z = -60 },
} :: { [string]: Point }

-- Ids match src/shared/Economy.luau ACTIVITIES.
Sites.ACTIVITIES = {
	messHall = { x = 0, z = 0 },
	campfire = { x = 0, z = -40 },
	craftHut = { x = -50, z = 45 },
	hammocks = { x = 55, z = 10 },
	snackShack = { x = -55, z = 10 },
	stargazing = { x = 0, z = 50 },
} :: { [string]: Point }

-- Future activities, kept for a later issue.
Sites.FIELDS = {
	soccer = { x = -95, z = -20 },
	basketball = { x = 95, z = -10 },
	tennis = { x = -85, z = -75 },
	archery = { x = 120, z = 55 },
	workout = { x = 70, z = -55 },
	guitar = { x = -125, z = 50 },
} :: { [string]: Point }

Sites.WATERFRONT = {
	dock = { x = 20, z = -108 },
	highDive = { x = 70, z = -150 },
	blob = { x = 20, z = -175 },
	waterslide = { x = 95, z = -120 },
} :: { [string]: Point }

local function round(n: number): number
	return math.floor(n * 10 + 0.5) / 10
end

-- 12 ordered cabin slots. The 4 lodges use a bearing convention (x = sin, z = cos) around (0, 10):
-- the cos/sin convention would put the 140-degree lodge 7.9 studs from Arts and Crafts.
-- The 8 small cabins use (angle, radius) with x = r*cos, z = r*sin, uphill and away from the lake.
local function buildCabins(): { Point }
	local cabins: { Point } = {}
	for _, deg in { 40, 140, 220, 320 } do
		local a = math.rad(deg)
		table.insert(cabins, { x = round(55 * math.sin(a)), z = round(10 + 55 * math.cos(a)) })
	end
	local small = {
		{ 150, 95 },
		{ 165, 135 },
		{ 150, 175 },
		{ 30, 95 },
		{ 15, 135 },
		{ 30, 175 },
		{ 90, 120 },
		{ 90, 165 },
	}
	for _, spec in small do
		local a = math.rad(spec[1])
		table.insert(cabins, { x = round(spec[2] * math.cos(a)), z = round(spec[2] * math.sin(a)) })
	end
	return cabins
end

Sites.CABINS = buildCabins()

local function sorted(map: { [string]: Point }): { string }
	local keys = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

-- Every site flattened with a unique id; water = true only for the waterfront.
function Sites.all(): { Site }
	local list: { Site } = {}
	local function add(id: string, p: Point, water: boolean)
		table.insert(list, { id = id, x = p.x, z = p.z, water = water })
	end
	add("gate", Sites.GATE, false)
	add("spawn", Sites.SPAWN, false)
	for _, key in sorted(Sites.PADS) do
		add(`pad.{key}`, Sites.PADS[key], false)
	end
	for _, key in sorted(Sites.ACTIVITIES) do
		add(`activity.{key}`, Sites.ACTIVITIES[key], false)
	end
	for i, p in Sites.CABINS do
		add(`cabin{i}`, p, false)
	end
	for _, key in sorted(Sites.FIELDS) do
		add(`field.{key}`, Sites.FIELDS[key], false)
	end
	for _, key in sorted(Sites.WATERFRONT) do
		add(`water.{key}`, Sites.WATERFRONT[key], true)
	end
	return list
end

return table.freeze(Sites)
