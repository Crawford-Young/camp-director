--!strict
-- Number formatting for the HUD and pads: 1234 -> "1,234", 1500000 -> "1.5M".

local Format = {}

local SUFFIXES = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" } }

-- Whole cash amounts: commas below a million, one decimal and a suffix above.
function Format.cash(value: number): string
	assert(value == value and math.abs(value) < math.huge, `value must be finite, got {value}`)
	local sign = if value < 0 then "-" else ""
	local amount = math.floor(math.abs(value))
	for _, entry in SUFFIXES do
		local size, suffix = entry[1] :: number, entry[2] :: string
		if amount >= size then
			local scaled = math.floor(amount / size * 10) / 10
			local text = if scaled == math.floor(scaled)
				then string.format("%d", scaled)
				else string.format("%.1f", scaled)
			return `{sign}${text}{suffix}`
		end
	end
	local digits = tostring(amount)
	local grouped = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(grouped, 1, 1) == "," then
		grouped = string.sub(grouped, 2)
	end
	return `{sign}${grouped}`
end

return table.freeze(Format)
