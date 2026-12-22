--!strict
-- Asks whether a player owns a game pass until Roblox answers: a failed check is retried with growing waits. Pure;
-- MarketService passes in the call, the wait and when to give up.

local PassCheck = {}

local MAX_DELAY = 60

export type Check = {
	ask: () -> boolean, -- errors when the check fails
	wanted: () -> boolean, -- false once the answer no longer matters
	wait: (seconds: number) -> (),
	failed: (failures: number, message: string) -> (), -- called after each failure
}

-- Seconds to wait after the `failures`th failure in a row: 1, 2, 4 and so on, at most MAX_DELAY.
function PassCheck.delay(failures: number): number
	return math.min(2 ^ (failures - 1), MAX_DELAY)
end

-- Whether the pass is owned; nil when `wanted` turned false before an answer came.
function PassCheck.run(check: Check): boolean?
	local failures = 0
	while check.wanted() do
		local ok, result = pcall(check.ask)
		if ok then
			return result
		end
		failures += 1
		check.failed(failures, tostring(result))
		check.wait(PassCheck.delay(failures))
	end
	return nil
end

return table.freeze(PassCheck)
