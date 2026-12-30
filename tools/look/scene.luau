--!nocheck
-- What tools/look draws: the real server on tests/roblox.luau's stand-ins, run to a season and an hour, read out as
-- plain tables. Meshes can't be downloaded, so each is its real box, marked as standing for one. Anything not drawn is
-- in `leftOut`. Not --!strict: the stand-ins take any property.

local CampDay = require("../../src/shared/CampDay")
local Economy = require("../../src/shared/Economy")
local Heightmap = require("../../src/shared/Heightmap")
local Looks = require("../../src/shared/Looks")
local Outfits = require("../../src/shared/Outfits")
local Products = require("../../src/shared/Products")
local Roblox = require("../../tests/roblox")
local Scale = require("../../src/shared/Scale")
local Sites = require("../../src/shared/Sites")
local Terrain = require("./terrain")
local Views = require("./views")
local WorldArt = require("../../src/shared/WorldArt")
local lune = require("@lune/roblox")

local Scene = {}

local FRAME = 1 / 4
local SETTLE = 120 -- seconds the camp runs with its director in it: meshes stand, campers arrive and walk about

-- `act` is what the director does before the camp is read.
export type Options = { season: number, hour: number, full: boolean, act: ((any, any) -> ())? }

-- Lodge 1 to lodge 4 rebuilt at levels 1 to 4, as a purchase rebuilds them, and stood in a row on the flat ground at
-- Views.ROW to see the levels side by side.
function Scene.lodgeRow(world: any)
	local sites = {}
	for _, site in Sites.all() do
		sites[site.id] = site
	end
	for level, beds in Economy.DEFAULT.lodgeBeds do
		local id = `lodge_{level}`
		local old = assert(world.workspace:FindFirstChild(id, true), `no {id} built`)
		local folder = old.Parent
		old:Destroy()
		local model = world.module("CampBuilder").site(id, folder, beds)
		local spot, site = Views.ROW[level], sites[id]
		local by = lune.Vector3.new(spot.x - site.x, spot.y - site.y, spot.z - site.z)
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.CFrame += by
			end
		end
	end
end

local SUNK, BLEND = 0.4, 20 -- the row's ground under its floors, and how far it takes to meet the camp's again

