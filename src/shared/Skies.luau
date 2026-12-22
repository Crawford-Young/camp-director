--!strict
-- The light by the hour of the camp day (camp-director#11): the numbers server/Sky puts on Lighting and its effects,
-- blended between a few hours' looks. 16.8 is the golden late afternoon the valley was built under; the night stays
-- light enough to walk by. Pure.

export type Rgb = { number } -- 0 to 255 each
export type Look = {
	brightness: number,
	ambient: Rgb, -- the light inside
	outdoor: Rgb, -- the light in the open, sun or not
	shift: Rgb, -- the sun's own colour
	air: Rgb, -- Atmosphere.Color
	decay: Rgb, -- Atmosphere.Decay, away from the sun
	density: number,
	glare: number,
	haze: number,
	saturation: number,
	tint: Rgb, -- the grading over the whole picture
	rays: number,
}

local Skies = {}

-- The clock hours lamps and flashlights are lit from and until.
Skies.LAMPS_ON = 18
Skies.LAMPS_OFF = 6.5

local function look(l: Look): Look
	return table.freeze(l)
end

local NIGHT = look({
	brightness = 1.2,
	ambient = { 62, 66, 88 },
	outdoor = { 84, 94, 132 },
	shift = { 150, 170, 220 },
	air = { 90, 104, 146 },
	decay = { 48, 54, 86 },
	density = 0.3,
	glare = 0,
	haze = 1.2,
	saturation = 0.05,
	tint = { 222, 230, 255 },
	rays = 0,
})
local DAWN = look({
	brightness = 1.8,
	ambient = { 72, 66, 70 },
	outdoor = { 128, 122, 134 },
	shift = { 255, 206, 170 },
	air = { 226, 186, 170 },
	decay = { 116, 106, 138 },
	density = 0.33,
	glare = 0.3,
	haze = 2,
	saturation = 0.12,
	tint = { 255, 238, 228 },
	rays = 0.06,
})
local DAY = look({
	brightness = 2.8,
	ambient = { 78, 78, 80 },
	outdoor = { 156, 156, 156 },
	shift = { 255, 246, 232 },
	air = { 200, 210, 222 },
	decay = { 110, 124, 146 },
	density = 0.27,
	glare = 0.15,
	haze = 1.3,
	saturation = 0.15,
	tint = { 255, 250, 242 },
	rays = 0.04,
})
local GOLDEN = look({
	brightness = 2.4,
	ambient = { 72, 64, 60 },
	outdoor = { 150, 136, 122 },
	shift = { 255, 222, 186 },
	air = { 214, 192, 170 },
	decay = { 118, 110, 128 },
	density = 0.3,
	glare = 0.35,
	haze = 1.8,
	saturation = 0.18,
	tint = { 255, 240, 222 },
	rays = 0.08,
})
local SUNSET = look({
	brightness = 1.7,
	ambient = { 70, 60, 66 },
	outdoor = { 122, 106, 124 },
	shift = { 255, 176, 130 },
	air = { 226, 160, 136 },
	decay = { 98, 82, 124 },
	density = 0.33,
	glare = 0.4,
	haze = 2,
	saturation = 0.18,
	tint = { 255, 230, 216 },
	rays = 0.06,
})

-- In hour order; the last blends round midnight into the first.
local HOURS: { { at: number, look: Look } } = {
	{ at = 5, look = NIGHT },
	{ at = 6.2, look = DAWN },
	{ at = 9, look = DAY },
	{ at = 14, look = DAY },
	{ at = 16.8, look = GOLDEN },
	{ at = 18, look = SUNSET },
	{ at = 20, look = NIGHT },
}

local function mix(a: any, b: any, t: number): any
	if type(a) == "table" then
		return { mix(a[1], b[1], t), mix(a[2], b[2], t), mix(a[3], b[3], t) }
	end
	return a + (b - a) * t
end

-- The light at clock hour `clock`, in [0, 24).
function Skies.at(clock: number): Look
	assert(clock >= 0 and clock < 24, `clock must be in [0, 24), got {clock}`)
	local from, to = HOURS[#HOURS], HOURS[1]
	for i = 1, #HOURS - 1 do
		if clock >= HOURS[i].at and clock < HOURS[i + 1].at then
			from, to = HOURS[i], HOURS[i + 1]
			break
		end
	end
	local t = ((clock - from.at) % 24) / ((to.at - from.at) % 24)
	local out: any = {}
	for key, value in from.look :: any do
		out[key] = mix(value, (to.look :: any)[key], t)
	end
	return out
end

-- Whether lamps and flashlights are lit at clock hour `clock`.
function Skies.lampsLit(clock: number): boolean
	return clock >= Skies.LAMPS_ON or clock < Skies.LAMPS_OFF
end

return table.freeze(Skies)
