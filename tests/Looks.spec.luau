--!strict
local Harness = require("./harness")
local Looks = require("../src/shared/Looks")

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
