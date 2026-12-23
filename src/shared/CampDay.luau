--!strict
-- The camp day: its blocks from wake-up to lights out, and which one it is at a given time. Pure; callers pass values in.

export type Block = { id: string, name: string, seconds: number }

export type Config = {
	sunrise: number, -- clock hour the day starts
	sunset: number, -- clock hour the night starts
	day: { Block }, -- in order; together they last from sunrise to sunset
	night: { Block }, -- in order; together they last from sunset to sunrise
}

export type Now = {
	block: Block,
	left: number, -- seconds until the next bell
	clock: number, -- hours in [0, 24), for Lighting.ClockTime
	night: boolean,
}

local CampDay = {}

-- The clock runs evenly through the daylight (45 s an hour) and three times as fast through the night.
CampDay.DEFAULT = table.freeze({
	sunrise = 6,
	sunset = 18,
	day = table.freeze({
		table.freeze({ id = "wakeUp", name = "Wake-up", seconds = 30 }), -- 6:00
		table.freeze({ id = "breakfast", name = "Breakfast", seconds = 60 }), -- 6:40
		table.freeze({ id = "morning", name = "Morning activities", seconds = 165 }), -- 8:00
		table.freeze({ id = "lunch", name = "Lunch", seconds = 60 }), -- 11:40
		table.freeze({ id = "afternoon", name = "Afternoon activities", seconds = 165 }), -- 13:00
		table.freeze({ id = "dinner", name = "Dinner", seconds = 60 }), -- 16:40
	}),
	night = table.freeze({
		table.freeze({ id = "campfire", name = "Campfire", seconds = 60 }), -- 18:00
		table.freeze({ id = "lightsOut", name = "Lights out", seconds = 120 }), -- 22:00
	}),
}) :: Config

-- How long `blocks` last together.
function CampDay.seconds(blocks: { Block }): number
	local total = 0
	for _, block in blocks do
		total += block.seconds
	end
	return total
end

-- The camp day `seconds` after the first sunrise; days repeat.
function CampDay.at(config: Config, seconds: number): Now
	assert(seconds >= 0 and seconds < math.huge, `seconds must be >= 0 and finite, got {seconds}`)
	local daylight, dark = CampDay.seconds(config.day), CampDay.seconds(config.night)
	local today = seconds % (daylight + dark)
	local night = today >= daylight
	local blocks = if night then config.night else config.day
	local length = if night then dark else daylight
	local into = if night then today - daylight else today

	local block, ends = blocks[1], 0
	for _, each in blocks do
		block = each
		ends += each.seconds
		if into < ends then
			break
		end
	end

	local from = if night then config.sunset else config.sunrise
	local hours = if night then 24 - (config.sunset - config.sunrise) else config.sunset - config.sunrise
	return { block = block, left = ends - into, clock = (from + hours * into / length) % 24, night = night }
end

-- Seconds from `seconds` after the first sunrise to the next bell, or to the next start of the block called `id`, which
-- is a day away while that block has only begun.
function CampDay.untilBlock(config: Config, seconds: number, id: string?): number
	local left = CampDay.at(config, seconds).left
	if not id then
		return left
	end
	for _ = 1, #config.day + #config.night do
		-- A little past the bell, so rounding can't leave it a moment before.
		local block = CampDay.at(config, seconds + left + 0.001).block
		if block.id == id then
			return left
		end
		left += block.seconds
	end
	error(`no block of the day is called {id}`)
end

return table.freeze(CampDay)
