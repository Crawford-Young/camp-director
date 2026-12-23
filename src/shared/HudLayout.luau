--!strict
-- Where each piece of the HUD stands, from the size of the ScreenGui's area (the screen under Roblox's top bar, which
-- the HUD and Roblox's touch controls share). With touch on, the camper list ends above Roblox's jump button.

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

local function rect(x: number, y: number, width: number, height: number): Rect
	return { x = x, y = y, width = math.max(0, width), height = math.max(0, height) }
end

-- Roblox's own jump button (PlayerScripts, TouchJump's ResizeJumpButton).
function HudLayout.jumpButton(width: number, height: number): Rect
	local small = math.min(width, height) <= 500
	local size = if small then 70 else 120
	local y = if small then height - size - 20 else height - size * 1.75
	return rect(width - (size * 1.5 - 10), y, size, size)
end

-- The camp's figures and team: as tall as their lines, so only the most they can be is given.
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

function HudLayout.shop(width: number, height: number): Rect
	local tall = math.max(0, math.min(SHOP_HEIGHT, height - SHOP_RISE - EDGE))
	return rect(width // 2 - SHOP_WIDTH / 2, height - SHOP_RISE - tall, SHOP_WIDTH, tall)
end

function HudLayout.shopToggle(width: number, height: number): Rect
	return rect(width // 2 - 80, height - EDGE - 44, 160, 44)
end

-- Beside the Shop button: the left column can be as tall as a phone, and the bottom corners are for the thumbs.
function HudLayout.sound(width: number, height: number): Rect
	return rect(width // 2 + 88, height - EDGE - 32, 110, 32)
end

-- A long notice wraps and grows down from this height.
function HudLayout.toast(width: number, _height: number): Rect
	return rect(width // 2 - 230, EDGE, 460, 40)
end

return HudLayout
