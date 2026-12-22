--!strict
local Harness = require("./harness")
local PassCheck = require("../src/shared/PassCheck")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

-- Runs a check whose first `failures` calls error, then answers `owns`; the player leaves once `leaveAfter` waits
-- are done. Returns the answer, the calls made, the waits and the failure counts reported.
local function run(failures: number, owns: boolean, leaveAfter: number?): (boolean?, number, { number }, { number })
	local calls = 0
	local waits: { number } = {}
	local reported: { number } = {}
	local answer = PassCheck.run({
		ask = function(): boolean
			calls += 1
			if calls <= failures then
				error("service down")
			end
			return owns
		end,
		wanted = function(): boolean
			return leaveAfter == nil or #waits < leaveAfter
		end,
		wait = function(seconds: number)
			table.insert(waits, seconds)
		end,
		failed = function(count: number, message: string)
			expect(string.find(message, "service down") ~= nil).toBe(true)
			table.insert(reported, count)
		end,
	})
	return answer, calls, waits, reported
end

describe("PassCheck.delay", function()
	it("doubles from 1 second and stays at 60", function()
		local delays = {}
		for failures = 1, 8 do
			table.insert(delays, PassCheck.delay(failures))
		end
		expect(delays).toEqual({ 1, 2, 4, 8, 16, 32, 60, 60 })
		expect(PassCheck.delay(5000)).toBe(60)
	end)
end)

describe("PassCheck.run", function()
	it("returns the first answer without waiting, owned or not", function()
		for _, owns in { true, false } do
			local answer, calls, waits, reported = run(0, owns)
			expect(answer).toBe(owns)
			expect(calls).toBe(1)
			expect(waits).toEqual({})
			expect(reported).toEqual({})
		end
	end)

	it("keeps asking after three failures until it gets an answer", function()
		for _, owns in { true, false } do
			local answer, calls, waits, reported = run(4, owns)
			expect(answer).toBe(owns)
			expect(calls).toBe(5)
			expect(waits).toEqual({ 1, 2, 4, 8 })
			expect(reported).toEqual({ 1, 2, 3, 4 })
		end
	end)

	it("stops without an answer once it is no longer wanted", function()
		local answer, calls, waits = run(100, true, 2)
		expect(answer).toBe(nil)
		expect(calls).toBe(2)
		expect(waits).toEqual({ 1, 2 })
	end)

	it("never asks when it isn't wanted to begin with", function()
		local answer, calls = run(0, true, 0)
		expect(answer).toBe(nil)
		expect(calls).toBe(0)
	end)
end)
