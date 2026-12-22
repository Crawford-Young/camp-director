--!strict
-- How campers and counselors look: skin, shirt and shorts colours as { r, g, b } (0-255) and a body scale, picked
-- deterministically from a camper's arrival order or a counselor's index. Campers wear camp-bright shirts (never
-- the counselor green) at a kid's scale; counselors wear the director's outfit (Shared.Outfits; Classic Green, the
-- green with khaki shorts, by default) at nearly a player's height, the head counselor a darker shade of its shirt.
-- Server Rigs turns a look into a character rig.

local Outfits = require("./Outfits")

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
-- The head counselor's shirt is the outfit's shirt at this share of its brightness (unless the outfit names one).
Looks.HEAD_SHADE = 0.63

-- Kids' scales, cycled by arrival order; counselors stand at COUNSELOR_SCALE (a player is 1).
Looks.CAMPER_SCALES = table.freeze({ 0.72, 0.77, 0.82 }) :: { number }
local COUNSELOR_SCALE = 0.95

-- Camper `order` (1, 2, ...): the shirt steps every camper, so neighbours in arrival order never match; skin and
-- scale cycle on their own periods and the shorts step once per round of shirts, so looks repeat rarely.
function Looks.camper(order: number): Look
	local i = order - 1
	return {
		skin = Looks.SKINS[i % #Looks.SKINS + 1],
		shirt = Looks.SHIRTS[i % #Looks.SHIRTS + 1],
		shorts = Looks.SHORTS[(i // #Looks.SHIRTS) % #Looks.SHORTS + 1],
		scale = Looks.CAMPER_SCALES[i % #Looks.CAMPER_SCALES + 1],
	}
end

-- A darker shade of `colour`: every channel at HEAD_SHADE, rounded.
function Looks.headShade(colour: Rgb): Rgb
	local shade = {}
	for c = 1, 3 do
		shade[c] = math.floor(colour[c] * Looks.HEAD_SHADE + 0.5)
	end
	return table.freeze(shade)
end

-- Counselor `index` (1, 2, ...) in outfit `outfitId` (Classic Green when nil or unknown): its shirt and shorts, the
-- head counselor in a darker shirt. Skin and scale never depend on the outfit.
function Looks.counselor(index: number, isHead: boolean, outfitId: string?): Look
	local outfit = Outfits.get(outfitId) or Outfits.get(Outfits.DEFAULT) :: Outfits.Outfit
	return {
		skin = Looks.SKINS[(index - 1) % #Looks.SKINS + 1],
		shirt = if isHead then outfit.head or Looks.headShade(outfit.shirt) else outfit.shirt,
		shorts = outfit.shorts,
		scale = COUNSELOR_SCALE,
	}
end

return Looks
