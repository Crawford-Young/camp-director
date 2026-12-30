--!strict
local Harness = require("./harness")
local HudLayout = require("../src/shared/HudLayout")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- Roblox's top bar (TopBar.Constants): the HUD's ScreenGui and the TouchGui both start under it.
local TOP_BAR = 58
-- Enough campers that the list is as long as it gets.
local MANY = 40

local function area(width: number, height: number): (number, number)
	return width, height - TOP_BAR
end

local function covers(a: HudLayout.Rect, b: HudLayout.Rect): boolean
	return math.min(a.x + a.width, b.x + b.width) > math.max(a.x, b.x)
		and math.min(a.y + a.height, b.y + b.height) > math.max(a.y, b.y)
end

local function pieces(width: number, height: number, touch: boolean): { [string]: HudLayout.Rect }
	return {
		column = HudLayout.column(width, height),
		roster = HudLayout.roster(width, height, touch, MANY),
		shop = HudLayout.shop(width, height, touch),
		shopToggle = HudLayout.shopToggle(width, height, touch),
		sound = HudLayout.sound(width, height, touch),
		toast = HudLayout.toast(width, height),
	}
end

local DEVICES = {
	{ name = "the smallest phone", width = 568, height = 320 },
	{ name = "a small phone", width = 667, height = 375 },
	{ name = "a large phone", width = 932, height = 430 },
	{ name = "a tablet", width = 1180, height = 820 },
}

describe("HudLayout.jumpButton", function()
	it("is Roblox's 70 px button near the corner on a small screen", function()
		expect(HudLayout.jumpButton(667, 317)).toEqual({ x = 572, y = 227, width = 70, height = 70 })
	end)
	it("is still small with a shorter side of exactly 500", function()
		expect(HudLayout.jumpButton(900, 500).width).toBe(70)
	end)
	it("is the 120 px button higher up on a big screen", function()
		expect(HudLayout.jumpButton(1180, 762)).toEqual({ x = 1010, y = 552, width = 120, height = 120 })
	end)
	it("goes by the shorter side, which is the width in portrait", function()
		expect(HudLayout.jumpButton(375, 609).width).toBe(70)
	end)
end)

describe("HudLayout on touch devices", function()
	for _, device in DEVICES do
		local width, height = area(device.width, device.height)
		local jump = HudLayout.jumpButton(width, height)
		for name, rect in pieces(width, height, true) do
			it(`keeps the {name} off the jump button on {device.name}`, function()
				expect(covers(rect, jump)).toBe(false)
			end)
		end
		it(`keeps the open shop on screen on {device.name}`, function()
			local shop = HudLayout.shop(width, height, true)
			expect(shop.y >= 0).toBe(true)
			expect(shop.y + shop.height <= height).toBe(true)
		end)
		it(`keeps the camper list clear of the Sound button on {device.name}`, function()
			local roster = HudLayout.roster(width, height, true, MANY)
			expect(covers(roster, HudLayout.sound(width, height, true))).toBe(false)
		end)
	end
	it("ends the camper list just above the jump button on a small phone", function()
		expect(HudLayout.roster(667, 317, true, MANY)).toEqual({ x = 415, y = 12, width = 240, height = 207 })
	end)
	it("ends the camper list just above the jump button on a large phone", function()
		expect(HudLayout.roster(932, 372, true, MANY).height).toBe(262)
	end)
	it("leaves a tablet's camper list at its longest", function()
		expect(HudLayout.roster(1180, 762, true, MANY).height).toBe(300)
	end)
	it("shortens the shop to what a small phone has over its button", function()
		expect(HudLayout.shop(667, 317, true)).toEqual({ x = 183, y = 12, width = 300, height = 241 })
	end)
end)

describe("HudLayout.sound", function()
	it("narrows on the smallest phone, where the jump button is close", function()
		expect(HudLayout.sound(568, 262, true)).toEqual({ x = 372, y = 218, width = 93, height = 32 })
	end)
	it("never shrinks to nothing on a phone held upright", function()
		expect(HudLayout.sound(375, 609, true).width).toBe(110)
	end)
	it("is its full width with room for it, and without touch", function()
		expect(HudLayout.sound(667, 317, true).width).toBe(110)
		expect(HudLayout.sound(568, 262, false).width).toBe(110)
	end)
end)

