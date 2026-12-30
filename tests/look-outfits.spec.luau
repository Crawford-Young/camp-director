--!nocheck
-- tools/look's row of counselor outfits: every catalog outfit, under its own name, in the colours the game's rig code
-- paints a counselor wearing it. Not --!strict, like look.spec.

local Harness = require("./harness")
local Looks = require("../src/shared/Looks")
local Outfits = require("../src/shared/Outfits")
local Products = require("../src/shared/Products")
local Scene = require("../tools/look/scene")
local Views = require("../tools/look/views")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local shown = Scene.capture({ season = 3, hour = 12, full = true })
local around, lights = #shown.parts, #shown.lights
Scene.outfitRow(shown)

-- The parts of the figure in outfit `id`, by body part name.
local function figure(id: string): { [string]: any }
	local out = {}
	for _, p in shown.parts do
		local name = string.match(p.path, `^Outfits/{id}/(%a+)$`)
		if name then
			out[name] = p
		end
	end
	return out
end

local function words(colour: { number }): string
	return table.concat(colour, " ")
end

-- What the label over the outfit's figure should say.
local function named(outfit: any): string
	local how = outfit.how
	local unsold = how.kind == "robux" and not Products.isEnabled(Products.gamePasses[how.pass])
	return if unsold then `{outfit.name}\n(not for sale yet)` else outfit.name
end

describe("tools/look's row of outfits", function()
	it("has a counselor for every outfit, painted as the game paints one", function()
		for _, outfit in Outfits.CATALOG do
			local body = figure(outfit.id)
			local look = Looks.counselor(1, false, outfit.id)
			for part, which in
				{
					Head = "skin",
					UpperTorso = "shirt",
					LowerTorso = "shorts",
					LeftUpperArm = "shirt",
					RightLowerArm = "skin",
					LeftUpperLeg = "shorts",
					RightUpperLeg = "shorts",
					LeftLowerLeg = "skin",
				}
			do
				local drawn = body[part]
				expect(`{outfit.id} {part} {drawn ~= nil}`).toBe(`{outfit.id} {part} true`)
				expect(`{outfit.id} {part} {words(drawn.color)}`).toBe(`{outfit.id} {part} {words(look[which])}`)
				expect(drawn.transparency).toBe(0)
			end
		end
	end)

	it("names each over its head, in shop order from the left, and says which can't be bought yet", function()
		expect(#shown.billboards).toBe(#Outfits.CATALOG)
		local x = -math.huge
		for i, outfit in Outfits.CATALOG do
			local label, head = shown.billboards[i], figure(outfit.id).Head
			expect(label.text).toBe(named(outfit))
			expect(label.at[1]).toBeCloseTo(head.cframe[1], 1e-6)
			expect(label.at[3]).toBeCloseTo(head.cframe[3], 1e-6)
			expect(label.at[2] > head.cframe[2] + head.size[2] / 2).toBe(true)
			expect(head.cframe[1] > x).toBe(true)
			x = head.cframe[1]
		end
	end)

	it("sizes the names in studs, narrower than the figures are apart, so they never overlap", function()
		for i = 2, #shown.billboards do
			local a, b = shown.billboards[i - 1], shown.billboards[i]
			expect(a.size[2] + b.size[2]).toBe(0)
			expect((a.size[1] + b.size[1]) / 2 < b.at[1] - a.at[1]).toBe(true)
		end
	end)

	it("has a lamp like the camp's before each half of the row, at half strength so it tints less", function()
		local lamp = shown.lights[1]
		for _, l in shown.lights do
			lamp = if l.brightness > lamp.brightness then l else lamp
		end
		local added = { shown.lights[#shown.lights - 1], shown.lights[#shown.lights] }
		expect(#shown.lights).toBe(lights + 2)
		for i, l in added do
			expect(l.brightness).toBeCloseTo(lamp.brightness / 2, 1e-6)
			for _, field in { "kind", "range", "enabled" } do
				expect(l[field]).toBe(lamp[field])
			end
			expect(l.color).toEqual(lamp.color)
			expect((l.at[1] - Views.OUTFITS.x) * (if i == 1 then -1 else 1) > 0).toBe(true)
			expect(l.at[3] > Views.OUTFITS.z).toBe(true)
		end
	end)

	it("adds to the camp without its campers or other floating names", function()
		expect(#shown.figures).toBe(0)
		expect(#shown.parts > around).toBe(true)
	end)

	it("is seen whole at first, on a screen as narrow as 16:9", function()
		local view = shown.views[1]
		expect(#shown.views >= 1).toBe(true)
		expect(view.name).toBe("outfits")
		local tall = math.tan(math.rad(35))
		local first, last = figure(Outfits.CATALOG[1].id).Head, figure(Outfits.CATALOG[#Outfits.CATALOG].id).Head
		local half = shown.billboards[1].size[1] / 2
		local far = view.from[3] - first.cframe[3]
		expect(view.from[1] - (first.cframe[1] - half) < far * tall * 16 / 9).toBe(true)
		expect(last.cframe[1] + half - view.from[1] < far * tall * 16 / 9).toBe(true)
		expect(Views.outfits()[1].from[3]).toBe(view.from[3])
	end)

	it("stands on the ground, with nothing of the camp between the camera and a figure", function()
		local view = shown.views[1]
		for _, outfit in Outfits.CATALOG do
			local head = figure(outfit.id).Head
			local seen = {
				name = "a",
				title = "a",
				head = { head.cframe[1], head.cframe[2], head.cframe[3] },
				from = view.from,
				to = view.to,
			}
			local others = {}
			for _, p in shown.parts do
				if not string.find(p.path, "^Outfits/") then
					table.insert(others, p)
				end
			end
			expect(Views.clear(seen, others)).toBe(seen)
		end
		-- Nor anything standing among or just in front of them, a car or a post below the line to a head.
		local first = shown.billboards[1].at[1] - Views.OUTFITS.apart / 2
		local last = shown.billboards[#shown.billboards].at[1] + Views.OUTFITS.apart / 2
		local ground = Views.floor(Views.OUTFITS)
		local inTheWay = {}
		for _, p in shown.parts do
			local c, size = p.cframe, p.size
			local function half(row: number): number
				return (math.abs(c[row]) * size[1] + math.abs(c[row + 1]) * size[2] + math.abs(c[row + 2]) * size[3])
					/ 2
			end
			local hx, hy, hz = half(4), half(7), half(10)
			if
				not string.find(p.path, "^Outfits/")
				and p.transparency < 0.5
				and c[1] + hx > first
				and c[1] - hx < last
				and c[2] + hy > ground + 0.5
				and c[2] - hy < ground + 8
				and c[3] + hz > Views.OUTFITS.z - 1
				and c[3] - hz < view.from[3]
			then
				table.insert(inTheWay, p.path)
			end
		end
		expect(table.concat(inTheWay, " ")).toBe("")
	end)
end)