-- Of a scene with the row in it: only the row, with nobody about to pass for part of it, on ground laid flat (the real
-- ground pokes up through the porches), its names shown from however far.
function Scene.rowOnly(shown: any)
	for _, kind in { "parts", "billboards" } do
		local kept = {}
		for _, thing in shown[kind] do
			if string.find(thing.path, "Sites/lodge_", 1, true) then
				table.insert(kept, thing)
			end
		end
		shown[kind] = kept
	end
	for _, sign in shown.billboards do
		sign.range = 1e9
	end
	shown.figures = {}
	local t = shown.terrain
	local first, last = Views.ROW[1], Views.ROW[#Views.ROW]
	local half = Scale.BUILDINGS.lodge.width / 2 + 6
	local west, east, north, south = first.x - half, last.x + half, first.z - 30, first.z + 110
	for i = 1, t.nx do
		local x = t.x0 + (i - 0.5) * t.voxel
		for k = 1, t.nz do
			local z = t.z0 + (k - 0.5) * t.voxel
			local away = math.max(west - x, x - east, north - z, z - south, 0)
			if away < BLEND then
				local c = (i - 1) * t.nz + k
				local flat = first.y - SUNK
				t.ground[c] = flat + (t.ground[c] - flat) * away / BLEND
				t.water[c], t.materials[c] = false, "Grass"
			end
		end
	end
end

-- The published assets whose size is known, and which meshes are trees and rocks.
local SIZES, STANDS = {}, {}
for _, art in WorldArt.PROPS do
	SIZES[art.id] = lune.Vector3.new(art.size.x, art.size.y, art.size.z)
end
for name, id in WorldArt.FURNITURE do
	local size = WorldArt.GENERATED_SIZE[name]
	SIZES[id] = lune.Vector3.new(size.x, size.y, size.z)
end
for _, art in WorldArt.NATURE.trees do
	STANDS[art.meshId] = "tree"
end
for _, art in WorldArt.NATURE.rocks do
	STANDS[art.meshId] = "rock"
end

-- Seconds into the camp day at a clock hour.
local function secondsAt(hour: number): number
	local day = CampDay.DEFAULT
	local light, dark = CampDay.seconds(day.day), CampDay.seconds(day.night)
	local daylight = day.sunset - day.sunrise
	local into = (hour - day.sunrise) % 24
	return if into < daylight then light * into / daylight else light + dark * (into - daylight) / (24 - daylight)
end

-- A server that has run its camp up to the season and hour, with Ann directing it.
local function open(options: Options): any
	local world = Roblox.new(1)
	world.studio = true
	world.drawing = {
		writes = {},
		fills = {},
		colours = {},
		welds = {},
		meshSize = function(id: number)
			return SIZES[id]
		end,
	}
	local day = CampDay.seconds(CampDay.DEFAULT.day) + CampDay.seconds(CampDay.DEFAULT.night)
	world.workspace:SetAttribute("DebugSeason", options.season)
	world.workspace:SetAttribute("DebugFullCamp", options.full)
	world.workspace:SetAttribute("DebugDaySeconds", (secondsAt(options.hour) - SETTLE) % day)
	world.start()
	local ann = world.join("Ann", 11)
	-- The day starts once the camp is built, a little after the world does, so it is the clock that says when to stop.
	local light = world.game:GetService("Lighting")
	while #world.errors == 0 and (world.now < SETTLE or (light.ClockTime - options.hour) % 24 > 12) do
		world.step(FRAME)
	end
	assert(#world.errors == 0, world.errors[1])
	assert(world.ReplicatedStorage:FindFirstChild("OutfitPreviews"), "the server hasn't opened")
	return world, ann
end

local function rgb(c: any): { number }
	return { math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255) }
end
local function xyz(v: any): { number }
	return { v.X, v.Y, v.Z }
end

local function pathOf(thing: any, root: any): string
	local names = {}
	while thing ~= root do
		table.insert(names, 1, thing.Name)
		thing = thing.Parent
	end
	return table.concat(names, "/")
end

-- The shape a part is drawn as.
function Scene.shape(part: any): string
	if part.ClassName == "Part" then
		return part.Shape.Name
	elseif part.ClassName == "WedgePart" then
		return "Wedge"
	elseif part.ClassName == "TrussPart" then
		return "Truss"
	end
	-- A mesh is drawn as its box; a seat and a spawn are blocks.
	local block = part.ClassName == "MeshPart" or part.ClassName == "Seat" or part.ClassName == "SpawnLocation"
	assert(block, `nothing draws a {part.ClassName} ({part:GetFullName()})`)
	return "Block"
end

-- How many studs off a gui shows: to Roblox 0 is no limit, and the export can't hold an infinity.
function Scene.range(maxDistance: number): number
	return if maxDistance == 0 or maxDistance == math.huge then 1e9 else maxDistance
end

-- A label's words and how they are written; nil for a gui with none.
local function writing(gui: any): any
	local label = gui:FindFirstChildWhichIsA("TextLabel")
	if not label then
		return nil
	end
	assert(label.TextScaled and label.Font.Name == "FredokaOne", `{gui:GetFullName()} isn't scaled Fredoka One`)
	local pad = label:FindFirstChildWhichIsA("UIPadding")
	local corner = label:FindFirstChildWhichIsA("UICorner")
	return {
		text = label.Text,
		wrapped = label.TextWrapped,
		color = rgb(label.TextColor3),
		stroke = rgb(label.TextStrokeColor3),
		strokeTransparency = label.TextStrokeTransparency,
		background = rgb(label.BackgroundColor3),
		backgroundTransparency = label.BackgroundTransparency,
		padding = if pad then { pad.PaddingLeft.Scale, pad.PaddingTop.Scale } else { 0, 0 },
		corner = if corner then { corner.CornerRadius.Scale, corner.CornerRadius.Offset } else { 0, 0 },
	}
end

function Scene.capture(options: Options): any
	local world, ann = open(options)
	if options.act then
		options.act(world, ann)
		assert(#world.errors == 0, world.errors[1])
	end
	local root = world.workspace
	local welds = world.drawing.welds
	local out = {
		season = options.season,
		hour = options.hour,
		full = options.full,
		world = world,
		warnings = world.warnings,
		parts = {},
		figures = {},
		billboards = {},
		surfaces = {},
		lights = {},
		beams = {},
	}
	local left = {}
	local function leave(what: string, parts: number)
		left[what] = left[what] or { what = what, count = 0, parts = 0 }
		left[what].count += 1
		left[what].parts += parts
	end

	-- A character's middle, by any of its parts: the stand-ins' rigs have no limbs, so each is drawn as a figure.
	local heads = {}
	local function placeOf(part: any): any
		if heads[part] then
			return heads[part]
		end
		local weld = welds[part]
		if weld and not part.Anchored then
			return weld.to.CFrame * weld.at
		end
		return part.CFrame
	end
	local function bodyParts(rig: any): number
		local count = 0
		for _, d in rig:GetDescendants() do
			count += if d:IsA("BasePart") then 1 else 0
		end
		return count
	end
	local function visit(thing: any, inRig: boolean)
		if thing == ann.Character then
			leave("the director's own character", bodyParts(thing))
			return
		end
		local humanoid = thing.ClassName == "Model" and thing:FindFirstChildWhichIsA("Humanoid")
		if humanoid then
			local body, torso, head = thing.PrimaryPart, thing.UpperTorso, thing.Head
			local scale = body.Size.Y / 2
			local lift = humanoid.HipHeight + body.Size.Y / 2
			heads[head] = body.CFrame * lune.CFrame.new(0, 1.6 * scale, 0)
			table.insert(out.figures, {
				path = pathOf(thing, root),
				name = thing.Name,
				cframe = { body.CFrame:GetComponents() },
				lift = lift,
				feet = body.CFrame.Y - lift,
				scale = scale,
				shirt = rgb(torso.Color),
				skin = rgb(head.Color),
			})
			leave("campers' and counselors' real bodies: a plain figure stands for each", bodyParts(thing))
			inRig = true
		end
		if thing:IsA("BasePart") and thing.ClassName ~= "Terrain" and not inRig then
			local id = thing.ClassName == "MeshPart" and tonumber(string.match(thing.MeshId, "%d+"))
			table.insert(out.parts, {
				path = pathOf(thing, root),
				class = thing.ClassName,
				shape = Scene.shape(thing),
				size = xyz(thing.Size),
				cframe = { placeOf(thing):GetComponents() },
				color = rgb(thing.Color),
				material = thing.Material.Name,
				transparency = thing.Transparency,
				mesh = if id then { id = id, stands = STANDS[id] or "box" } else nil,
			})
		elseif thing.ClassName == "BillboardGui" or thing.ClassName == "SurfaceGui" then
			local words, part = writing(thing), thing.Parent
			if not thing.Enabled then
				leave("labels that are switched off", 0)
			elseif not words then
				leave("labels with no words", 0)
			elseif thing.ClassName == "BillboardGui" then
				assert(thing.LightInfluence == 0, `{thing:GetFullName()} takes the light: billboards are drawn unlit`)
				local size = thing.Size
				words.path = pathOf(part, root)
				words.at = xyz(placeOf(thing.Adornee or part).Position)
				words.offset = xyz(thing.StudsOffset)
				words.size = { size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset }
				words.range = Scene.range(thing.MaxDistance)
				words.onTop = thing.AlwaysOnTop
				table.insert(out.billboards, words)
			else
				words.path = pathOf(part, root)
				words.face = thing.Face.Name
				words.pixelsPerStud = thing.PixelsPerStud
				words.range = Scene.range(thing.MaxDistance)
				words.lightInfluence = thing.LightInfluence
				words.size = xyz(part.Size)
				words.cframe = { placeOf(part):GetComponents() }
				table.insert(out.surfaces, words)
			end
		elseif thing.ClassName == "ProximityPrompt" then
			leave("prompts to press a key (buy, sit, bring back)", 0)
		elseif thing:IsA("Light") then
			local at = thing.Parent
			local cframe = if at.ClassName == "Attachment" then at.Parent.CFrame * at.CFrame else placeOf(at)
			table.insert(out.lights, {
				kind = thing.ClassName,
				at = xyz(cframe.Position),
				range = thing.Range,
				brightness = thing.Brightness,
				color = rgb(thing.Color),
				enabled = thing.Enabled,
			})
		elseif thing.ClassName == "Beam" then
			local a, b = thing.Attachment0, thing.Attachment1
			local colour = thing.Color.Keypoints
			table.insert(out.beams, {
				from = { (a.Parent.CFrame * a.CFrame):GetComponents() },
				to = { (b.Parent.CFrame * b.CFrame):GetComponents() },
				curve = { thing.CurveSize0, thing.CurveSize1 },
				width = { thing.Width0, thing.Width1 },
				colors = { rgb(colour[1].Value), rgb(colour[#colour].Value) },
				transparency = thing.Transparency.Keypoints[1].Value,
			})
		elseif thing.ClassName == "ParticleEmitter" then
			leave("particles (mist, embers, dust)", 0)
		end
		for _, child in thing:GetChildren() do
			visit(child, inRig)
		end
	end
	for _, child in root:GetChildren() do
		visit(child, false)
	end

	local drawing = world.drawing
	local ground = Terrain.columns(drawing)
	ground.colours = {}
	for name in Heightmap.PALETTE do
		ground.colours[name] = rgb(drawing.colours[name])
	end
	ground.waterColor = rgb(root.Terrain.WaterColor)
	ground.waterTransparency = root.Terrain.WaterTransparency
	out.terrain = ground

	local light = world.game:GetService("Lighting")
	local air = light.Atmosphere
	out.lighting = {
		clock = light.ClockTime,
		latitude = light.GeographicLatitude,
		brightness = light.Brightness,
		ambient = rgb(light.Ambient),
		outdoor = rgb(light.OutdoorAmbient),
		shift = rgb(light.ColorShift_Top),
		air = rgb(air.Color),
		density = air.Density,
	}
	out.views = Views.all()
	for i, each in out.views do
		out.views[i] = Views.clear(each, out.parts)
	end
	out.leftOut = {}
	for _, each in left do
		table.insert(out.leftOut, each)
	end
	table.sort(out.leftOut, function(a, b)
		return a.what < b.what
	end)
	return out
end

-- A counselor as blocks, by the R15 names Rigs paints: each part's size, and its middle's place from the feet, at a
-- player's scale.
local BODY = {
	Head = { size = { 1.2, 1.2, 1.2 }, at = { 0, 4.6 } },
	UpperTorso = { size = { 2, 1.6, 1 }, at = { 0, 3.2 } },
	LowerTorso = { size = { 2, 0.4, 1 }, at = { 0, 2.2 } },
}
for side, way in { Left = -1, Right = 1 } do
	BODY[`{side}UpperArm`] = { size = { 0.9, 1.2, 0.9 }, at = { way * 1.5, 3.4 } }
	BODY[`{side}LowerArm`] = { size = { 0.9, 1, 0.9 }, at = { way * 1.5, 2.3 } }
	BODY[`{side}Hand`] = { size = { 0.9, 0.3, 0.9 }, at = { way * 1.5, 1.65 } }
	BODY[`{side}UpperLeg`] = { size = { 0.95, 1, 1 }, at = { way * 0.5, 1.5 } }
	BODY[`{side}LowerLeg`] = { size = { 0.95, 0.7, 1 }, at = { way * 0.5, 0.65 } }
	BODY[`{side}Foot`] = { size = { 0.95, 0.3, 1.1 }, at = { way * 0.5, 0.15 } }
end

-- The body parts of `look`, each coloured by the game's Rigs.dress.
local function painted(rigs: any, look: any): { any }
	local body = {}
	for name in BODY do
		table.insert(body, {
			Name = name,
			IsA = function()
				return true
			end,
		})
	end
	rigs.dress({
		GetChildren = function()
			return body
		end,
	}, look)
	return body
end

-- What a name in the outfit row says: a pass that isn't made yet can't be bought.
local function outfitName(outfit: any): string
	local how = outfit.how
	local unsold = how.kind == "robux" and not Products.isEnabled(Products.gamePasses[how.pass])
	return if unsold then `{outfit.name}\n(not for sale yet)` else outfit.name
end

-- The camp's night is too dim to tell dark shirts apart, and its posts stand too far off to reach their fronts: two more
-- like its brightest lamp stand just before the row, lit when the camp's are, at half strength so they tint less.
local function rowLamps(shown: any)
	local lamp = shown.lights[1]
	for _, light in shown.lights do
		lamp = if light.brightness > lamp.brightness then light else lamp
	end
	local row, apart = Views.OUTFITS, Views.OUTFITS.apart
	for _, side in { -1, 1 } do
		local own = table.clone(lamp)
		own.brightness = lamp.brightness / 2
		own.at = { row.x + side * apart * 1.5, Views.floor(row) + 9, row.z + 7 }
		table.insert(shown.lights, own)
	end
end

-- A counselor in every catalog outfit, in shop order, in a row (Views.OUTFITS) with its name over it, added to the
-- camp as drawn. Campers, counselors and the camp's floating names are left off, so none pass for part of the row.
function Scene.outfitRow(shown: any)
	local rigs = shown.world.module("Rigs")
	shown.figures, shown.billboards = {}, {}
	for i, outfit in Outfits.CATALOG do
		local look = Looks.counselor(1, false, outfit.id)
		local x, z = Views.outfitX(i, #Outfits.CATALOG), Views.OUTFITS.z
		local feet, s = Views.floor({ x = x, z = z }), look.scale
		for _, part in painted(rigs, look) do
			local shape = BODY[part.Name]
			table.insert(shown.parts, {
				path = `Outfits/{outfit.id}/{part.Name}`,
				class = "Part",
				shape = "Block",
				size = { shape.size[1] * s, shape.size[2] * s, shape.size[3] * s },
				cframe = { x + shape.at[1] * s, feet + shape.at[2] * s, z, 1, 0, 0, 0, 1, 0, 0, 0, 1 },
				color = rgb(part.Color),
				material = "SmoothPlastic",
				transparency = 0,
			})
		end
		table.insert(shown.billboards, {
			path = `Outfits/{outfit.id}`,
			text = outfitName(outfit),
			wrapped = true,
			color = { 255, 255, 255 },
			stroke = { 0, 0, 0 },
			strokeTransparency = 0.2,
			background = { 20, 24, 28 },
			backgroundTransparency = 0.3,
			padding = { 0.04, 0.08 },
			corner = { 0.2, 0 },
			at = { x, feet + 6.7 * s, z },
			offset = { 0, 0, 0 },
			size = { Views.OUTFITS.apart * 0.92, 0, 2.2, 0 },
			range = 1e9,
			onTop = true,
		})
	end
	rowLamps(shown)
	shown.views = Views.outfits()
end

return Scene
