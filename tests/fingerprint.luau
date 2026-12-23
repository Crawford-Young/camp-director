--!strict
-- One number for a list of flat records: every field of each, by name, and their order. Numbers count to six decimals,
-- so a last bit that differs between machines doesn't show.
return function(list: { any }): number
	local hash = 0
	for i, item in list do
		local keys: { string } = {}
		for key in item do
			table.insert(keys, key)
		end
		table.sort(keys)
		local line = tostring(i)
		for _, key in keys do
			local value = item[key]
			line ..= `;{key}={if type(value) == "number" then string.format("%.6f", value) else tostring(value)}`
		end
		for _, byte in { string.byte(line, 1, -1) } do
			hash = (hash * 31 + byte) % 4294967296
		end
	end
	return hash
end
