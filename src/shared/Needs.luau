--!strict
-- Camper needs (fun, food, rest): drain, fill and activity choice. Pure; callers pass values in.

export type NeedName = "fun" | "food" | "rest"
export type Needs = { fun: number, food: number, rest: number }

local Needs = {}

Needs.NAMES = table.freeze({ "fun", "food", "rest" }) :: { NeedName }
Needs.MAX = 100
Needs.DRAIN = table.freeze({ fun = 1.2, food = 0.9, rest = 0.7 }) :: Needs
Needs.FILL_RATE = 15

function Needs.full(): Needs
	return { fun = Needs.MAX, food = Needs.MAX, rest = Needs.MAX }
end

-- Drains every need except `except` for `dt` seconds, clamped at 0.
function Needs.drain(needs: Needs, dt: number, except: NeedName?): Needs
	assert(dt >= 0 and dt < math.huge, `dt must be >= 0 and finite, got {dt}`)
	local out = table.clone(needs)
	for _, name in Needs.NAMES do
		if name ~= except then
			out[name] = math.max(0, needs[name] - Needs.DRAIN[name] * dt)
		end
	end
	return out
end

function Needs.fill(needs: Needs, name: NeedName, amount: number): Needs
	assert(amount >= 0, `amount must be >= 0, got {amount}`)
	local out = table.clone(needs)
	out[name] = math.min(Needs.MAX, needs[name] + amount)
	return out
end

-- The lowest need and its value; ties go to the earlier name in NAMES.
function Needs.lowest(needs: Needs): (NeedName, number)
	local bestName = Needs.NAMES[1]
	local bestValue = needs[bestName]
	for _, name in Needs.NAMES do
		if needs[name] < bestValue then
			bestName, bestValue = name, needs[name]
		end
	end
	return bestName, bestValue
end

function Needs.isDepleted(needs: Needs): boolean
	for _, name in Needs.NAMES do
		if needs[name] <= 0 then
			return true
		end
	end
	return false
end

-- Mean of the needs over MAX, 0..1.
function Needs.happiness(needs: Needs): number
	return (needs.fun + needs.food + needs.rest) / 3 / Needs.MAX
end

-- Raises each need to at least `floor`; never lowers one.
function Needs.restore(needs: Needs, floor: number): Needs
	return {
		fun = math.max(needs.fun, floor),
		food = math.max(needs.food, floor),
		rest = math.max(needs.rest, floor),
	}
end

-- Picks an owned activity for the lowest need that has one; `roll` in [0, 1) chooses among candidates.
function Needs.chooseActivity(
	needs: Needs,
	owned: { [string]: boolean },
	catalog: { { id: string, need: NeedName } },
	roll: number?
): string?
	local r = roll or 0
	assert(r >= 0 and r < 1, `roll must be in [0, 1), got {r}`)
	local order = table.clone(Needs.NAMES)
	-- table.sort is not stable, so break ties by position explicitly.
	local position = {}
	for i, name in Needs.NAMES do
		position[name] = i
	end
	table.sort(order, function(a: NeedName, b: NeedName)
		if needs[a] ~= needs[b] then
			return needs[a] < needs[b]
		end
		return position[a] < position[b]
	end)
	for _, name in order do
		local candidates = {}
		for _, entry in catalog do
			if entry.need == name and owned[entry.id] then
				table.insert(candidates, entry.id)
			end
		end
		if #candidates > 0 then
			return candidates[math.floor(r * #candidates) + 1]
		end
	end
	return nil
end

return table.freeze(Needs)
