--!strict
-- The test panel's list, for checking the game by hand in Studio: what to judge, and the buttons that set it up. Pure;
-- the server's TestPanel acts on a button, and only in Studio.

local Economy = require("./Economy")
local Outfits = require("./Outfits")
local SaveData = require("./SaveData")
local Seasons = require("./Seasons")
local Sites = require("./Sites")

type Profile = SaveData.Profile
export type Point = { x: number, z: number }
-- A camp that starts over for a check: on a copy of the director's save, its beds filled at once.
export type Camp =
	"full"
	| "unwatched"
	| "watched"
	| "cars"
	| "new"
	| "shopping"
	| "lodge1"
	| "lodge2"
	| "lodge3"
	| "lodge4"
export type Go = {
	kind: "go",
	x: number,
	z: number,
	y: number?, -- the floor to stand on where it isn't the ground, a step or a bridge
	look: Point,
	needs: string?, -- the activity that must be built there: without it the full camp starts first
}
export type Action =
	{ kind: "camp", camp: Camp, stand: Go? } -- `stand`: where the player is put once the camp is up
	| { kind: "time", block: string? } -- on to the start of this block of the day, or to the next bell
	| { kind: "fight" }
	| { kind: "stray" }
	| { kind: "shop", camp: Camp } -- start that camp, then open the player's shop at the outfits
	| Go
export type Button = { id: string, label: string, action: Action }
export type Check = { title: string, judge: string, buttons: { Button } }

local TestChecks = {}

local function go(id: string, label: string, x: number, z: number, look: Point, needs: string?, y: number?): Button
	return { id = id, label = label, action = { kind = "go", x = x, z = z, y = y, look = look, needs = needs } }
end
local function camp(id: string, label: string, which: Camp): Button
	return { id = id, label = label, action = { kind = "camp", camp = which } }
end
-- Lodge 1 alone at a level, seen from main street: far enough back for all of the top level, past the arts pavilion's
-- lot.
local function lodge(level: number): Button
	local stand: Go = { kind = "go", x = 70, z = 122, look = { x = 70, z = 42 } }
	local which = `lodge{level}` :: any
	return { id = which, label = `Lodge level {level}`, action = { kind = "camp", camp = which, stand = stand } }
end
local function time(id: string, label: string, block: string?): Button
	return { id = id, label = label, action = { kind = "time", block = block } }
end

TestChecks.LIST = {
	{
		title = "Full camp",
		judge = "Fill the camp and give it half a minute, then ring the bell. Is it still smooth with everyone walking? "
			.. "Read out the server line above.",
		buttons = { camp("fill", "Fill the camp", "full"), time("rush", "Ring the next bell") },
	},
	{
		title = "Fights",
		judge = "Two campers square up in front of you. Is the repeating thud too loud, too quiet or right?",
		buttons = { { id = "fight", label = "Start a fight here", action = { kind = "fight" } } },
	},
	{
		title = "Wandering off",
		judge = "With no counselors, someone should walk off within about 4 minutes, and nothing should warn you before "
			.. "they pass the fence. With enough counselors, everyone stays. One you bring back stays at least "
			.. "45 seconds. (If you own the Head Counselor pass, you still count as one counselor.)",
		buttons = {
			camp("unwatched", "Camp with no counselors", "unwatched"),
			camp("watched", "Camp with enough counselors", "watched"),
			{ id = "stray", label = "Send the nearest camper off", action = { kind = "stray" } },
		},
	},
	{
		title = "The camp day",
		judge = "Do campers go where the time of day says, line up for the water toys, and lie in their bunks after "
			.. "lights out?",
		buttons = {
			time("bell", "Ring the next bell"),
			time("dusk", "Go to dusk", "campfire"),
			time("lightsOut", "Go to lights out", "lightsOut"),
		},
	},
	{
		title = "Cars and beds",
		judge = "Every bed is taken and cars line up. Buy Lodge 3: does the line get shorter? Upgrade Lodge 1: does "
			.. "it look bigger?",
		buttons = {
			camp("cars", "Fill the beds, line up cars", "cars"),
			go("lodge", "Go to Lodge 1", 70, 62, { x = 70, z = 42 }),
			go("dropOff", "Go to the entrance", 0, 215, { x = 0, z = 235 }),
		},
	},
	{
		title = "Look around",
		judge = "In a new camp, can you read the For Sale signs from the trail? Do the names look right from the arch "
			.. "and from across the lake? Do any trees, trails or stairs look wrong?",
		buttons = {
			camp("new", "Start a new camp", "new"),
			go("arch", "Go to the arch", 0, 262, { x = 0, z = 235 }),
			go("lake", "Go across the lake", -200, -20, { x = -75, z = -55 }),
		},
	},
	{
		title = "Feet on steps",
		judge = "Fill the camp first. Do feet touch the steps and the bridge, or float or sink? Campers climb to "
			.. "cabins 7 and 8 at lights out, and cross the bridge to play sports by day.",
		buttons = {
			go("stairs", "Go to the summit stairs", 93, -218, { x = 116, z = -214 }),
			go("bridge", "Go to the footbridge", -12, 112.5, { x = -26.5, z = 112.5 }),
		},
	},
	{
		title = "Water blob",
		judge = "Climb the tower and jump on the red end. Then stand on the yellow end and press Launch! Is the throw "
			.. "fun, and does it land you in deep water?",
		buttons = {
			go("blob", "Go to the blob tower", -140, -70, { x = -131.5, z = -53 }, "waterBlob", 17),
		},
	},
	{
		title = "Sounds",
		judge = "Does each place sound right, and is any of them too loud or too quiet? They play while campers are "
			.. "there.",
		buttons = {
			time("ring", "Ring the next bell"),
			go("messHall", "Go to the mess hall", 7, 106, { x = 7, z = 77 }, "messHall"),
			go("sports", "Go to the sports fields", -115, 118, { x = -168, z = 118 }, "soccer"),
			go("hammocks", "Go to the hammocks", 142, 84, { x = 142, z = 68 }, "hammocks"),
			go("guitar", "Go to the guitar circle", 52, -168, { x = 52, z = -182 }, "guitar"),
			go("slide", "Go to the waterslide", -92, -154, { x = -124, z = -129 }, "waterslide", 17.5),
		},
	},
	{
		title = "Outfits before you buy",
		judge = "Tap each outfit. Is the turning counselor in view with the row on your screen, the right colours, and "
			.. "neither too fast nor too slow? Buy one: do your counselors wear it?",
		buttons = {
			{ id = "outfits", label = "Try the outfits shop", action = { kind = "shop", camp = "shopping" } },
		},
	},
	{
		title = "Lodges that grow",
		judge = "Press each in turn. Is every level plainly bigger than the one before, and level 4 massive? Look again "
			.. "from across the camp, by day and after lights out.",
		buttons = { lodge(1), lodge(2), lodge(3), lodge(4) },
	},
} :: { Check }

