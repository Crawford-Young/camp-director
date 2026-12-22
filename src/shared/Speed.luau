--!strict
-- Walking speed with the Trail Runner pass and the Trail Shoes (camp-director#13), and who can buy the shoes. Pure;
-- callers pass values in.

export type Config = {
	baseWalkSpeed: number, -- studs per second with neither (Roblox's default)
	passBonus: number, -- the pass's speed bonus (0.6 = +60%), and the most any player gets
	shoesBonus: number, -- the shoes' speed bonus
	shoesCost: number, -- camp cash, paid once: the shoes are kept across New Season
}

local Speed = {}

Speed.DEFAULT = table.freeze({
	baseWalkSpeed = 16,
	passBonus = 0.6,
	shoesBonus = 0.25,
	shoesCost = 1_000,
}) :: Config

-- Studs per second. The bonuses add up but never go past the pass, so the shoes add nothing to it.
function Speed.walkSpeed(config: Config, hasPass: boolean, hasShoes: boolean): number
	local bonus = (if hasPass then config.passBonus else 0) + (if hasShoes then config.shoesBonus else 0)
	return config.baseWalkSpeed * (1 + math.min(bonus, config.passBonus))
end

-- Whether a player can buy the shoes, else why not: "owned", "pass" (they would add nothing) or "cash".
function Speed.canBuyShoes(config: Config, cash: number, hasPass: boolean, hasShoes: boolean): (boolean, string?)
	if hasShoes then
		return false, "owned"
	end
	if hasPass then
		return false, "pass"
	end
	if cash < config.shoesCost then
		return false, "cash"
	end
	return true, nil
end

return table.freeze(Speed)
