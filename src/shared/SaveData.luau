--!strict
-- Player save profile: defaults, migration from older shapes, rebirth reset and the session lock. Pure.

local Economy = require("./Economy")
local Outfits = require("./Outfits")

export type Lock = { jobId: string, time: number }
export type Profile = {
	version: number,
	cash: number,
	rebirths: number,
	cabinLevels: { number }, -- each owned cabin slot's level, in Seasons.CABIN_SLOTS order
	counselors: number,
	activities: { string },
	receipts: { string },
	outfits: { string }, -- counselor outfits bought with cash (Shared.Outfits)
	outfit: string, -- the outfit the counselors wear
	trailShoes: boolean, -- the Trail Shoes are bought (Shared.Speed)
	lock: Lock?,
}

local SaveData = {}

SaveData.VERSION = 4
SaveData.LOCK_TIMEOUT = 180 -- seconds before another server may take over a lock (3 autosaves)

-- Cabin slots at their first level.
local function firstLevels(cabins: number): { number }
	return table.create(cabins, 1)
end

function SaveData.default(startingCash: number, startingCabins: number): Profile
	return {
		version = SaveData.VERSION,
		cash = startingCash,
		rebirths = 0,
		cabinLevels = firstLevels(startingCabins),
		counselors = 0,
		activities = {},
		receipts = {},
		outfits = {},
		outfit = Outfits.DEFAULT,
		trailShoes = false,
		lock = nil,
	}
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function isWhole(value: any): boolean
	return isFinite(value) and value >= 0 and value == math.floor(value)
end

local function cleanCash(value: any, fallback: number): number
	if isFinite(value) and value >= 0 then
		return value
	end
	return fallback
end

local function cleanWhole(value: any, minimum: number): number
	if isWhole(value) and value >= minimum then
		return value
	end
	return minimum
end

-- Copies an array of strings, dropping non-strings and duplicates.
local function cleanStrings(value: any): { string }
	local out: { string } = {}
	if type(value) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for _, entry in value do
		if type(entry) == "string" and not seen[entry] then
			seen[entry] = true
			table.insert(out, entry)
		end
	end
	return out
end

local function cleanLock(value: any): Lock?
	if type(value) == "table" and type(value.jobId) == "string" and type(value.time) == "number" then
		return { jobId = value.jobId, time = value.time }
	end
	return nil
end

-- Before v3 a save counted its cabins, each sleeping OLD_BEDS. They come back at level 1, then lodges go up, lodge 1
-- first, until the camp sleeps as many as it did.
local OLD_BEDS = 4
local function levelsFromCount(cabins: number): { number }
	local config = Economy.DEFAULT
	local top = Economy.fullLevels(config)
	local count = math.min(cabins, #top)
	local levels = firstLevels(count)
	for slot = 1, count do
		while Economy.capacity(config, levels) < count * OLD_BEDS and levels[slot] < top[slot] do
			levels[slot] += 1
		end
	end
	return levels
end

-- Copies a list of cabin levels: one a slot never reaches becomes 1, those past the last slot are dropped, and there
-- are never fewer than `startingCabins`.
local function cleanLevels(value: any, startingCabins: number): { number }
	local list = if type(value) == "table" then value else {}
	local levels = firstLevels(startingCabins)
	for slot, top in Economy.fullLevels(Economy.DEFAULT) do
		local level = list[slot]
		if level ~= nil then
			levels[slot] = if isWhole(level) and level >= 1 and level <= top then level else 1
		end
	end
	return levels
end

-- Turns whatever the DataStore returned into a v4 profile, or nil plus "corrupt" / "newer". v1 had no outfits (none
-- bought, Classic Green worn); v1 and v2 had a cabin count for levels; v1 to v3 had no Trail Shoes.
function SaveData.migrate(raw: any, startingCash: number, startingCabins: number): (Profile?, string?)
	if raw == nil then
		return SaveData.default(startingCash, startingCabins), nil
	end
	if type(raw) ~= "table" then
		return nil, "corrupt"
	end
	local profile = SaveData.default(startingCash, startingCabins)
	if raw.version == nil then
		-- v0: the scaffold stored { Cash = n } or { cash = n, rebirths = n }.
		profile.cash = cleanCash(raw.cash or raw.Cash, startingCash)
		profile.rebirths = cleanWhole(raw.rebirths, 0)
		return profile, nil
	end
	if type(raw.version) ~= "number" then
		return nil, "corrupt"
	end
	if raw.version > SaveData.VERSION then
		return nil, "newer"
	end
	profile.cash = cleanCash(raw.cash, startingCash)
	profile.rebirths = cleanWhole(raw.rebirths, 0)
	profile.cabinLevels = if raw.version < 3
		then levelsFromCount(cleanWhole(raw.cabins, startingCabins))
		else cleanLevels(raw.cabinLevels, startingCabins)
	profile.counselors = cleanWhole(raw.counselors, 0)
	profile.activities = cleanStrings(raw.activities)
	profile.receipts = cleanStrings(raw.receipts)
	-- Outfit ids this server doesn't know are kept: a player may buy a new outfit on an updated server, then
	-- join one still running the old version, whose save must not lose it. Outfits.owned and wearing skip them.
	profile.outfits = cleanStrings(raw.outfits)
	profile.outfit = if type(raw.outfit) == "string" then raw.outfit else Outfits.DEFAULT
	profile.trailShoes = raw.trailShoes == true
	profile.lock = cleanLock(raw.lock)
	return profile, nil
end

-- Mutates: a new season. Counts a rebirth and rebuilds everything: the starting cash and cabins at level 1, no
-- counselors, no activities. Receipts (Robux purchases), counselor outfits and the worn pick (cosmetic, never
-- progress), the Trail Shoes (the player's own, not the camp's) and the lock are kept; game passes are owned on Roblox,
-- not in the profile.
function SaveData.applyRebirth(profile: Profile, startingCabins: number, startingCash: number)
	profile.rebirths += 1
	profile.cash = startingCash
	profile.cabinLevels = firstLevels(startingCabins)
	profile.counselors = 0
	profile.activities = {}
end

function SaveData.canAcquireLock(profile: Profile, jobId: string, now: number, timeout: number?): boolean
	local lock = profile.lock
	if lock == nil or lock.jobId == jobId then
		return true
	end
	return now - lock.time >= (timeout or SaveData.LOCK_TIMEOUT)
end

function SaveData.setLock(profile: Profile, jobId: string, now: number)
	profile.lock = { jobId = jobId, time = now }
end

function SaveData.clearLock(profile: Profile)
	profile.lock = nil
end

return table.freeze(SaveData)
