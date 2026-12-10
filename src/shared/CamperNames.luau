--!strict
-- Camper names, unique within a camp so the camper list is never ambiguous.

local CamperNames = {}

CamperNames.POOL = table.freeze({
	"Ava",
	"Ben",
	"Cleo",
	"Dev",
	"Eli",
	"Fern",
	"Gus",
	"Hana",
	"Ivy",
	"Jay",
	"Kai",
	"Lena",
	"Milo",
	"Nia",
	"Omar",
	"Pip",
	"Quinn",
	"Rosa",
	"Sam",
	"Tess",
	"Uma",
	"Vic",
	"Wren",
	"Yuki",
	"Zed",
}) :: { string }

-- Picks a name from `pool` that isn't in `inUse`, using `roll` in [0, 1). When every name is
-- taken, numbers the rolled name ("Ava 2", "Ava 3", ...) until it is free.
function CamperNames.pick(pool: { string }, inUse: { [string]: boolean }, roll: number): string
	assert(#pool > 0, "pool must not be empty")
	assert(roll >= 0 and roll < 1, `roll must be in [0, 1), got {roll}`)
	local free = {}
	for _, name in pool do
		if not inUse[name] then
			table.insert(free, name)
		end
	end
	if #free > 0 then
		return free[math.floor(roll * #free) + 1]
	end
	local base = pool[math.floor(roll * #pool) + 1]
	local n = 2
	while inUse[`{base} {n}`] do
		n += 1
	end
	return `{base} {n}`
end

return table.freeze(CamperNames)
