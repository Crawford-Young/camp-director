--!strict
-- A second copy of a src/shared module with one of its `local NAME = ...` lines set to `value`, for a spec to compare:
-- with the one that says how far a shortcut looks at math.huge, the copy rules nothing out and works everything out
-- the slow way.

local fs = require("@lune/fs")
local luau = require("@lune/luau")

return function(module: string, name: string, value: string): any
	local source, count =
		string.gsub(fs.readFile(`src/shared/{module}.luau`), `\nlocal {name} = [^\n]*`, `\nlocal {name} = {value}`)
	assert(count == 1, `{module} has {count} lines that set {name}`)
	return luau.load(source, {
		debugName = `{module} (plain)`,
		environment = {
			require = function(path: string): any
				return (require :: any)(`../src/shared/{string.gsub(path, "^%./", "")}`)
			end,
		},
	})()
end
