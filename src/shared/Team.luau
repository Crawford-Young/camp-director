--!strict
-- One camp run by everyone in the server (camp-director#10): who directs and who takes over, whether staff can spend,
-- what staff are paid and which of them earn the season. Pure; mutates the state it is given.

export type Role = "director" | "staff"

export type Config = {
	payPerSecond: number, -- cash a staff member earns into their own save, before their multiplier
	rescueBonus: number, -- cash for each camper a staff member brings back, before their multiplier
	seasonShare: number, -- staff here for at least this share of a season earn it (0.5 = half)
}

export type State = {
	order: { number }, -- userIds in join order; order[1] is the director
	staffCanSpend: boolean, -- the director's switch
	seasonSeconds: number, -- how long the camp's current season has run
	staffSeconds: { [number]: number }, -- each player's time on staff this season, kept if they leave and come back
}

local Team = {}

Team.DEFAULT = table.freeze({
	payPerSecond = 1,
	rescueBonus = 15,
	seasonShare = 0.5,
}) :: Config

local function assertSeconds(seconds: number)
	assert(seconds >= 0 and seconds < math.huge, `seconds must be >= 0 and finite, got {seconds}`)
end

local function assertMultiplier(multiplier: number)
	assert(multiplier > 0 and multiplier < math.huge, `multiplier must be > 0 and finite, got {multiplier}`)
end

function Team.new(): State
	return { order = {}, staffCanSpend = false, seasonSeconds = 0, staffSeconds = {} }
end

function Team.director(state: State): number?
	return state.order[1]
end

-- Everyone but the director, longest here first.
function Team.staff(state: State): { number }
	return table.move(state.order, 2, #state.order, 1, {})
end

function Team.roleOf(state: State, userId: number): Role?
	local index = table.find(state.order, userId)
	if index == nil then
		return nil
	end
	return if index == 1 then "director" else "staff"
end

-- Idempotent; the first to join is the director.
function Team.join(state: State, userId: number): Role
	if table.find(state.order, userId) == nil then
		table.insert(state.order, userId)
	end
	return if state.order[1] == userId then "director" else "staff"
end

-- Starts the season clock of the camp now open. For a season already under way, `seconds` and `staffSeconds` are its
-- `seasonSeconds` and `staffSeconds` from the director's save.
function Team.startSeason(state: State, seconds: number, staffSeconds: { [number]: number }?)
	assertSeconds(seconds)
	local restored: { [number]: number } = {}
	for userId, spent in staffSeconds or {} do
		assertSeconds(spent)
		restored[userId] = spent
	end
	state.seasonSeconds = seconds
	state.staffSeconds = restored
end

-- Removes the player. A leaving director's camp closes with them: spending is off again, the season's times are cleared
-- (read them for the director's save first), and the staff member here longest is returned as the new director (nil if
-- nobody is left, or if staff left).
function Team.leave(state: State, userId: number): number?
	local index = table.find(state.order, userId)
	if index == nil then
		return nil
	end
	table.remove(state.order, index)
	if index ~= 1 then
		return nil
	end
	state.staffCanSpend = false
	Team.startSeason(state, 0)
	return state.order[1]
end

-- Whether the player can spend the camp's cash.
function Team.canSpend(state: State, userId: number): boolean
	local role = Team.roleOf(state, userId)
	return role == "director" or (role == "staff" and state.staffCanSpend)
end

-- The "Staff can spend" switch. False, changing nothing, unless `userId` is the director.
function Team.setStaffCanSpend(state: State, userId: number, on: boolean): boolean
	if Team.roleOf(state, userId) ~= "director" then
		return false
	end
	state.staffCanSpend = on
	return true
end

-- What the player earns into their own save for `seconds` on staff: new cash, never taken from the camp's. `multiplier`
-- is their own season bonus. The director earns nothing here.
function Team.pay(state: State, config: Config, userId: number, seconds: number, multiplier: number): number
	assertSeconds(seconds)
	assertMultiplier(multiplier)
	return if Team.roleOf(state, userId) == "staff" then config.payPerSecond * seconds * multiplier else 0
end

-- What the player earns into their own save for bringing one camper back, by the same rules.
function Team.rescueBonus(state: State, config: Config, userId: number, multiplier: number): number
	assertMultiplier(multiplier)
	return if Team.roleOf(state, userId) == "staff" then config.rescueBonus * multiplier else 0
end

-- Runs the season clock for `seconds`, counting them for the staff here now. An empty camp has no season to run.
function Team.tick(state: State, seconds: number)
	assertSeconds(seconds)
	if #state.order == 0 then
		return
	end
	state.seasonSeconds += seconds
	for _, userId in Team.staff(state) do
		state.staffSeconds[userId] = (state.staffSeconds[userId] or 0) + seconds
	end
end

-- Ends the season for a New Season: returns the staff still here who earned it, and starts the next. The caller checks
-- that the director asked, by `roleOf` and not `canSpend`.
function Team.endSeason(state: State, config: Config): { number }
	local needed = state.seasonSeconds * config.seasonShare
	local earned: { number } = {}
	for _, userId in Team.staff(state) do
		local seconds = state.staffSeconds[userId] or 0
		if seconds > 0 and seconds >= needed then
			table.insert(earned, userId)
		end
	end
	Team.startSeason(state, 0)
	return earned
end

return table.freeze(Team)
