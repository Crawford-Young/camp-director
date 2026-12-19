--!strict
local Harness = require("./harness")
local Looks = require("../src/shared/Looks")
local Outfits = require("../src/shared/Outfits")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function same(a: { number }, b: { number }): boolean
	return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]
end

local function inPalette(colour: { number }, palette: { { number } }): boolean
	for _, entry in palette do
		if same(colour, entry) then
			return true
		end
	end
	return false
end

local function validColour(colour: { number }): boolean
	if #colour ~= 3 then
		return false
	end
	for _, channel in colour do
		if channel ~= math.floor(channel) or channel < 0 or channel > 255 then
			return false
		end
	end
	return true
end

local function brightness(colour: { number }): number
	return colour[1] + colour[2] + colour[3]
end

local COUNSELOR_GREEN = { 39, 174, 96 }

describe("Looks", function()
	describe("palettes", function()
		it("has 5 skin tones and 8 camper shirts, every one a valid rgb colour", function()
			expect(#Looks.SKINS).toBe(5)
			expect(#Looks.SHIRTS).toBe(8)
			for _, palette in { Looks.SKINS, Looks.SHIRTS, Looks.SHORTS } do
				for _, colour in palette do
					expect(validColour(colour)).toBe(true)
				end
			end
		end)

		it("has 8 different camper shirts", function()
			for i = 1, #Looks.SHIRTS do
				for j = i + 1, #Looks.SHIRTS do
					expect(same(Looks.SHIRTS[i], Looks.SHIRTS[j])).toBe(false)
				end
			end
		end)
	end)

	describe("camper", function()
		it("is deterministic from the camper's order", function()
			for order = 1, 60 do
				local a, b = Looks.camper(order), Looks.camper(order)
				expect(same(a.skin, b.skin)).toBe(true)
				expect(same(a.shirt, b.shirt)).toBe(true)
				expect(same(a.shorts, b.shorts)).toBe(true)
				expect(a.scale).toBe(b.scale)
			end
		end)

		it("picks every colour from its palette and a kid's scale of 0.72 to 0.82", function()
			for order = 1, 120 do
				local look = Looks.camper(order)
				expect(inPalette(look.skin, Looks.SKINS)).toBe(true)
				expect(inPalette(look.shirt, Looks.SHIRTS)).toBe(true)
				expect(inPalette(look.shorts, Looks.SHORTS)).toBe(true)
				expect(look.scale >= 0.72 and look.scale <= 0.82).toBe(true)
			end
		end)

		it("gives campers next to each other in arrival order different shirts", function()
			for order = 1, 120 do
				expect(same(Looks.camper(order).shirt, Looks.camper(order + 1).shirt)).toBe(false)
			end
		end)

		it("uses every skin tone and every shirt over a camp's worth of campers", function()
			local skins, shirts = {}, {}
			for order = 1, 48 do
				local look = Looks.camper(order)
				skins[table.concat(look.skin, ",")] = true
				shirts[table.concat(look.shirt, ",")] = true
			end
			local skinCount, shirtCount = 0, 0
			for _ in skins do
				skinCount += 1
			end
			for _ in shirts do
				shirtCount += 1
			end
			expect(skinCount).toBe(5)
			expect(shirtCount).toBe(8)
		end)
	end)

	describe("counselor", function()
		it("wears the counselor green and khaki shorts at scale 0.95", function()
			for index = 1, 12 do
				local look = Looks.counselor(index, false)
				expect(same(look.shirt, COUNSELOR_GREEN)).toBe(true)
				expect(same(look.shorts, Looks.KHAKI)).toBe(true)
				expect(look.scale).toBe(0.95)
				expect(inPalette(look.skin, Looks.SKINS)).toBe(true)
			end
		end)

		it("dresses the head counselor in a darker green, same shorts and scale", function()
			local head, plain = Looks.counselor(1, true), Looks.counselor(1, false)
			expect(validColour(head.shirt)).toBe(true)
			expect(same(head.shirt, plain.shirt)).toBe(false)
			expect(brightness(head.shirt) < brightness(plain.shirt)).toBe(true)
			expect(head.shirt[2] > head.shirt[1] and head.shirt[2] > head.shirt[3]).toBe(true)
			expect(same(head.shorts, Looks.KHAKI)).toBe(true)
			expect(head.scale).toBe(plain.scale)
		end)

		it("is deterministic from the counselor's index", function()
			for index = 1, 12 do
				expect(same(Looks.counselor(index, false).skin, Looks.counselor(index, false).skin)).toBe(true)
			end
		end)
	end)

	describe("headShade", function()
		it("darkens every channel of a colour by the same share, staying a valid colour", function()
			for _, colour in { { 200, 30, 30 }, { 212, 175, 55 }, { 255, 255, 255 }, { 0, 0, 0 } } do
				local shade = Looks.headShade(colour)
				expect(validColour(shade)).toBe(true)
				for c = 1, 3 do
					expect(shade[c]).toBe(math.floor(colour[c] * Looks.HEAD_SHADE + 0.5))
				end
			end
			expect(Looks.HEAD_SHADE > 0.5 and Looks.HEAD_SHADE < 0.8).toBe(true)
		end)
	end)

	describe("counselor outfits", function()
		it("leaves the two-argument call exactly as it was: Classic Green", function()
			for index = 1, 12 do
				for _, isHead in { false, true } do
					local plain = Looks.counselor(index, isHead)
					local classic = Looks.counselor(index, isHead, "classicGreen")
					expect(same(plain.shirt, classic.shirt)).toBe(true)
					expect(same(plain.shorts, classic.shorts)).toBe(true)
					expect(same(plain.skin, classic.skin)).toBe(true)
					expect(plain.scale).toBe(classic.scale)
				end
			end
			expect(same(Looks.counselor(1, true).shirt, { 24, 110, 60 })).toBe(true)
		end)

		it("dresses counselors in the outfit's shirt and shorts, keeping skin and scale", function()
			for _, outfit in Outfits.CATALOG do
				for index = 1, 12 do
					local look = Looks.counselor(index, false, outfit.id)
					local plain = Looks.counselor(index, false)
					expect(same(look.shirt, outfit.shirt)).toBe(true)
					expect(same(look.shorts, outfit.shorts)).toBe(true)
					expect(same(look.skin, plain.skin)).toBe(true)
					expect(look.scale).toBe(plain.scale)
				end
			end
		end)

		it("keeps the head counselor distinguishable: a darker shirt, the same shorts, skin and scale", function()
			for _, outfit in Outfits.CATALOG do
				local head = Looks.counselor(1, true, outfit.id)
				local plain = Looks.counselor(1, false, outfit.id)
				expect(validColour(head.shirt)).toBe(true)
				expect(same(head.shirt, plain.shirt)).toBe(false)
				expect(brightness(head.shirt) < brightness(plain.shirt)).toBe(true)
				expect(same(head.shirt, outfit.head or Looks.headShade(outfit.shirt))).toBe(true)
				expect(same(head.shorts, plain.shorts)).toBe(true)
				expect(same(head.skin, plain.skin)).toBe(true)
				expect(head.scale).toBe(plain.scale)
			end
		end)

		it("falls back to Classic Green for an unknown outfit", function()
			local look = Looks.counselor(3, true, "nope")
			expect(same(look.shirt, Looks.counselor(3, true).shirt)).toBe(true)
			expect(same(look.shorts, Looks.KHAKI)).toBe(true)
		end)

		it("changes nothing about campers", function()
			expect(debug.info(Looks.camper, "a")).toBe(1)
			for order = 1, 48 do
				local look = Looks.camper(order)
				for _, outfit in Outfits.CATALOG do
					expect(same(look.shirt, outfit.shirt)).toBe(false)
					expect(same(look.shirt, Looks.counselor(1, true, outfit.id).shirt)).toBe(false)
				end
			end
		end)
	end)

	describe("campers and counselors", function()
		it("makes every camper smaller than every counselor", function()
			local counselor = math.min(Looks.counselor(1, false).scale, Looks.counselor(1, true).scale)
			for order = 1, 120 do
				expect(Looks.camper(order).scale < counselor).toBe(true)
			end
		end)

		it("never puts a camper in a counselor's shirt", function()
			local counselorShirts = { Looks.counselor(1, false).shirt, Looks.counselor(1, true).shirt }
			for _, shirt in Looks.SHIRTS do
				expect(inPalette(shirt, counselorShirts)).toBe(false)
			end
			for order = 1, 120 do
				expect(inPalette(Looks.camper(order).shirt, counselorShirts)).toBe(false)
			end
		end)
	end)
end)