describe("HudLayout.testPanel", function()
	it("fills the corner under the camper list on a desktop, and folds down to it", function()
		expect(HudLayout.testPanel(1920, 1022, true)).toEqual({ x = 1608, y = 324, width = 300, height = 686 })
		expect(HudLayout.testPanel(1920, 1022, false)).toEqual({ x = 1608, y = 962, width = 300, height = 48 })
	end)
	it("opens to a usable size at the top of a small phone, and folds to its title", function()
		expect(HudLayout.testPanel(667, 317, true)).toEqual({ x = 107, y = 12, width = 300, height = 241 })
		expect(HudLayout.testPanel(667, 317, false)).toEqual({ x = 107, y = 12, width = 300, height = 48 })
	end)
	it("leaves the corner once less than 200 px is left there", function()
		expect(HudLayout.testPanelFits(536)).toBe(true)
		expect(HudLayout.testPanelFits(535)).toBe(false)
	end)
	for _, device in DEVICES do
		local width, height = area(device.width, device.height)
		it(`is clear of the camper list, and its jump button on a phone, on {device.name}`, function()
			for _, open in { true, false } do
				local panel = HudLayout.testPanel(width, height, open)
				expect(covers(panel, HudLayout.roster(width, height, true, MANY))).toBe(false)
				if not HudLayout.testPanelFits(height) then
					expect(covers(panel, HudLayout.jumpButton(width, height))).toBe(false)
					expect(covers(panel, HudLayout.shopToggle(width, height, true))).toBe(false)
				end
				expect(panel.x >= 0 and panel.y >= 0).toBe(true)
			end
		end)
	end
end)

describe("HudLayout on a desktop", function()
	local width, height = area(1920, 1080)
	local rects = pieces(width, height, false)
	it("keeps every piece where it was", function()
		expect(rects.column).toEqual({ x = 12, y = 12, width = 250, height = 1010 })
		expect(rects.roster).toEqual({ x = 1668, y = 12, width = 240, height = 300 })
		expect(rects.shop).toEqual({ x = 810, y = 578, width = 300, height = 380 })
		expect(rects.shopToggle).toEqual({ x = 880, y = 966, width = 160, height = 44 })
		expect(rects.sound).toEqual({ x = 1048, y = 978, width = 110, height = 32 })
		expect(rects.toast).toEqual({ x = 730, y = 12, width = 460, height = 40 })
	end)
	it("makes the camper list only as tall as its rows", function()
		expect(HudLayout.roster(width, height, false, 3).height).toBe(122)
	end)
	it("is down to the title with no rows", function()
		expect(HudLayout.roster(width, height, false, 0).height).toBe(56)
	end)
	it("lets the camper list run past where a jump button would be in a short window", function()
		expect(HudLayout.roster(932, 372, false, MANY).height).toBe(300)
		expect(HudLayout.roster(667, 317, false, MANY).height).toBe(253)
	end)
	it("never has a negative size before the screen is measured", function()
		for _, rect in pieces(0, 0, true) do
			expect(rect.width >= 0 and rect.height >= 0).toBe(true)
		end
	end)
end)

-- The phones held upright too, and the screens above.
local SHOPPING = {
	{ name = "the smallest phone upright", width = 320, height = 568 },
	{ name = "a small phone upright", width = 375, height = 667 },
	{ name = "a desktop", width = 1920, height = 1080 },
}
for _, device in DEVICES do
	table.insert(SHOPPING, device)
end

local function inside(rect: HudLayout.Rect, width: number, height: number): boolean
	return rect.x >= 0 and rect.y >= 0 and rect.x + rect.width <= width and rect.y + rect.height <= height
end

-- A shop row is 38 px high with 6 between rows, and the panel pads 10 all round: the Back row and two outfits.
local ROWS = 3 * 38 + 2 * 6 + 2 * 10

