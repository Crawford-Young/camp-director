--!strict
-- Loads and saves player profiles: UpdateAsync only, pcall with retry, a session lock in the
-- profile, a versioned schema (SaveData.migrate). The live profile table is the source of truth
-- while the player is in this server; CampService mutates it and this module writes it.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local SaveData = require(Shared:WaitForChild("SaveData") :: ModuleScript)

type Profile = SaveData.Profile

export type Session = {
	profile: Profile,
	-- false when the profile could not be loaded: the player plays, nothing is written.
	persistent: boolean,
	saving: boolean,
	closed: boolean,
	released: boolean,
	-- Lock owner: JobId plus a per-join GUID, so a quick rejoin to the same server waits for the
	-- previous session's final save instead of reading the profile under it.
	lockId: string,
}

local STORE_NAME = "CampProfiles"
-- Studio without "Enable Studio Access to API Services" fails every call; don't make it wait.
local RETRIES = if RunService:IsStudio() then 1 else 4
local LOCK_ATTEMPTS = 5
local LOCK_WAIT_SECONDS = 6
local AUTOSAVE_SECONDS = 60

local DataService = {}

local sessions: { [Player]: Session } = {}

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn(`[DataService] no DataStore, progress will not save: {result}`)
	end
end

local function keyFor(player: Player): string
	return `player_{player.UserId}`
end

-- Calls fn up to RETRIES times with exponential backoff. Returns ok and the last error.
local function withRetry(label: string, fn: () -> ()): boolean
	local lastError: any = nil
	for attempt = 1, RETRIES do
		local ok, err = pcall(fn)
		if ok then
			return true
		end
		lastError = err
		if attempt < RETRIES then
			task.wait(2 ^ attempt)
		end
	end
	warn(`[DataService] {label} failed after {RETRIES} attempts: {lastError}`)
	return false
end

local function defaultProfile(): Profile
	return SaveData.default(Economy.DEFAULT.startingCash, Economy.DEFAULT.startingCabins)
end

-- Loads the profile and takes the session lock in one UpdateAsync.
-- Returns the profile and "ok", or nil and why: "unavailable", "locked", "newer", "corrupt".
local function loadLocked(player: Player, lockId: string): (Profile?, string)
	local dataStore = store
	if not dataStore then
		return nil, "unavailable"
	end
	for attempt = 1, LOCK_ATTEMPTS do
		local outcome = "unavailable"
		local loaded: Profile? = nil
		local ok = withRetry(`load {player.UserId}`, function()
			dataStore:UpdateAsync(keyFor(player), function(raw: any): any
				local profile, problem =
					SaveData.migrate(raw, Economy.DEFAULT.startingCash, Economy.DEFAULT.startingCabins)
				if not profile then
					outcome = problem or "corrupt"
					return nil -- cancels the write, leaving the stored data untouched
				end
				local now = os.time()
				if not SaveData.canAcquireLock(profile, lockId, now) then
					outcome = "locked"
					return nil
				end
				SaveData.setLock(profile, lockId, now)
				outcome = "ok"
				loaded = profile
				return profile
			end)
		end)
		if not ok then
			return nil, "unavailable"
		end
		if outcome ~= "locked" then
			return loaded, outcome
		end
		-- Another server still holds the lock, usually saving on the player's way out.
		if attempt < LOCK_ATTEMPTS then
			task.wait(LOCK_WAIT_SECONDS)
		end
	end
	return nil, "locked"
end

-- Writes the session's profile. `extra` changes the copy being written (and only replaces fields,
-- because the copy is shallow); the caller applies the same change to the live profile once this
-- returns true. A save that no longer has this session's lock is left alone, even one with no lock:
-- another server may have played on from it and let go.
local function write(player: Player, session: Session, release: boolean, extra: ((Profile) -> ())?): boolean
	local dataStore = store
	if not dataStore or not session.persistent then
		return false
	end
	while session.saving do
		task.wait()
	end
	-- The final (releasing) write already ran: anything queued behind it must not retake the lock.
	if session.released or not session.persistent or (session.closed and not release) then
		return false
	end
	session.saving = true
	local stolen = false
	local tried = false
	local ok = withRetry(`save {player.UserId}`, function()
		dataStore:UpdateAsync(keyFor(player), function(raw: any): any
			local lock = if type(raw) == "table" then raw.lock else nil
			if raw ~= nil and (type(lock) ~= "table" or lock.jobId ~= session.lockId) then
				-- Unlocked when a releasing write tries again: most likely the first try landed and its answer was lost.
				stolen = not (release and tried and lock == nil)
				return nil
			end
			stolen = false
			tried = true
			local out = table.clone(session.profile)
			if extra then
				extra(out)
			end
			if release then
				SaveData.clearLock(out)
			else
				SaveData.setLock(out, session.lockId, os.time())
			end
			return out
		end)
	end)
	session.saving = false
	if release and ok then
		session.released = true
	end
	if stolen then
		warn(`[DataService] {player.UserId}'s save is no longer locked to this session; not saving`)
		session.persistent = false
		player:SetAttribute("Saving", false)
	end
	return ok and not stolen
end

-- Opens a session for a joining player. Returns nil when the player was kicked.
function DataService.open(player: Player): Session?
	local lockId = `{game.JobId}:{HttpService:GenerateGUID(false)}`
	local profile, outcome = loadLocked(player, lockId)
	if outcome == "locked" then
		player:Kick("Your camp is still open on another server. Please rejoin in a minute.")
		return nil
	elseif outcome == "newer" then
		player:Kick("This server runs an older version of the game. Please rejoin.")
		return nil
	end
	local session: Session = {
		profile = profile or defaultProfile(),
		persistent = profile ~= nil,
		saving = false,
		closed = false,
		released = false,
		lockId = lockId,
	}
	if not player.Parent then
		-- Left while loading: hand the lock straight back.
		write(player, session, true)
		return nil
	end
	sessions[player] = session
	return session
end

function DataService.get(player: Player): Session?
	return sessions[player]
end

-- Applies `change` to the stored profile and, once that write succeeds, to the live one.
-- Used by ProcessReceipt so a grant and its receipt record land in one UpdateAsync.
function DataService.saveWith(player: Player, change: (Profile) -> ()): boolean
	local session = sessions[player]
	if not session or session.closed or not session.persistent then
		return false
	end
	if not write(player, session, false, change) then
		return false
	end
	change(session.profile)
	return true
end

-- Saves now without waiting for the autosave (after a rebirth, say).
function DataService.saveNow(player: Player)
	local session = sessions[player]
	if session and not session.closed then
		task.spawn(write, player, session, false)
	end
end

function DataService.close(player: Player)
	local session = sessions[player]
	if not session or session.closed then
		return
	end
	session.closed = true
	write(player, session, true)
	sessions[player] = nil
end

function DataService.start()
	Players.PlayerRemoving:Connect(DataService.close)

	game:BindToClose(function()
		for player in sessions do
			task.spawn(DataService.close, player)
		end
		-- A session goes once its last write ends, including one PlayerRemoving had already started.
		local deadline = os.clock() + 25
		while next(sessions) ~= nil and os.clock() < deadline do
			task.wait(0.1)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player, session in sessions do
				if not session.closed then
					task.spawn(write, player, session, false)
				end
			end
		end
	end)
end

return DataService
