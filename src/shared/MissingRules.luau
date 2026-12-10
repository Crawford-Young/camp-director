--!strict
-- Rules for campers going missing, counselor supervision and rescue. Pure; callers pass values in.

export type Reason = "unhappy" | "wandered"

local MissingRules = {}

MissingRules.WANDER_CHANCE_PER_SECOND = 1 / 120
MissingRules.RESCUE_RANGE = 12
MissingRules.RETURN_FLOOR = 60

-- Campers the counselors can supervise at once.
function MissingRules.slots(counselors: number, perCounselor: number): number
	assert(
		counselors >= 0 and counselors < math.huge and counselors == math.floor(counselors),
		`counselors must be a whole number >= 0, got {counselors}`
	)
	return counselors * perCounselor
end

-- The first `slots` ids of `order` (arrival order) are supervised.
function MissingRules.supervised(order: { string }, slots: number): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for i, id in order do
		if i > slots then
			break
		end
		out[id] = true
	end
	return out
end

function MissingRules.isOutside(dx: number, dz: number, halfSize: number): boolean
	return math.abs(dx) > halfSize or math.abs(dz) > halfSize
end

-- Seconds a rescued camper cannot wander off by the random roll.
MissingRules.RESCUE_GRACE = 30

-- Whether an unsupervised camper wanders off this tick; `roll` is uniform in [0, 1).
-- `graceLeft` is the seconds of rescue grace remaining; while positive the camper stays put.
function MissingRules.wanders(
	supervised: boolean,
	dt: number,
	roll: number,
	chancePerSecond: number?,
	graceLeft: number?
): boolean
	if supervised or (graceLeft ~= nil and graceLeft > 0) then
		return false
	end
	local p = chancePerSecond or MissingRules.WANDER_CHANCE_PER_SECOND
	return roll < 1 - (1 - p) ^ dt
end

-- Why a camper counts as missing, if at all. A supervised depleted camper is topped up by the caller.
function MissingRules.check(
	camper: { depleted: boolean, dx: number, dz: number, supervised: boolean },
	halfSize: number
): Reason?
	if MissingRules.isOutside(camper.dx, camper.dz, halfSize) then
		return "wandered"
	end
	if camper.depleted and not camper.supervised then
		return "unhappy"
	end
	return nil
end

function MissingRules.canRescue(distance: number, range: number?): boolean
	return distance <= (range or MissingRules.RESCUE_RANGE)
end

return table.freeze(MissingRules)
