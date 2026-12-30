--!nocheck
-- Writes one scene for tools/look's page: lune run tools/look/export <season> <hour> <full: true|false> <file.json> [lodges].
-- Not --!strict: Scene's tables hold whatever the stand-ins gave.

local Scene = require("./scene")
local Views = require("./views")
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local season, hour, full, file, lodges = unpack(process.args)
assert(file, "usage: export <season> <hour> <full: true|false> <file.json> [lodges]")

local shown = Scene.capture({
	season = assert(tonumber(season), "the season is a number"),
	hour = assert(tonumber(hour), "the hour is a number, 0 to 24"),
	full = full == "true",
	act = if lodges then Scene.lodgeRow else nil,
})
if lodges then
	shown.views = Views.lodges()
	-- Only the row is drawn: nothing else of the camp stands in front of it or passes for part of it.
	for _, kind in { "parts", "billboards" } do
		local kept = {}
		for _, thing in shown[kind] do
			if string.find(thing.path, "Sites/lodge_", 1, true) then
				table.insert(kept, thing)
			end
		end
		shown[kind] = kept
	end
end
shown.world = nil
shown.eye = Views.EYE

-- Five places are plenty, and the page is a third the size for it.
local function round(value: any): any
	if type(value) == "number" then
		return math.round(value * 1e5) / 1e5
	elseif type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = round(v)
	end
	return out
end

for _, warning in shown.warnings do
	print(`the server warned: {warning}`)
end
fs.writeFile(file, serde.encode("json", round(shown)))
