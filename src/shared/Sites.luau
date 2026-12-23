--!strict
-- Every position in the camp, transcribed from the layout dataset (valley_sites.json beside the concept art in
-- docs/games/camp-director); the game never reads the JSON. +Z is the valley mouth and the entrance, -Z the
-- headwall and the summit; -X holds the meadow, athletics and lake, +X the cabin terraces and archery.
-- y is a site's pad height. yaw turns a building's door (local -Z) like CFrame.Angles(0, yaw, 0): 0 faces -Z,
-- pi faces +Z. Every yaw is 0 or pi, so each footprint stays the dataset's w x d rectangle.

export type Point = { x: number, z: number }
export type Site = {
	id: string,
	label: string,
	name: string,
	stretch: string,
	kind: string,
	x: number,
	z: number,
	y: number,
	w: number,
	d: number,
	yaw: number?,
	water: boolean,
}
export type Landmark = { id: string, label: string, x: number, z: number, y: number }

local Sites = {}

local NORTH = math.pi -- the door faces +Z
local SOUTH = 0 -- the door faces -Z

-- sites[]: id, label, stretch, x, z, y, w, d, kind, then the door's yaw for buildings: each door faces the trail
-- that reaches the building from the camp side.
local DATA: { { any } } = {
	{ "entrance_arch", "Entrance Arch & Gatehouse", "Mouth", 0, 235, 14, 38, 18, "landmark" },
	{ "parking_bay", "Staff/Visitor Parking", "Mouth", 42, 212, 15, 22, 28, "road" },
	{ "flagpole_green", "Flagpole Green + Bell & Map", "Main St", 0, 150, 18, 46, 34, "hub" },
	{ "camp_office", "Camp Office & Shop Pads", "Main St", 44, 142, 18.5, 32, 24, "building", NORTH },
	-- The mess hall grew from 44 x 32 to seat the full camp at picnic tables (Scale.messHall): it stands across main
	-- street's old line, its door wall at z 101 facing the trail main street turns onto; x -23.5 to 37.5 is all the room
	-- there is between the creek channel and the corridor east of it, which the arts & crafts pavilion (x 74) and lodge 1
	-- (x 70) moved east to open.
	{ "mess_hall", "Mess Hall (10x10 Doors)", "Main St", 7, 77.1, 21, 61, 47.8, "building", NORTH },
	{ "arts_crafts", "Arts & Crafts Pavilion", "Main St", 74, 88, 21, 28, 22, "activity" },
	-- The snack shack's door faces the athletics trail: its -X side is the creek.
	{ "snack_shack", "Snack Shack", "Main St", -40, 98, 19.5, 18, 16, "activity", NORTH },
	{ "soccer_pitch", "Soccer Pitch", "Athletic", -168, 118, 18, 92, 62, "court" },
	{ "basketball_pavilion", "Open Basketball Pavilion", "Athletic", -82, 118, 18, 54, 84, "court" },
	{ "tennis_court", "Tennis Court", "Athletic", -142, 45, 18, 44, 72, "court" },
	-- The dataset's creek bridges stood on dry ground (0, 182 and 32, -142): this one spans the creek where the trail from
	-- main street to the athletics and the snack shack crosses it, deck along x (w) over the water. The other led into
	-- the snack shack's side wall and is gone.
	{ "welcome_bridge", "Athletics Creek Footbridge", "Athletic", -26.5, 112.5, 18, 16, 10, "bridge" },
	-- The ring seats the full camp (Props.campfireLogs): its 60 x 60 pad left the dataset's (-38, 2) between the creek
	-- mouth and the dock trail for the dry shore east of the beach, south of where main street ends.
	{ "campfire_ring", "Lakeside Campfire Ring", "Waterfront", 0, -33, 18.5, 60, 60, "activity" },
	{ "waterfront_dock", "H-Dock + Low Dive + Crib", "Waterfront", -75.5, -55, 17, 63, 66, "water" },
	{ "high_dive", "High Dive Tower (S2)", "Waterfront", -172, -61.25, 16, 28, 22.5, "water" },
	{ "water_blob", "Water Blob (S2)", "Waterfront", -131.5, -53, 16, 23, 50, "water" },
	{ "waterslide", "Waterslide (S3)", "Waterfront", -124, -129, 20, 76, 56, "water" },
	{ "lodge_1", "Lodge 1 (38x28)", "Terrace 1", 70, 42, 26, 38, 28, "lodge", NORTH },
	{ "lodge_2", "Lodge 2 (38x28)", "Terrace 1", 112, 32, 26, 38, 28, "lodge", NORTH },
	{ "washhouse", "Timber Washhouse", "Terrace 1", 82, 2, 26, 22, 18, "building", NORTH },
	{ "lodge_3", "Lodge 3 (38x28)", "Terrace 1", 66, -32, 26, 38, 28, "lodge", NORTH },
	{ "lodge_4", "Lodge 4 (38x28)", "Terrace 1", 112, -40, 26, 38, 28, "lodge", NORTH },
	{ "stair_a", "Staircase A (#8)", "Terrace 2A", 132, 12, 33, 24, 12, "stair" },
	{ "cabin_1", "Cabin 1 (3p)", "Terrace 2A", 156, 40, 40, 22, 20, "cabin", SOUTH },
	{ "cabin_2", "Cabin 2 (3p)", "Terrace 2A", 168, 8, 40, 22, 20, "cabin", NORTH },
	{ "cabin_3", "Cabin 3 (3p)", "Terrace 2A", 158, -24, 40, 22, 20, "cabin", NORTH },
	{ "hammocks", "Hammock Grove", "Terrace 2A", 142, 68, 38, 26, 22, "activity" },
	{ "archery", "Archery (Shoots East -> Berm)", "Side Terrace", 88, -105, 32, 34, 54, "activity" },
	{ "stair_b", "Staircase B (#8)", "Terrace 2B", 54, -148, 35, 22, 12, "stair" },
	{ "cabin_4", "Cabin 4 (3p)", "Terrace 2B", 86, -162, 42, 22, 20, "cabin", NORTH },
	{ "cabin_5", "Cabin 5 (3p)", "Terrace 2B", 118, -172, 42, 22, 20, "cabin", NORTH },
	{ "cabin_6", "Cabin 6 (3p)", "Terrace 2B", 94, -196, 42, 22, 20, "cabin", NORTH },
	{ "guitar_clearing", "Guitar Clearing (S2)", "Terrace 2B", 52, -182, 40, 24, 22, "activity" },
	{ "stair_c", "Switchback Stairs C (#8)", "Terrace 3", 92, -220, 50, 16, 22, "stair" },
	{ "cabin_7", "Cabin 7 (3p)", "Terrace 3", 116, -236, 58, 22, 20, "cabin", NORTH },
	{ "cabin_8", "Cabin 8 (3p)", "Terrace 3", 82, -252, 58, 22, 20, "cabin", NORTH },
	{ "stargazing", "Summit Stargazing Deck (S3)", "Lookout", 18, -282, 76, 30, 30, "activity" },
}

