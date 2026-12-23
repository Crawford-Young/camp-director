--!strict
-- What the camp sounds like (camp-director#11): the bell at every change of the camp day, and one sound a site for the
-- activities campers are at. Each comes from its place in the world and fades with distance. A site has one sound
-- however many campers are there, louder and more often for a crowd up to a limit, so a full camp never stacks into
-- noise.
-- Pure: src/server/Audio.luau plays it, and src/client/BlobClient.luau the splash of a player off the blob.

local Decor = require("./Decor")
local Sites = require("./Sites")
local ToyMotion = require("./ToyMotion")

type Point = Sites.Point

-- A recording and how it carries: full volume within `near` studs, silent past `far`.
export type Clip = { id: string, volume: number, near: number, far: number }
-- How a site sounds while campers are at it. With `gap` it is a sound now and then (a ball hit), that many seconds
-- apart for one camper; without, it loops.
export type Activity = { clip: Clip, gap: number? }

local Sounds = {}

local function clip(id: string, volume: number, near: number, far: number): Clip
	return table.freeze({ id = id, volume = volume, near = near, far = far })
end

-- Every recording is one Roblox lets any game play: from the Creator Store's Pro Sound Effects and APM Music libraries.
-- No bell of a camp's size is among them, so a church bell plays faster, which makes it higher and shorter.
Sounds.BELL = clip("rbxassetid://9113804436", 0.6, 60, 500) -- Church Bell Tolling 1, 18 s
Sounds.BELL_SPEED = 1.6
-- A water toy's rider landing.
Sounds.SPLASH = clip("rbxassetid://9119481909", 0.6, 20, 140) -- Splash Thunking Impact 1

local GIGGLE = clip("rbxassetid://9114014598", 0.4, 15, 90) -- Crowd Small Audience 15, a short giggle
local CHEER = clip("rbxassetid://9112766203", 0.3, 30, 150) -- Crowd Cheer And Applause 2

-- By activity id. Nothing in those libraries fits the ones in SILENT, and the three toys only splash.
Sounds.ACTIVITIES = table.freeze({
	messHall = { clip = GIGGLE, gap = 24 },
	snackShack = { clip = GIGGLE, gap = 40 },
	campfire = { clip = GIGGLE, gap = 30 },
	soccer = { clip = CHEER, gap = 60 },
	basketball = { clip = CHEER, gap = 75 },
	craftHut = { clip = clip("rbxassetid://9114753327", 0.3, 12, 80), gap = 20 }, -- Hammer Hits Wood 4
	swimDock = { clip = clip("rbxassetid://9120584388", 0.4, 15, 100), gap = 12 }, -- Water Splash 3
	hammocks = { clip = clip("rbxassetid://9116258071", 0.4, 12, 70) }, -- Leaves Rustle Wind Blowing Through Trees 1
	guitar = { clip = clip("rbxassetid://1839614942", 0.3, 12, 80) }, -- Calm, guitars, by APM Music
}) :: { [string]: Activity }
Sounds.SILENT = table.freeze({ "tennis", "archery", "stargazing" }) :: { string }

local CROWD = 8 -- campers at a site past which it gets no louder
local QUIET = 0.5 -- of a clip's volume, with one camper there
local BUSY = 3 -- a crowd's sounds come this many times as often as one camper's, at most

-- How loud a site is with `here` campers at it, as a share of its clip's volume.
function Sounds.loudness(here: number): number
	if here <= 0 then
		return 0
	end
	return QUIET + (1 - QUIET) * (math.min(here, CROWD) - 1) / (CROWD - 1)
end

-- One camper's seconds to the next of a site's now-and-then sounds; `roll` in [0, 1) varies it by half either way.
function Sounds.wait(gap: number, roll: number): number
	return gap * (0.5 + roll)
end

-- How fast that wait runs down with `here` campers at the site.
function Sounds.pace(here: number): number
	return math.clamp(here, 1, BUSY)
end

-- Where the bell hangs: the bell post by the mess hall door. The post comes with the hall, but a camp without one still
-- hears its day change from there.
function Sounds.bellAt(): Point
	for _, prop in Decor.ALL do
		if prop.kind == "bellPost" then
			return { x = prop.x, z = prop.z }
		end
	end
	error("no bell post")
end

-- Whether `site` has a water toy, whose riders splash.
function Sounds.splashes(site: string): boolean
	return ToyMotion.BY_SITE[site] ~= nil
end

return table.freeze(Sounds)
