--!strict
-- Where counselors patrol: each one's beat, a cycle of the camp's open sites (Routes stops) it walks round, standing
-- a while at each. The open sites are sorted, so a beat depends only on which sites are open. Counselor `index` of
-- `total` starts (index - 1) * n / total of the way round the n sites, so the starts spread over the whole cycle and,
-- with more counselors than sites, every site starts the same number of counselors give or take one. Counselors
-- sharing a start take turns going round each way, so they don't walk the beat together.

local Routes = require("./Routes")

local Patrol = {}

local isStop: { [string]: boolean } = {}
for _, id in Routes.STOP_IDS do
	isStop[id] = true
end

local function startOf(index: number, total: number, n: number): number
	return (index - 1) * n // total
end

-- Counselor `index` of `total`'s beat over the `open` site ids (order and duplicates ignored): every open site once,
-- starting at its own; no stop follows itself, the wrap from last to first included, while 2+ sites are open.
function Patrol.beat(index: number, total: number, open: { string }): { string }
	assert(index % 1 == 0 and index >= 1 and index <= total, "index must be a whole number in [1, total]")
	assert(#open > 0, "open must not be empty")
	local sites: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, id in open do
		assert(isStop[id], `not a Routes stop: {id}`)
		if not seen[id] then
			seen[id] = true
			table.insert(sites, id)
		end
	end
	table.sort(sites)

	local n = #sites
	local start = startOf(index, total, n)
	local rank = 0
	for other = 1, index - 1 do
		if startOf(other, total, n) == start then
			rank += 1
		end
	end
	local step = if rank % 2 == 0 then 1 else -1
	local beat: { string } = {}
	for k = 0, n - 1 do
		table.insert(beat, sites[(start + k * step) % n + 1])
	end
	return beat
end

return Patrol
