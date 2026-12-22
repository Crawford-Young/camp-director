--!strict
local Harness = require("./harness")
local Skies = require("../src/shared/Skies")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function sum(c: Skies.Rgb): number
	return c[1] + c[2] + c[3]
end

-- Every number of a look, colours flattened, by name.
local function numbers(look: Skies.Look): { [string]: number }
	local out: { [string]: number } = {}
	for key, value in look :: any do
		if type(value) == "table" then
			for i, v in value do
				out[key .. i] = v
			end
		else
			out[key] = value
		end
	end
	return out
end

describe("Skies.at", function()
	it("keeps the golden light the valley was built under at 16.8", function()
		expect(numbers(Skies.at(16.8))).toEqual(numbers({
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
		}))
	end)
	it("blends evenly between two hours' looks", function()
		local a, b, mid = numbers(Skies.at(16.8)), numbers(Skies.at(18)), numbers(Skies.at(17.4))
		for key, value in mid do
			expect(value).toBeCloseTo((a[key] + b[key]) / 2)
		end
	end)
	it("holds one look through the middle of the day and one through the night", function()
		expect(numbers(Skies.at(9))).toEqual(numbers(Skies.at(12)))
		for _, clock in { 20, 23.99, 0, 3, 4.99 } do
			local night = numbers(Skies.at(clock))
			for key, value in numbers(Skies.at(5)) do
				expect(night[key]).toBeCloseTo(value)
			end
		end
	end)
	it("never jumps, round midnight included", function()
		local last = numbers(Skies.at(23.99))
		for i = 0, 2399 do
			local look = numbers(Skies.at(i / 100))
			for key, value in look do
				-- 0.01 h apart: at most 1.5 of 255 in a colour, 0.02 in the rest
				local step = if value > 5 or last[key] > 5 then 1.5 else 0.02
				expect(math.abs(value - last[key]) <= step).toBe(true)
			end
			last = look
		end
	end)
	it("is darkest and bluest at night, but light enough to walk by", function()
		local night, noon = Skies.at(0), Skies.at(12)
		expect(sum(night.outdoor) < sum(noon.outdoor)).toBe(true)
		expect(night.brightness < noon.brightness).toBe(true)
		expect(night.outdoor[3] > night.outdoor[1]).toBe(true)
		expect(sum(night.outdoor) / 3 >= 90).toBe(true)
	end)
	it("is redder and dimmer at sunset than at sunrise", function()
		local rise, set = Skies.at(6.2), Skies.at(18)
		expect(set.shift[1] - set.shift[3] > rise.shift[1] - rise.shift[3]).toBe(true)
		expect(set.brightness < rise.brightness).toBe(true)
	end)
	it("rejects a clock outside [0, 24)", function()
		for _, clock in { -0.1, 24 } do
			expect(function()
				Skies.at(clock)
			end).toThrow("clock must be in [0, 24)")
		end
	end)
end)

describe("Skies.lampsLit", function()
	it("is from sunset until the light is back", function()
		for clock, lit in { [17.99] = false, [18] = true, [0] = true, [6.49] = true, [6.5] = false, [12] = false } do
			expect(Skies.lampsLit(clock)).toBe(lit)
		end
	end)
end)