local byId: { [string]: Button } = {}
for _, check in TestChecks.LIST do
	for _, button in check.buttons do
		assert(not byId[button.id], `two buttons are called {button.id}`)
		byId[button.id] = button
	end
end

-- The button a request names; nil for anything that isn't one.
function TestChecks.button(id: unknown): Button?
	return if type(id) == "string" then byId[id] else nil
end

local function copyOf(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, each in value do
		copy[key] = copyOf(each)
	end
	return copy
end

-- A copy of the profile that shares nothing with it, so no change to one reaches the other.
function TestChecks.copy(profile: Profile): Profile
	return copyOf(profile)
end

local CASH = 1e9

-- A copy of the profile owning every cabin, every lodge at its top level, and every counselor and activity the game
-- sells, with cash to spare, so every purchasable site is built and campers fill to capacity.
function TestChecks.fullCamp(profile: Profile): Profile
	local config = Economy.DEFAULT
	local full = TestChecks.copy(profile)
	full.cash = math.max(profile.cash, CASH)
	full.cabinLevels = Economy.fullLevels(config)
	full.counselors = Economy.maxCounselors(config, Economy.capacity(config, full.cabinLevels))
	full.activities = {}
	for _, activity in Economy.ACTIVITIES do
		table.insert(full.activities, activity.id)
	end
	return full
end

-- By camp: its season, how many cabins it starts with, all at `level` (1 where none), and whether it has a counselor for
-- everyone. It owns the activities of every season so far, but for a `bare` one, and has cash to spare.
type Small = { season: number, cabins: number, watched: boolean, level: number?, bare: boolean? }
local SMALL: { [string]: Small } = {
	unwatched = { season = 3, cabins = 3, watched = false },
	watched = { season = 3, cabins = 3, watched = true },
	cars = { season = 3, cabins = 2, watched = true }, -- lodges 3 and 4 for sale, 1 and 2 ready to upgrade
	shopping = { season = 1, cabins = 1, watched = true }, -- cash for either outfit, the season one still to earn
}
-- Lodge 1 at each level, in the season that opens it.
for level = 1, #Economy.DEFAULT.lodgeBeds do
	SMALL[`lodge{level}`] = { season = level, cabins = 1, watched = true, level = level, bare = true }
end

-- The profile a check's camp runs on, made from a copy of the director's.
function TestChecks.profile(profile: Profile, which: Camp): Profile
	local config = Economy.DEFAULT
	if which == "full" then
		return TestChecks.fullCamp(profile)
	end
	local copy = TestChecks.copy(profile)
	SaveData.applyRebirth(copy, config.startingCabins, config.startingCash)
	if which == "shopping" then
		copy.outfits, copy.outfit = {}, Outfits.DEFAULT -- so there is always one to buy
	end
	local small = SMALL[which]
	copy.rebirths = if small then small.season - 1 else 0
	if small then
		copy.cash = CASH
		copy.cabinLevels = table.create(small.cabins, small.level or 1)
		copy.counselors = if small.watched
			then Economy.maxCounselors(config, Economy.capacity(config, copy.cabinLevels))
			else 0
		for _, activity in Economy.ACTIVITIES do
			local site = Sites.activitySite(activity.id)
			if not small.bare and site and Seasons.open(site, copy.rebirths) then
				table.insert(copy.activities, activity.id)
			end
		end
	end
	return copy
end

return TestChecks
