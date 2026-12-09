--!strict
-- Runs every tests/*.spec.luau file and exits non-zero on any failure.
-- Usage: lune run tests/run

local fs = require("@lune/fs")
local process = require("@lune/process")

local Harness = require("./harness")

local specs = {}
for _, name in fs.readDir("tests") do
	if string.match(name, "%.spec%.luau$") then
		table.insert(specs, name)
	end
end
table.sort(specs)

if #specs == 0 then
	print("no spec files found in tests/")
	process.exit(1)
end

for _, name in specs do
	require(`./{string.gsub(name, "%.luau$", "")}`)
end

local results = Harness.results()
for _, failure in results.failures do
	print(`FAIL {failure}`)
end
print(`{#specs} spec files, {results.passed} passed, {results.failed} failed`)
if results.passed + results.failed == 0 then
	print("no tests ran")
	process.exit(1)
end
process.exit(if results.failed > 0 then 1 else 0)
