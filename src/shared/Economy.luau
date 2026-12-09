--!strict
-- Pure economy math: no Roblox APIs, so Lune tests it outside Studio.

export type Config = {
	baseIncome: number, -- cash per second at upgrade level 0, no rebirths
	upgradeBaseCost: number, -- cost of the first upgrade
	upgradeGrowth: number, -- each upgrade costs this many times the previous one
	rebirthBaseCost: number, -- cash needed for the first rebirth
	rebirthGrowth: number, -- each rebirth costs this many times the previous one
	rebirthBonus: number, -- income bonus per rebirth (0.5 = +50%)
}

local Economy = {}

Economy.DEFAULT = table.freeze({
	baseIncome = 1,
	upgradeBaseCost = 10,
	upgradeGrowth = 1.15,
	rebirthBaseCost = 10_000,
	rebirthGrowth = 3,
	rebirthBonus = 0.5,
}) :: Config

local function assertWhole(name: string, value: number)
	assert(
		value >= 0 and value < math.huge and value == math.floor(value),
		`{name} must be a whole number >= 0, got {value}`
	)
end

-- Cost of buying the next upgrade when the player is at `level`.
function Economy.upgradeCost(config: Config, level: number): number
	assertWhole("level", level)
	return math.floor(config.upgradeBaseCost * config.upgradeGrowth ^ level)
end

-- Cash needed for the next rebirth after `rebirths` rebirths.
function Economy.rebirthCost(config: Config, rebirths: number): number
	assertWhole("rebirths", rebirths)
	return math.floor(config.rebirthBaseCost * config.rebirthGrowth ^ rebirths)
end

-- Cash per second. `multiplier` covers boosts such as a 2x Cash game pass.
function Economy.incomePerSecond(config: Config, level: number, rebirths: number, multiplier: number?): number
	assertWhole("level", level)
	assertWhole("rebirths", rebirths)
	local boost = multiplier or 1
	assert(boost > 0 and boost < math.huge, `multiplier must be > 0 and finite, got {boost}`)
	return config.baseIncome * (level + 1) * (1 + rebirths * config.rebirthBonus) * boost
end

return table.freeze(Economy)