describe("HudLayout.wardrobe", function()
	for _, device in SHOPPING do
		local width, height = area(device.width, device.height)
		local layout = HudLayout.wardrobe(width, height)
		it(`has the card and the rows on screen, apart, on {device.name}`, function()
			expect(inside(layout.card, width, height)).toBe(true)
			expect(inside(layout.shop, width, height)).toBe(true)
			expect(covers(layout.card, layout.shop)).toBe(false)
		end)
		it(`keeps both off the jump, Shop and Sound buttons on {device.name}`, function()
			for _, rect in { layout.card, layout.shop } do
				expect(covers(rect, HudLayout.jumpButton(width, height))).toBe(false)
				expect(covers(rect, HudLayout.shopToggle(width, height, true))).toBe(false)
				expect(covers(rect, HudLayout.sound(width, height, true))).toBe(false)
			end
		end)
		it(`leaves room for two outfit rows and a card to see on {device.name}`, function()
			expect(layout.shop.height >= ROWS).toBe(true)
			expect(layout.shop.width).toBe(300)
			expect(layout.card.width >= 140 and layout.card.height >= 150).toBe(true)
		end)
	end
	for _, low in { { 533, 262 }, { 480, 262 } } do
		local width, height = low[1], low[2]
		it(`puts narrower pieces side by side on a low {width}x{height} screen`, function()
			local layout = HudLayout.wardrobe(width, height)
			-- The Back row and at least one outfit.
			expect(layout.shop.height >= 2 * 38 + 6 + 2 * 10).toBe(true)
			expect(layout.shop.width >= 220 and layout.card.width >= 120).toBe(true)
			expect(covers(layout.card, layout.shop)).toBe(false)
			for _, rect in { layout.card, layout.shop } do
				expect(inside(rect, width, height)).toBe(true)
				expect(covers(rect, HudLayout.jumpButton(width, height))).toBe(false)
				expect(covers(rect, HudLayout.shopToggle(width, height, true))).toBe(false)
			end
			local parts = HudLayout.outfitCard(layout.card.width, layout.card.height)
			expect(parts.action.width >= 92 and parts.figure.height >= 75).toBe(true)
		end)
	end
	it("stands the card to the right of the shop where there's room", function()
		local layout = HudLayout.wardrobe(568, 262)
		expect(layout.shop).toEqual({ x = 12, y = 12, width = 300, height = 186 })
		expect(layout.card).toEqual({ x = 320, y = 12, width = 145, height = 186 })
	end)
	it("leaves a desktop's shop where it was", function()
		local layout = HudLayout.wardrobe(1920, 1022)
		expect(layout.shop).toEqual(HudLayout.shop(1920, 1022, false))
		expect(layout.card).toEqual({ x = 1118, y = 578, width = 220, height = 380 })
	end)
	it("stacks the card over the rows on a phone held upright, above the jump button", function()
		local layout = HudLayout.wardrobe(320, 510)
		expect(layout.card).toEqual({ x = 10, y = 32, width = 300, height = 170 })
		expect(layout.shop).toEqual({ x = 10, y = 210, width = 300, height = 202 })
	end)
	it("never has a negative size before the screen is measured", function()
		local layout = HudLayout.wardrobe(0, 0)
		for _, rect in { layout.card, layout.shop } do
			expect(rect.width >= 0 and rect.height >= 0).toBe(true)
		end
	end)
end)

describe("HudLayout.outfitCard", function()
	for _, device in SHOPPING do
		local width, height = area(device.width, device.height)
		local card = HudLayout.wardrobe(width, height).card
		it(`fits the figure, name, how and button in the card on {device.name}`, function()
			local parts = HudLayout.outfitCard(card.width, card.height)
			local all = { parts.figure, parts.name, parts.how, parts.action }
			for i, a in all do
				expect(inside(a, card.width, card.height)).toBe(true)
				for j, b in all do
					expect(i ~= j and covers(a, b)).toBe(false)
				end
			end
			expect(parts.figure.height >= 75 and parts.figure.width >= 75).toBe(true)
			expect(parts.action.height >= 30 and parts.action.width >= 92).toBe(true)
			expect(parts.name.height >= 32 and parts.how.height >= 16).toBe(true)
		end)
	end
	it("keeps the words the card's width in a side card wider than it is high", function()
		for _, height in { 200, 219 } do
			local parts = HudLayout.outfitCard(220, height)
			expect(parts.name.width >= 200 and parts.action.width >= 200).toBe(true)
			expect(parts.figure.height >= 75).toBe(true)
		end
	end)
	it("puts the figure beside the words in a wide card, over them in a tall one", function()
		local wide, tall = HudLayout.outfitCard(300, 170), HudLayout.outfitCard(145, 186)
		expect(wide.name.x >= wide.figure.x + wide.figure.width).toBe(true)
		expect(tall.name.y >= tall.figure.y + tall.figure.height).toBe(true)
	end)
end)

