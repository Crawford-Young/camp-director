--!strict
-- Where each piece of the HUD stands, from the size of the ScreenGui's area (the screen under Roblox's top bar, which
-- the HUD and Roblox's touch controls share). With touch on, the camper list, the shop and its two buttons stay off
-- Roblox's jump button.

export type Rect = { x: number, y: number, width: number, height: number }

local HudLayout = {}

-- The camper list's title, one row, the space between rows and the list's padding.
HudLayout.ROSTER_TITLE = 36
HudLayout.ROSTER_ROW = 20
HudLayout.ROSTER_GAP = 2
HudLayout.ROSTER_PAD = 10

local EDGE = 12
local ROSTER_WIDTH, ROSTER_MAX = 240, 300
-- Kept free under the list on a short screen: the Sound button's row, its gap to the screen's edge and one above it.
local ROSTER_CLEAR = 52
local JUMP_CLEAR = 8
local SHOP_WIDTH, SHOP_HEIGHT = 300, 380
-- The open shop's bottom edge, above the Shop button.
local SHOP_RISE = 64
local SOUND_WIDTH, SOUND_LEAST = 110, 80 -- the least its words fit in
local PANEL_WIDTH, PANEL_FOLDED = 300, 48 -- folded: high enough for the title alone
-- With less than this under the camper list, the test panel has more room at the top.
local PANEL_LEAST = 200
-- The shop's outfit card: how wide beside the rows, and how tall over them on a screen too narrow for that.
local CARD_LEAST, CARD_MOST, CARD_TALL = 140, 220, 170
local CARD_GAP, CARD_PAD = 8, 8
-- On a screen too low to stack them: the card's width, and the narrowest rows that still read.
local CARD_NARROW, ROWS_NARROW = 132, 200
-- The lowest stacked rows worth having: the Back row, one outfit and the panel's padding.
local ROWS_LEAST = 2 * 38 + 6 + 2 * 10
-- A card this wide has its words beside the figure.
local CARD_WIDE = 280

local function rect(x: number, y: number, width: number, height: number): Rect
	return { x = x, y = y, width = math.max(0, width), height = math.max(0, height) }
end

-- Roblox's own jump button (PlayerScripts, TouchJump's ResizeJumpButton), as it is without avatar abilities.
function HudLayout.jumpButton(width: number, height: number): Rect
	local small = math.min(width, height) <= 500
	local size = if small then 70 else 120
	local y = if small then height - size - 20 else height - size * 1.75
	return rect(width - (size * 1.5 - 10), y, size, size)
end

-- The camp's figures and team: they grow with their lines, so the height is only the screen left for them.
function HudLayout.column(_width: number, height: number): Rect
	return rect(EDGE, EDGE, 250, height - EDGE)
end

-- The camper list, with `count` rows listed (0 while folded).
function HudLayout.roster(width: number, height: number, touch: boolean, count: number): Rect
	local room = math.min(ROSTER_MAX, height - EDGE - ROSTER_CLEAR)
	if touch then
		room = math.min(room, HudLayout.jumpButton(width, height).y - JUMP_CLEAR - EDGE)
	end
	local content = 2 * HudLayout.ROSTER_PAD
		+ HudLayout.ROSTER_TITLE
		+ count * (HudLayout.ROSTER_ROW + HudLayout.ROSTER_GAP)
	return rect(width - EDGE - ROSTER_WIDTH, EDGE, ROSTER_WIDTH, math.min(room, content))
end

local function covers(a: Rect, b: Rect): boolean
	return math.min(a.x + a.width, b.x + b.width) > math.max(a.x, b.x)
		and math.min(a.y + a.height, b.y + b.height) > math.max(a.y, b.y)
end