-- Each site's name as a camper reads it on a sign or a label: the dataset's working label without its sizes, stage tags
-- and lists.
local NAMES: { [string]: string } = {
	entrance_arch = "Camp Entrance",
	parking_bay = "Parking",
	flagpole_green = "Flagpole Green",
	camp_office = "Camp Office",
	mess_hall = "Mess Hall",
	arts_crafts = "Arts & Crafts",
	snack_shack = "Snack Shack",
	soccer_pitch = "Soccer Pitch",
	basketball_pavilion = "Basketball Pavilion",
	tennis_court = "Tennis Court",
	welcome_bridge = "Athletics Footbridge",
	campfire_ring = "Campfire Ring",
	waterfront_dock = "Swim Dock",
	high_dive = "High Dive",
	water_blob = "Water Blob",
	waterslide = "Waterslide",
	lodge_1 = "Lodge 1",
	lodge_2 = "Lodge 2",
	washhouse = "Washhouse",
	lodge_3 = "Lodge 3",
	lodge_4 = "Lodge 4",
	stair_a = "Stairs A",
	cabin_1 = "Cabin 1",
	cabin_2 = "Cabin 2",
	cabin_3 = "Cabin 3",
	hammocks = "Hammock Grove",
	archery = "Archery Range",
	stair_b = "Stairs B",
	cabin_4 = "Cabin 4",
	cabin_5 = "Cabin 5",
	cabin_6 = "Cabin 6",
	guitar_clearing = "Guitar Clearing",
	stair_c = "Switchback Stairs",
	cabin_7 = "Cabin 7",
	cabin_8 = "Cabin 8",
	stargazing = "Stargazing Deck",
}

