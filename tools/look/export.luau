--!nocheck
-- Writes one scene for tools/look's page: lune run tools/look/export <season> <hour> <full: true|false> <file.json> [row|camp|outfits].
-- Not --!strict: Scene's tables hold whatever the stand-ins gave.

local Scene = require("./scene")
local Views = require("./views")
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

-- "row": the four lodge levels side by side. "camp": the camp's own Lodge 1, from further off.
-- "outfits": a counselor in every outfit, in a row.
local season, hour, full, file, extra = unpack(process.args)
assert(file, "usage: export <season> <hour> <full: true|false> <file.json> [row|camp|outfits]")
assert(extra == nil or extra == "row" or extra == "camp" or extra == "outfits", `no such extra: {extra}`)

local shown = Scene.capture({
	season = assert(tonumber(season), "the season is a number"),
	hour = assert(tonumber(hour), "the hour is a number, 0 to 24"),
	full = full == "true",
	act = if extra == "row" then Scene.lodgeRow else nil,
})
if extra == "row" then
	shown.views = Views.lodges()
	Scene.rowOnly(shown)
elseif extra == "camp" then
	shown.views = {}
	for _, view in Views.lodgeCamp() do
		table.insert(shown.views, Views.clear(view, shown.parts))
	end
elseif extra == "outfits" then
	Scene.outfitRow(shown)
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
