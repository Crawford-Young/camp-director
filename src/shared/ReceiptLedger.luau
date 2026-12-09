--!strict
-- Bounded list of processed purchase ids, for idempotent ProcessReceipt. Pure; never mutates its input.

local ReceiptLedger = {}

ReceiptLedger.CAP = 100

function ReceiptLedger.has(ledger: { string }, id: string): boolean
	return table.find(ledger, id) ~= nil
end

-- A new array with `id` appended if absent, oldest entries dropped until at most `cap` remain.
function ReceiptLedger.record(ledger: { string }, id: string, cap: number?): { string }
	local limit = cap or ReceiptLedger.CAP
	local out = table.clone(ledger)
	if not ReceiptLedger.has(out, id) then
		table.insert(out, id)
	end
	while #out > limit do
		table.remove(out, 1)
	end
	return out
end

-- What ProcessReceipt should do: a recorded id is granted already, even when the player is not ready.
function ReceiptLedger.decide(ledger: { string }, id: string, ready: boolean): "alreadyGranted" | "grant" | "notReady"
	if ReceiptLedger.has(ledger, id) then
		return "alreadyGranted"
	end
	return if ready then "grant" else "notReady"
end

return table.freeze(ReceiptLedger)
