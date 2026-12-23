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
		shop = HudLayout.shop(width, height),
		shopToggle = HudLayout.shopToggle(width, height),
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
			local shop = HudLayout.shop(width, height)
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
		expect(HudLayout.shop(667, 317)).toEqual({ x = 183, y = 12, width = 300, height = 241 })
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
					expect(covers(panel, HudLayout.shopToggle(width, height))).toBe(false)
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