local dataset: { Site } = {}
local list: { Site } = {}
local byId: { [string]: Site } = {}

local function add(site: Site): Site
	table.freeze(site)
	table.insert(list, site)
	byId[site.id] = site
	return site
end

for _, r in DATA do
	local site: Site = {
		id = r[1],
		label = r[2],
		name = assert(NAMES[r[1]], `{r[1]} has no display name`),
		stretch = r[3],
		x = r[4],
		z = r[5],
		y = r[6],
		w = r[7],
		d = r[8],
		kind = r[9],
		yaw = r[10],
		water = r[9] == "water",
	}
	table.insert(dataset, add(site))
end

-- A spot beside the dataset sites: no pad of its own, standing on the ground of the site it sits in.
local function spot(id: string, label: string, x: number, z: number, y: number, kind: string): Site
	return add({
		id = id,
		label = label,
		name = label,
		stretch = "Main St",
		kind = kind,
		x = x,
		z = z,
		y = y,
		w = 0,
		d = 0,
		water = false,
	})
end

-- The player spawns on the flagpole green's east side, a few studs from the camp office and its trail.
local spawn = spot("spawn", "Spawn", 20, 150, byId.flagpole_green.y, "spawn")
-- Buy pads stand in a row just inside the office's north door.
local office = byId.camp_office
local padCounselor = spot("pad.counselor", "Counselor Pad", office.x, office.z + 6, office.y, "pad")
local padRebirth = spot("pad.rebirth", "Rebirth Pad", office.x + 8, office.z + 6, office.y, "pad")

local function point(site: Site): Point
	return table.freeze({ x = site.x, z = site.z })
end

local function at(id: string): Point
	return point(byId[id])
end

Sites.GATE = at("entrance_arch")
Sites.SPAWN = point(spawn)
-- The flagpole stands on the green's west side, clear of main street (x = 0) and the spawn (east).
Sites.FLAGPOLE = table.freeze({ x = byId.flagpole_green.x - 14, z = byId.flagpole_green.z }) :: Point

Sites.PADS = table.freeze({
	counselor = point(padCounselor),
	rebirth = point(padRebirth),
}) :: { [string]: Point }

-- The one map between an activity (src/shared/Economy.luau ACTIVITIES ids) and the site it is built on.
local ACTIVITY_SITES: { [string]: string } = {
	messHall = "mess_hall",
	campfire = "campfire_ring",
	craftHut = "arts_crafts",
	hammocks = "hammocks",
	snackShack = "snack_shack",
	stargazing = "stargazing",
	soccer = "soccer_pitch",
	basketball = "basketball_pavilion",
	tennis = "tennis_court",
	archery = "archery",
	guitar = "guitar_clearing",
	swimDock = "waterfront_dock",
	waterBlob = "water_blob",
	highDive = "high_dive",
	waterslide = "waterslide",
}
local activityPoints: { [string]: Point } = {}
for activity, id in ACTIVITY_SITES do
	activityPoints[activity] = at(id)
end

-- Each activity's site's middle, keyed by activity id.
Sites.ACTIVITIES = table.freeze(activityPoints) :: { [string]: Point }

-- The site an activity is built on; nil for an unknown activity.
function Sites.activitySite(activity: string): string?
	return ACTIVITY_SITES[activity]
end

