--!strict
-- How campers and counselors look: skin, shirt and shorts colours as { r, g, b } (0-255) and a body scale, picked
-- deterministically from a camper's arrival order or a counselor's index. Campers wear camp-bright shirts (never
-- the counselor green) at a kid's scale; counselors wear the green with khaki shorts at nearly a player's height,
-- the head counselor a darker green. Server Rigs turns a look into a character rig.

export type Rgb = { number }
export type Look = { skin: Rgb, shirt: Rgb, shorts: Rgb, scale: number }

local Looks = {}

Looks.SKINS = table.freeze({
	table.freeze({ 255, 220, 177 }),
	table.freeze({ 234, 192, 134 }),
	table.freeze({ 198, 134, 66 }),
	table.freeze({ 141, 85, 36 }),
	table.freeze({ 92, 56, 30 }),
}) :: { Rgb }

Looks.SHIRTS = table.freeze({
	table.freeze({ 231, 76, 60 }), -- red
	table.freeze({ 52, 152, 219 }), -- blue
	table.freeze({ 241, 196, 15 }), -- yellow
	table.freeze({ 155, 89, 182 }), -- purple
	table.freeze({ 26, 188, 156 }), -- teal
	table.freeze({ 230, 126, 34 }), -- orange
	table.freeze({ 255, 105, 180 }), -- pink
	table.freeze({ 245, 245, 240 }), -- white
}) :: { Rgb }

Looks.SHORTS = table.freeze({
	table.freeze({ 44, 62, 80 }), -- navy
	table.freeze({ 70, 110, 160 }), -- denim
	table.freeze({ 120, 120, 125 }), -- grey
}) :: { Rgb }

Looks.KHAKI = table.freeze({ 195, 176, 145 }) :: Rgb
local COUNSELOR_GREEN = table.freeze({ 39, 174, 96 }) :: Rgb
local HEAD_GREEN = table.freeze({ 24, 110, 60 }) :: Rgb

-- Kids' scales, cycled by arrival order; counselors stand at COUNSELOR_SCALE (a player is 1).
local CAMPER_SCALES = { 0.72, 0.77, 0.82 }
local COUNSELOR_SCALE = 0.95

-- Camper `order` (1, 2, ...): the shirt steps every camper, so neighbours in arrival order never match; skin and
-- scale cycle on their own periods and the shorts step once per round of shirts, so looks repeat rarely.
function Looks.camper(order: number): Look
	local i = order - 1
	return {
		skin = Looks.SKINS[i % #Looks.SKINS + 1],
		shirt = Looks.SHIRTS[i % #Looks.SHIRTS + 1],
		shorts = Looks.SHORTS[(i // #Looks.SHIRTS) % #Looks.SHORTS + 1],
		scale = CAMPER_SCALES[i % #CAMPER_SCALES + 1],
	}
end

-- Counselor `index` (1, 2, ...): the counselor green, or the head counselor's darker green.
function Looks.counselor(index: number, isHead: boolean): Look
	return {
		skin = Looks.SKINS[(index - 1) % #Looks.SKINS + 1],
		shirt = if isHead then HEAD_GREEN else COUNSELOR_GREEN,
		shorts = Looks.KHAKI,
		scale = COUNSELOR_SCALE,
	}
end

return Looks