-- With touch, it ends above the jump button and the Sound button wherever it would reach them. Its top stays put, so
-- it never reaches anything more than it would at full height.
function HudLayout.shop(width: number, height: number, touch: boolean): Rect
	local tall = math.max(0, math.min(SHOP_HEIGHT, height - SHOP_RISE - EDGE))
	local shop = rect(width // 2 - SHOP_WIDTH / 2, height - SHOP_RISE - tall, SHOP_WIDTH, tall)
	if touch then
		local bottom = shop.y + shop.height
		for _, button in { HudLayout.jumpButton(width, height), HudLayout.sound(width, height, touch) } do
			if covers(shop, button) then
				bottom = math.min(bottom, button.y - JUMP_CLEAR)
			end
		end
		shop.height = math.max(0, bottom - shop.y)
	end
	return shop
end

-- Centred, moved left only on a screen so narrow that it would reach the jump button.
function HudLayout.shopToggle(width: number, height: number, touch: boolean): Rect
	local toggle = rect(width // 2 - 80, height - EDGE - 44, 160, 44)
	local jump = HudLayout.jumpButton(width, height)
	if touch and covers(toggle, jump) then
		toggle.x = jump.x - JUMP_CLEAR - toggle.width
	end
	return toggle
end

-- Beside the Shop button: the left column can be as tall as a phone, and the bottom corners are for the thumbs.
-- Narrower where the jump button is close, on the smallest phones. Where it would run off the screen or over the jump
-- button, as on a phone held upright, it stands above the Shop button: right of the left column if there is room there,
-- else centred on the button.
function HudLayout.sound(width: number, height: number, touch: boolean): Rect
	local x = width // 2 + 88
	local jump = HudLayout.jumpButton(width, height)
	local wide = if touch then jump.x - JUMP_CLEAR - x else SOUND_WIDTH
	local usual =
		rect(x, height - EDGE - 32, if wide < SOUND_LEAST then SOUND_WIDTH else math.min(SOUND_WIDTH, wide), 32)
	if not touch or (usual.x + usual.width <= width and not covers(usual, jump)) then
		return usual
	end
	local toggle = HudLayout.shopToggle(width, height, touch)
	local y = toggle.y - JUMP_CLEAR - 32
	local column = HudLayout.column(width, height)
	local clear = column.x + column.width + JUMP_CLEAR
	local room = jump.x - JUMP_CLEAR - clear
	if room >= SOUND_LEAST then
		return rect(clear, y, math.min(SOUND_WIDTH, room), 32)
	end
	return rect(toggle.x + (toggle.width - SOUND_WIDTH) / 2, y, SOUND_WIDTH, 32)
end

-- Whether the test panel (Studio only) fits in the corner under the camper list at its longest.
function HudLayout.testPanelFits(height: number): boolean
	return height - ROSTER_MAX - 3 * EDGE >= PANEL_LEAST
end

-- In that corner, or on a screen too low for it, over the left of the HUD, clear of the camper list and jump button.
function HudLayout.testPanel(width: number, height: number, open: boolean): Rect
	if HudLayout.testPanelFits(height) then
		local tall = if open then height - ROSTER_MAX - 3 * EDGE else PANEL_FOLDED
		return rect(width - EDGE - PANEL_WIDTH, height - EDGE - tall, PANEL_WIDTH, tall)
	end
	local tall = if open then height - EDGE - SHOP_RISE else PANEL_FOLDED
	return rect(width - EDGE - ROSTER_WIDTH - JUMP_CLEAR - PANEL_WIDTH, EDGE, PANEL_WIDTH, tall)
end

-- The shop on its outfits, and the card that shows the picked one, clear of the Shop and jump buttons. The card stands
-- to the right of the rows, the shop moving left only as far as that needs; on a phone held upright it goes over them.
function HudLayout.wardrobe(width: number, height: number): { shop: Rect, card: Rect }
	local jump = HudLayout.jumpButton(width, height)
	local shop = HudLayout.shop(width, height, false)
	local right = math.min(width - EDGE, jump.x - JUMP_CLEAR)
	local room = right - EDGE - SHOP_WIDTH - CARD_GAP
	if room >= CARD_LEAST then
		local card = math.min(CARD_MOST, room)
		local x = math.max(EDGE, math.min(shop.x, right - SHOP_WIDTH - CARD_GAP - card))
		return {
			shop = rect(x, shop.y, SHOP_WIDTH, shop.height),
			card = rect(x + SHOP_WIDTH + CARD_GAP, shop.y, card, shop.height),
		}
	end
	local bottom = height - SHOP_RISE
	if jump.x < shop.x + SHOP_WIDTH then
		bottom = math.min(bottom, jump.y - JUMP_CLEAR)
	end
	local tall = math.max(0, math.min(SHOP_HEIGHT, bottom - EDGE))
	local under = CARD_TALL + CARD_GAP
	local narrow = math.min(SHOP_WIDTH, right - EDGE - CARD_GAP - CARD_NARROW)
	if tall - under < ROWS_LEAST and narrow >= ROWS_NARROW then
		return {
			shop = rect(EDGE, shop.y, narrow, shop.height),
			card = rect(EDGE + narrow + CARD_GAP, shop.y, CARD_NARROW, shop.height),
		}
	end
	return {
		card = rect(shop.x, bottom - tall, SHOP_WIDTH, math.min(CARD_TALL, tall)),
		shop = rect(shop.x, bottom - tall + under, SHOP_WIDTH, tall - under),
	}
end

-- Where the outfit card's pieces stand in it: the figure beside the words in a wide card, over them in a tall one.
function HudLayout.outfitCard(width: number, height: number): { figure: Rect, name: Rect, how: Rect, action: Rect }
	local inner = width - 2 * CARD_PAD
	if width >= CARD_WIDE then
		local figure = rect(CARD_PAD, CARD_PAD, 120, height - 2 * CARD_PAD)
		local x = figure.x + figure.width + CARD_GAP
		local words = width - CARD_PAD - x
		return {
			figure = figure,
			name = rect(x, CARD_PAD, words, 40),
			how = rect(x, CARD_PAD + 44, words, 20),
			action = rect(x, height - CARD_PAD - 38, words, 38),
		}
	end
	local action = rect(CARD_PAD, height - CARD_PAD - 32, inner, 32)
	local how = rect(CARD_PAD, action.y - 18, inner, 16)
	local name = rect(CARD_PAD, how.y - 34, inner, 32)
	return {
		figure = rect(CARD_PAD, CARD_PAD, inner, name.y - 4 - CARD_PAD),
		name = name,
		how = how,
		action = action,
	}
end

-- A long notice wraps and grows down from this height.
function HudLayout.toast(width: number, _height: number): Rect
	return rect(width // 2 - 230, EDGE, 460, 40)
end

return HudLayout