-- Phones both ways up, with Roblox's top bar off the height and without.
local PHONES = {
	{ 320, 568 },
	{ 360, 640 },
	{ 390, 844 },
	{ 430, 932 },
	{ 480, 320 },
	{ 568, 320 },
	{ 640, 360 },
	{ 844, 390 },
	{ 932, 430 },
}
-- The least width the Sound button's words fit in, and the shop's three 38 px rows, their gaps and its padding.
local SOUND_LEAST, SHOP_LEAST = 80, 3 * 38 + 2 * 6 + 2 * 10

describe("HudLayout on a phone with touch", function()
	for _, phone in PHONES do
		for _, bar in { 0, TOP_BAR } do
			local width, height = phone[1], phone[2] - bar
			local rects = {
				shop = HudLayout.shop(width, height, true),
				shopToggle = HudLayout.shopToggle(width, height, true),
				sound = HudLayout.sound(width, height, true),
				jump = HudLayout.jumpButton(width, height),
			}
			it(`keeps the shop and buttons apart and on a {width}x{height} screen`, function()
				for name, a in rects do
					expect(a.x >= 0 and a.y >= 0).toBe(true)
					expect(a.x + a.width <= width and a.y + a.height <= height).toBe(true)
					for other, b in rects do
						expect(`{name} on {other}: {name ~= other and covers(a, b)}`).toBe(`{name} on {other}: false`)
					end
				end
				expect(rects.sound.width >= SOUND_LEAST).toBe(true)
				expect(rects.shop.height >= SHOP_LEAST).toBe(true)
				expect(covers(rects.sound, HudLayout.roster(width, height, true, MANY))).toBe(false)
			end)
		end
	end
	it("stands Sound above the Shop button, and ends the shop above both, on a phone held upright", function()
		expect(HudLayout.shopToggle(390, 786, true)).toEqual({ x = 115, y = 730, width = 160, height = 44 })
		expect(HudLayout.sound(390, 786, true)).toEqual({ x = 140, y = 690, width = 110, height = 32 })
		expect(HudLayout.shop(390, 786, true)).toEqual({ x = 45, y = 342, width = 300, height = 340 })
	end)
	it("moves the Shop button off the jump button on the narrowest phone", function()
		expect(HudLayout.shopToggle(320, 510, true)).toEqual({ x = 57, y = 454, width = 160, height = 44 })
		expect(HudLayout.sound(320, 510, true)).toEqual({ x = 82, y = 414, width = 110, height = 32 })
	end)
	it("stands Sound right of the left column where a sideways phone has the room", function()
		local column = HudLayout.column(480, 262)
		expect(HudLayout.sound(480, 262, true)).toEqual({ x = 270, y = 166, width = 107, height = 32 })
		expect(covers(column, HudLayout.sound(480, 262, true))).toBe(false)
		expect(HudLayout.shop(480, 262, true)).toEqual({ x = 90, y = 12, width = 300, height = 146 })
	end)
	it("moves nothing without touch", function()
		expect(HudLayout.shop(390, 786, false)).toEqual({ x = 45, y = 342, width = 300, height = 380 })
		expect(HudLayout.shopToggle(320, 510, false)).toEqual({ x = 80, y = 454, width = 160, height = 44 })
		expect(HudLayout.sound(390, 786, false)).toEqual({ x = 283, y = 742, width = 110, height = 32 })
	end)
end)
