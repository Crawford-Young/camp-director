--!strict
-- Camp star rating and the arrival pace it drives. Pure; callers pass values in.

export type Inputs = {
	happiness: number,
	present: number,
	missing: number,
	activitiesOwned: number,
	activitiesTotal: number,
	-- Stars taken off on top: the costly fights' Fights.penalty, summed. None when omitted.
	penalty: number?,
}

local Rating = {}

Rating.MAX = 5
Rating.ARRIVAL_BASE = 20 -- seconds between arrivals at 0 stars
Rating.ARRIVAL_PER_STAR = 0.6
Rating.MISSING_PENALTY = 1

-- Stars in [0, MAX]: happiness (up to 3) plus activities owned (up to 2) minus missing campers, minus `penalty`.
function Rating.stars(inputs: Inputs): number
	assert(inputs.happiness >= 0 and inputs.happiness <= 1, `happiness must be between 0 and 1, got {inputs.happiness}`)
	local extra = inputs.penalty or 0
	assert(extra >= 0, `penalty must be >= 0, got {extra}`)
	local h = if inputs.present == 0 then 1 else inputs.happiness
	local activityShare = if inputs.activitiesTotal > 0 then inputs.activitiesOwned / inputs.activitiesTotal * 2 else 0
	local raw = h * 3 + activityShare - inputs.missing * Rating.MISSING_PENALTY - extra
	return math.clamp(raw, 0, Rating.MAX)
end

-- Rounded to the nearest half star, for display.
function Rating.halfStars(stars: number): number
	return math.floor(stars * 2 + 0.5) / 2
end

-- Seconds between camper arrivals.
function Rating.arrivalInterval(stars: number): number
	assert(stars >= 0 and stars <= Rating.MAX, `stars must be between 0 and {Rating.MAX}, got {stars}`)
	return Rating.ARRIVAL_BASE / (1 + Rating.ARRIVAL_PER_STAR * stars)
end

return table.freeze(Rating)
