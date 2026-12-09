--!strict
-- Minimal test harness for Lune: describe/it blocks plus a few assertions.

export type Expect = {
	toBe: (expected: any) -> (),
	toBeCloseTo: (expected: number, epsilon: number?) -> (),
	toThrow: (fragment: string?) -> (),
	toEqual: (expected: any) -> (),
}

local Harness = {}

local results = { passed = 0, failed = 0, failures = {} :: { string } }
local prefix: { string } = {}

function Harness.describe(name: string, body: () -> ())
	table.insert(prefix, name)
	body()
	table.remove(prefix)
end

function Harness.it(name: string, body: () -> ())
	local fullName = table.concat(prefix, " > ") .. " > " .. name
	local ok, err = pcall(body)
	if ok then
		results.passed += 1
	else
		results.failed += 1
		table.insert(results.failures, `{fullName}\n    {err}`)
	end
end

function Harness.expect(actual: any): Expect
	return {
		toBe = function(expected: any)
			if actual ~= expected then
				error(`expected {expected}, got {actual}`, 2)
			end
		end,
		toBeCloseTo = function(expected: number, epsilon: number?)
			local eps = epsilon or 1e-9
			-- `not (x <= eps)` also fails on NaN, which compares false to everything.
			if type(actual) ~= "number" or not (math.abs(actual - expected) <= eps) then
				error(`expected {actual} to be within {eps} of {expected}`, 2)
			end
		end,
		-- Shallow equality: same keys, values compared with ~= (arrays and flat maps).
		toEqual = function(expected: any)
			if type(actual) ~= "table" or type(expected) ~= "table" then
				error(`toEqual needs two tables, got {typeof(actual)} and {typeof(expected)}`, 2)
			end
			for key, value in expected do
				if actual[key] ~= value then
					error(`expected [{key}] to be {value}, got {actual[key]}`, 2)
				end
			end
			for key, value in actual do
				if expected[key] ~= value then
					error(`unexpected [{key}] = {value}`, 2)
				end
			end
		end,
		toThrow = function(fragment: string?)
			if type(actual) ~= "function" then
				error(`toThrow needs a function, got {typeof(actual)}`, 2)
			end
			local ok, err = pcall(actual)
			if ok then
				error("expected function to throw", 2)
			end
			if fragment and not string.find(tostring(err), fragment, 1, true) then
				error(`expected error containing "{fragment}", got "{err}"`, 2)
			end
		end,
	}
end

function Harness.results()
	return results
end

return Harness
