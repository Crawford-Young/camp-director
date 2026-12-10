--!strict
-- Picks a camper name no one in the camp is using. Pure; callers pass the roll in.

local CamperNames = {}

-- `used` is the set of names in the camp; `roll` is uniform in [0, 1). When every name is taken the
-- result is a numbered form of the rolled name ("Cleo 2"), using the lowest number not in use.
function CamperNames.pick(names: { string }, used: { [string]: boolean }, roll: number): string
	assert(#names > 0, "names must not be empty")
	assert(roll >= 0 and roll < 1, `roll must be in [0, 1), got {roll}`)
	local free = {}
	for _, name in names do
		if not used[name] then
			table.insert(free, name)
		end
	end
	if #free > 0 then
		return free[math.floor(roll * #free) + 1]
	end
	local base = names[math.floor(roll * #names) + 1]
	local n = 2
	while used[`{base} {n}`] do
		n += 1
	end
	return `{base} {n}`
end

return table.freeze(CamperNames)