-- The dataset has no workout site: the open-air workout station stands on the meadow just south of the
-- basketball pavilion, with the athletics, off every pad and away from the creek and the lake.
Sites.FIELDS = table.freeze({
	soccer = at("soccer_pitch"),
	basketball = at("basketball_pavilion"),
	tennis = at("tennis_court"),
	archery = at("archery"),
	guitar = at("guitar_clearing"),
	workout = table.freeze({ x = -82, z = 64 }),
}) :: { [string]: Point }

-- 12 ordered cabin slots: lodges 1-4 on terrace 1, then small cabins 1-8 up terraces 2 and 3.
Sites.CABINS = table.freeze({
	at("lodge_1"),
	at("lodge_2"),
	at("lodge_3"),
	at("lodge_4"),
	at("cabin_1"),
	at("cabin_2"),
	at("cabin_3"),
	at("cabin_4"),
	at("cabin_5"),
	at("cabin_6"),
	at("cabin_7"),
	at("cabin_8"),
}) :: { Point }

-- car_queue_slots: where arriving cars wait on the county road, first slot nearest the arch.
Sites.CAR_QUEUE = table.freeze({
	table.freeze({ x = 5, z = 250 }),
	table.freeze({ x = 5, z = 272 }),
	table.freeze({ x = 5, z = 294 }),
	table.freeze({ x = 5, z = 316 }),
	table.freeze({ x = 5, z = 338 }),
}) :: { Point }

-- backcountry_landmarks: points of interest outside the camp.
Sites.LANDMARKS = table.freeze({
	table.freeze({ id = "waterfall_pool", label = "Upper Waterfall Pool", x = -34, z = -275, y = 58 }),
	table.freeze({ id = "boulder_field", label = "Mossy Boulder Field", x = -212, z = -235, y = 64 }),
	table.freeze({ id = "fire_tower", label = "Old Fire Tower Ridge", x = 195, z = -295, y = 88 }),
	table.freeze({ id = "pine_hollow", label = "West Pine Hollow", x = -232, z = -60, y = 52 }),
}) :: { Landmark }

-- Axis-aligned half extents of a site's footprint; a quarter-turned site swaps width and depth.
function Sites.halves(site: Site): (number, number)
	if math.abs(math.sin(site.yaw or 0)) > 0.7 then
		return site.d / 2, site.w / 2
	end
	return site.w / 2, site.d / 2
end

-- Dataset sites that are walk-in shells, by Scale.BUILDINGS kind (lodges and cabins by their id prefix).
local SHELL_KINDS: { [string]: string } = {
	mess_hall = "messHall",
	camp_office = "office",
	washhouse = "washhouse",
	snack_shack = "snackShack",
}

-- The Scale.BUILDINGS kind of the walk-in shell CampBuilder builds on a site, if any.
function Sites.shellKind(id: string): string?
	if string.match(id, "^lodge_") then
		return "lodge"
	elseif string.match(id, "^cabin_") then
		return "cabin"
	end
	return SHELL_KINDS[id]
end

-- Every dataset site plus the spawn and the buy pads, each with a unique id.
function Sites.all(): { Site }
	return table.clone(list)
end

-- The pads the height function flattens: every dataset site except the water ones and the bridges over the creek.
function Sites.flats(): { Site }
	local out: { Site } = {}
	for _, site in dataset do
		if not site.water and site.kind ~= "bridge" then
			table.insert(out, site)
		end
	end
	return out
end

-- A name or for-sale label shows LABEL_RANGE off, and LABEL_PAST beyond where it has to read from: the camera stands
-- behind the player (12.5 studs, 20 zoomed out a little) and the label hangs over its place. Every label within
-- GATE_VIEW of the entrance arch reads from there.
local LABEL_RANGE, LABEL_PAST, GATE_VIEW = 85, 30, 170

-- How far off a label over (x, z) shows; given `reach`, at least from that far.
function Sites.labelRange(x: number, z: number, reach: number?): number
	local gate = math.sqrt((x - Sites.GATE.x) ^ 2 + (z - Sites.GATE.z) ^ 2)
	return math.max(LABEL_RANGE, (reach or 0) + LABEL_PAST, if gate <= GATE_VIEW then gate + LABEL_PAST else 0)
end

return table.freeze(Sites)
