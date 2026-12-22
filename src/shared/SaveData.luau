--!strict
-- Player save profile: defaults, migration from older shapes, rebirth reset and the session lock. Pure.

local Outfits = require("./Outfits")

export type Lock = { jobId: string, time: number }
export type Profile = {
	version: number,
	cash: number,
	rebirths: number,
	cabins: number,
	counselors: number,
	activities: { string },
	receipts: { string },
	outfits: { string }, -- counselor outfits bought with cash or granted by a receipt (Shared.Outfits)
	outfit: string, -- the outfit the counselors wear
	lock: Lock?,
}

local SaveData = {}

SaveData.VERSION = 2
SaveData.LOCK_TIMEOUT = 180 -- seconds before another server may take over a lock (3 autosaves)

function SaveData.default(startingCash: number, startingCabins: number): Profile
	return {
		version = SaveData.VERSION,
		cash = startingCash,
		rebirths = 0,
		cabins = startingCabins,
		counselors = 0,
		activities = {},
		receipts = {},
		outfits = {},
		outfit = Outfits.DEFAULT,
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

-- Turns whatever the DataStore returned into a v2 profile (v1 had no outfits: none bought, Classic Green worn), or nil
-- plus "corrupt" / "newer".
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
	profile.cabins = cleanWhole(raw.cabins, startingCabins)
	profile.counselors = cleanWhole(raw.counselors, 0)
	profile.activities = cleanStrings(raw.activities)
	profile.receipts = cleanStrings(raw.receipts)
	-- Outfit ids this server doesn't know are kept: a player may buy a new outfit with Robux on an updated server, then
	-- join one still running the old version, whose save must not lose it. Outfits.owned and wearing skip them.
	profile.outfits = cleanStrings(raw.outfits)
	profile.outfit = if type(raw.outfit) == "string" then raw.outfit else Outfits.DEFAULT
	profile.lock = cleanLock(raw.lock)
	return profile, nil
end

-- Mutates: a new season. Counts a rebirth and rebuilds everything: the starting cash and cabins, no counselors, no
-- activities (the profile holds no other upgrades). Receipts (Robux purchases), counselor outfits and the worn pick
-- (cosmetic, never progress) and the lock are kept; game passes are owned on Roblox, not in the profile.
function SaveData.applyRebirth(profile: Profile, startingCabins: number, startingCash: number)
	profile.rebirths += 1
	profile.cash = startingCash
	profile.cabins = startingCabins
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
