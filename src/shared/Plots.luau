--!strict
-- One camp per server: the first player to join directs it, later joiners visit;
-- when the director leaves, the earliest remaining visitor takes over. Pure; mutates the state it is given.

export type Role = "director" | "visitor"
export type State = { order: { number } } -- userIds in join order; order[1] is the director

local Plots = {}

function Plots.new(): State
	return { order = {} }
end

function Plots.director(state: State): number?
	return state.order[1]
end

function Plots.roleOf(state: State, userId: number): Role?
	local index = table.find(state.order, userId)
	if index == nil then
		return nil
	end
	return if index == 1 then "director" else "visitor"
end

-- Idempotent; the first joiner is the director.
function Plots.join(state: State, userId: number): Role
	if table.find(state.order, userId) == nil then
		table.insert(state.order, userId)
	end
	return if state.order[1] == userId then "director" else "visitor"
end

-- Removes the player; returns the new director if the director left and anyone remains, else nil.
function Plots.leave(state: State, userId: number): number?
	local index = table.find(state.order, userId)
	if index == nil then
		return nil
	end
	table.remove(state.order, index)
	if index == 1 then
		return state.order[1]
	end
	return nil
end

-- Only the director buys (visitors cannot until the team issue).
function Plots.canBuy(state: State, userId: number): boolean
	return Plots.roleOf(state, userId) == "director"
end

-- Every player with a role in the camp is staff for a fight (camp-director#14): the director and the visitors.
function Plots.canBreakUp(state: State, userId: number): boolean
	return Plots.roleOf(state, userId) ~= nil
end

return table.freeze(Plots)
