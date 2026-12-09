--!strict
-- Plot ownership bookkeeping: which player has which plot index. Pure; mutates the state it is given.

export type State = { count: number, owners: { [number]: number } }

local Plots = {}

Plots.COUNT = 6

function Plots.new(count: number?): State
	return { count = count or Plots.COUNT, owners = {} }
end

function Plots.plotOf(state: State, userId: number): number?
	for index = 1, state.count do
		if state.owners[index] == userId then
			return index
		end
	end
	return nil
end

function Plots.ownerOf(state: State, index: number): number?
	return state.owners[index]
end

function Plots.freeCount(state: State): number
	local free = 0
	for index = 1, state.count do
		if state.owners[index] == nil then
			free += 1
		end
	end
	return free
end

-- Returns the player's existing plot, else the lowest free one, else nil.
function Plots.assign(state: State, userId: number): number?
	local existing = Plots.plotOf(state, userId)
	if existing ~= nil then
		return existing
	end
	for index = 1, state.count do
		if state.owners[index] == nil then
			state.owners[index] = userId
			return index
		end
	end
	return nil
end

-- Frees and returns the player's plot, nil if they had none.
function Plots.release(state: State, userId: number): number?
	local index = Plots.plotOf(state, userId)
	if index ~= nil then
		state.owners[index] = nil
	end
	return index
end

return table.freeze(Plots)
