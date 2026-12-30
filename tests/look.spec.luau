--!nocheck
-- Compares some of what tools/look reads out of the server with the server's own world and the modules it is built
-- from, not all of it. One world, a season 3 camp at 21:30 with no counselor hired. Not --!strict, like
-- whole-camp.spec: the stand-ins take any property.

local Decor = require("../src/shared/Decor")
local Entrance = require("../src/shared/Entrance")
local Harness = require("./harness")
local Heightmap = require("../src/shared/Heightmap")
local Roblox = require("./roblox")
local Scene = require("../tools/look/scene")
local Sites = require("../src/shared/Sites")
local Terrain = require("../tools/look/terrain")
local Treads = require("../src/shared/Treads")
local Views = require("../tools/look/views")
local WorldArt = require("../src/shared/WorldArt")
local lune = require("@lune/roblox")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local EPS = 1e-3
local HOUR = 21.5
local shown = Scene.capture({ season = 3, hour = HOUR, full = false })

local sites = {}
for _, site in Sites.all() do
	sites[site.id] = site
end

-- The drawn parts at `path` (below Workspace), and the only one there.
local function parts(path: string): { any }
	local found = {}
	for _, p in shown.parts do
		if p.path == path then
			table.insert(found, p)
		end
	end
	return found
end
local function only(path: string): any
	local found = parts(path)
	assert(#found == 1, `{#found} parts at {path}`)
	return found[1]
end
local function bottom(p: any): number
	return p.cframe[2] - p.size[2] / 2
end

-- Where a billboard with exactly this text is, by its words.
local function billboard(text: string): any
	for _, b in shown.billboards do
		if b.text == text then
			return b
		end
	end
	error(`no label says {text}`)
end

-- The ground and water of the column over (x, z).
local ground = shown.terrain
local function column(x: number, z: number): (number, number)
	local i, k = (x - ground.x0) // ground.voxel, (z - ground.z0) // ground.voxel
	return i * ground.nz + k + 1, k
end

-- The server's own things, beside what was read out of them. Both run through the world in the same order.
describe("what tools/look reads out of the server", function()
	local bodies, blocks, boards, signs = {}, {}, {}, {}
	local function visit(thing: any, inBody: boolean)
		if thing.Name == "Ann" then
			return -- the director, whom nobody draws
		elseif thing:FindFirstChildWhichIsA("Humanoid") then
			table.insert(bodies, thing)
			inBody = true
		elseif thing:IsA("BasePart") and thing.ClassName ~= "Terrain" and not inBody then
			table.insert(blocks, thing)
		elseif thing:IsA("LayerCollector") and thing.Enabled and thing:FindFirstChildWhichIsA("TextLabel") then
			table.insert(if thing.ClassName == "SurfaceGui" then signs else boards, thing)
		end
		for _, child in thing:GetChildren() do
			visit(child, inBody)
		end
	end
	visit(shown.world.workspace, false)
	local function same(name: string, read: any, own: { any })
		expect(`{name}: {table.concat(read, " ")}`).toBe(`{name}: {table.concat(own, " ")}`)
	end
	local function rgb(c: any): { number }
		return { math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255) }
	end

	it("has parts' size, colour and see-through, and the place and turn of those not on a car's welds", function()
		expect(#shown.parts).toBe(#blocks)
		local carried = 0
		for i, p in shown.parts do
			local own = blocks[i]
			same(own.Name, { p.class, p.transparency }, { own.ClassName, own.Transparency })
			same(own.Name, p.size, { own.Size.X, own.Size.Y, own.Size.Z })
			same(own.Name, p.color, rgb(own.Color))
			-- A car's parts ride on welds, so their own CFrame isn't where they are: only the wheels are checked, below.
			if shown.world.drawing.welds[own] and not own.Anchored then
				expect(own.Parent.Name).toBe("Car")
				carried += 1
			else
				same(own.Name, p.cframe, { own.CFrame:GetComponents() })
			end
		end
		expect(carried < #blocks / 10).toBe(true)
	end)

	it("has campers' place and colours", function()
		expect(#shown.figures > 0).toBe(true)
		expect(#shown.figures).toBe(#bodies)
		for i, f in shown.figures do
			local own = bodies[i]
			same(own.Name, { f.name }, { own.Name })
			same(own.Name, f.cframe, { own.PrimaryPart.CFrame:GetComponents() })
			same(own.Name, f.shirt, rgb(own.UpperTorso.Color))
			same(own.Name, f.skin, rgb(own.Head.Color))
		end
	end)

	it("has every label's words, colour, size and range", function()
		expect(#shown.billboards).toBe(#boards)
		expect(#shown.surfaces).toBe(#signs)
		local function words(read: any, own: any)
			local label = own:FindFirstChildWhichIsA("TextLabel")
			same(label.Text, { read.text, tostring(read.wrapped) }, { label.Text, tostring(label.TextWrapped) })
			same(label.Text, read.color, rgb(label.TextColor3))
			same(label.Text, { read.range }, { if own.MaxDistance == math.huge then 1e9 else own.MaxDistance })
		end
		for i, b in shown.billboards do
			local own = boards[i]
			words(b, own)
			local size, offset = own.Size, own.StudsOffset
			same(b.text, b.size, { size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset })
			same(b.text, b.offset, { offset.X, offset.Y, offset.Z })
			expect(b.onTop).toBe(own.AlwaysOnTop)
		end
		for i, s in shown.surfaces do
			local own = signs[i]
			words(s, own)
			same(s.text, { s.face, s.pixelsPerStud, s.lightInfluence }, {
				own.Face.Name,
				own.PixelsPerStud,
				own.LightInfluence,
			})
			same(s.text, s.cframe, { own.Parent.CFrame:GetComponents() })
			same(s.text, s.size, { own.Parent.Size.X, own.Parent.Size.Y, own.Parent.Size.Z })
		end
	end)

	it("has the water's colour", function()
		local sea = shown.world.workspace.Terrain
		same("water", shown.terrain.waterColor, rgb(sea.WaterColor))
		expect(shown.terrain.waterTransparency).toBe(sea.WaterTransparency)
	end)
end)

describe("the ground tools/look draws", function()
	it("is what the server wrote: Heightmap's at every column but the ones it cut into", function()
		expect(ground.nx * ground.nz).toBe(#ground.ground)
		expect(ground.nx * ground.voxel).toBe(2 * Heightmap.X_HALF)
		expect(ground.nz * ground.voxel).toBe(Heightmap.Z_MAX - Heightmap.Z_MIN)
		local cut = 0
		for i = 0, ground.nx - 1 do
			for k = 0, ground.nz - 1 do
				local x, z = ground.x0 + (i + 0.5) * ground.voxel, ground.z0 + (k + 0.5) * ground.voxel
				local at, height = column(x, z), Heightmap.height(x, z)
				if ground.cut[at] then
					cut += 1
					expect(ground.ground[at] <= height + EPS).toBe(true)
				else
					expect(ground.ground[at]).toBeCloseTo(height, EPS)
				end
			end
		end
		-- The office, the washhouse, the gatehouse, a lodge and the stairs, not the whole valley.
		expect(cut > 50 and cut < 1000).toBe(true)
	end)

	it("is of Heightmap's stuff: sand, rock, snow and every other topsoil in its own columns", function()
		local topsoils = Heightmap.columns().topsoils
		local seen = {}
		for i = 0, ground.nx - 1 do
			for k = 0, ground.nz - 1 do
				local at = i * ground.nz + k + 1
				-- A cut can take the topsoil off.
				if not ground.cut[at] then
					local want = topsoils[i + 1][k + 1]
					expect(ground.materials[at]).toBe(want)
					seen[want] = (seen[want] or 0) + 1
				end
			end
		end
		for _, name in { "Sand", "Rock", "Snow", "Grass", "Asphalt" } do
			expect(`{name} {(seen[name] or 0) > 100}`).toBe(`{name} true`)
		end
	end)

	it("lies under the floors of the office, the washhouse and the first lodge", function()
		for _, path in { "Camp/Greybox/camp_office/Floor", "Camp/Greybox/washhouse/Floor", "Camp/Sites/lodge_1/Floor" } do
			local floor = only(path)
			local at = column(floor.cframe[1], floor.cframe[3])
			expect(ground.ground[at] < floor.cframe[2] + floor.size[2] / 2).toBe(true)
			expect(ground.ground[at] > floor.cframe[2] - 6).toBe(true)
		end
	end)

	it("has water at the lake's height at one spot on it, and none at the spawn", function()
		expect(ground.water[column(-120, -60)]).toBeCloseTo(Heightmap.LAKE_WATER_Y, EPS)
		expect(ground.water[column(Sites.SPAWN.x, Sites.SPAWN.z)]).toBe(false)
	end)

	it("takes its colours from Heightmap.PALETTE and its water's from the terrain", function()
		for name, colour in ground.colours do
			local want = Heightmap.PALETTE[name]
			expect(colour[1]).toBe(want[1])
			expect(colour[2]).toBe(want[2])
			expect(colour[3]).toBe(want[3])
		end
		for _, name in ground.materials do
			expect(ground.colours[name] ~= nil).toBe(true)
		end
		expect(ground.waterTransparency).toBeCloseTo(0.32, EPS)
	end)
end)

-- A block of ground `voxels` high, 3 by 3 columns, as WriteVoxelChannels takes it, and its cuts.
local function dug(fills: { any }): any
	local solid, liquid, material = {}, {}, {}
	for i = 1, 3 do
		solid[i], liquid[i], material[i] = {}, {}, {}
		for j = 1, 6 do
			solid[i][j] = if j < 6 then { 1, 1, 1 } else { 0.25, 0.25, 0.25 }
			liquid[i][j] = { 0, 0, 0 }
			material[i][j] = table.create(3, lune.Enum.Material.Grass)
		end
	end
	return {
		writes = {
			{
				region = lune.Region3.new(lune.Vector3.new(0, 0, 0), lune.Vector3.new(12, 24, 12)),
				resolution = 4,
				channels = { SolidMaterial = material, SolidOccupancy = solid, LiquidOccupancy = liquid },
			},
		},
		fills = fills,
	}
end
local function cut(y0: number, y1: number): any
	return {
		cframe = lune.CFrame.new(6, (y0 + y1) / 2, 6),
		size = lune.Vector3.new(4, y1 - y0, 4),
		material = lune.Enum.Material.Air,
		after = 1,
	}
end

describe("the ground's cuts", function()
	it("stand half a voxel over what the ground fills to, whole or cut", function()
		local whole = Terrain.columns(dug({}))
		for at = 1, 9 do
			expect(whole.ground[at]).toBeCloseTo(23, EPS)
		end
		local open = Terrain.columns(dug({ cut(10, 40) }))
		expect(open.ground[5]).toBeCloseTo(12, EPS)
		expect(open.cut[5]).toBe(true)
		expect(open.ground[4]).toBeCloseTo(23, EPS)
	end)

	it("refuse a hollow under standing ground, which a height can't show", function()
		expect(function()
			Terrain.columns(dug({ cut(8, 12) }))
		end).toThrow("hollow")
	end)

	it("refuse anything but digging", function()
		local fill = cut(8, 40)
		fill.material = lune.Enum.Material.Rock
		expect(function()
			Terrain.columns(dug({ fill }))
		end).toThrow("Rock")
	end)
end)

describe("the parts tools/look draws", function()
	it("put the office, the washhouse and the flagpole at their sites", function()
		for _, id in { "camp_office", "washhouse" } do
			local floor = only(`Camp/Greybox/{id}/Floor`)
			expect(floor.cframe[1]).toBeCloseTo(sites[id].x, EPS)
			expect(floor.cframe[3]).toBeCloseTo(sites[id].z, EPS)
			local top = floor.cframe[2] + floor.size[2] / 2
			expect(top).toBeCloseTo(Heightmap.height(sites[id].x, sites[id].z), 0.6)
		end
		local pole = only("Camp/Greybox/flagpole_green/Flagpole")
		expect(pole.cframe[1]).toBeCloseTo(Sites.FLAGPOLE.x, EPS)
		expect(pole.cframe[3]).toBeCloseTo(Sites.FLAGPOLE.z, EPS)
	end)

	it("keep the shapes the entrance is made of: logs, gables, shrubs and boxes", function()
		local shapes = { box = "Block", cylinder = "Cylinder", wedge = "Wedge", ball = "Ball" }
		local seen = {}
		for path, pieces in
			{
				["Camp/Greybox/entrance_arch"] = Entrance.archParts(),
				["Camp/Greybox/entrance_arch/DropOffIsland"] = Entrance.islandParts(),
			}
		do
			for _, piece in pieces do
				for _, p in parts(`{path}/{piece.name}`) do
					expect(`{piece.name} {p.shape}`).toBe(`{piece.name} {shapes[piece.kind]}`)
					seen[p.shape] = true
				end
			end
		end
		expect(seen.Block and seen.Cylinder and seen.Wedge and seen.Ball).toBe(true)
	end)

	it("keep the island's colours, and tree trunks unseen", function()
		local island = "Camp/Greybox/entrance_arch/DropOffIsland"
		expect(only(`{island}/IslandMulch`).color).toEqual({ 112, 84, 58 })
		expect(only(`{island}/IslandShrub1`).color).toEqual({ 64, 112, 56 })
		expect(only(`{island}/IslandShrub1`).transparency).toBe(0)
		local trunks = parts("Scenery/Tree/Trunk") -- what a climber bumps into, inside the tree that is seen
		expect(#trunks > 300).toBe(true)
		for _, trunk in trunks do
			expect(trunk.transparency).toBe(1)
		end
	end)

	it("have a shape, or stop the export", function()
		local corner = lune.Instance.new("CornerWedgePart")
		expect(function()
			Scene.shape(corner)
		end).toThrow("CornerWedgePart")
	end)

	it("climb the summit in Treads' steps, each where and as high as it should be", function()
		local summit = Treads.FLIGHTS[1]
		for _, f in Treads.FLIGHTS do
			summit = if f.yHigh > summit.yHigh then f else summit
		end
		local length = math.sqrt((summit.high.x - summit.low.x) ^ 2 + (summit.high.z - summit.low.z) ^ 2)
		local ux, uz = (summit.high.x - summit.low.x) / length, (summit.high.z - summit.low.z) / length
		local steps = {}
		for _, p in shown.parts do
			if string.find(p.path, `Camp/Greybox/Paths/Stairs{summit.index}/`, 1, true) then
				table.insert(steps, p)
			end
		end
		expect(#steps).toBe(#summit.treads)
		expect(#steps > 20).toBe(true)
		for i, t in summit.treads do
			local p = steps[i]
			expect(p.cframe[1]).toBeCloseTo(summit.low.x + ux * t.cz, EPS)
			expect(p.cframe[3]).toBeCloseTo(summit.low.z + uz * t.cz, EPS)
			expect(p.cframe[2] + p.size[2] / 2).toBeCloseTo(t.top, EPS)
			-- Its own Z runs up the flight, its X across: the third and first columns of the turn.
			expect(math.abs(p.cframe[6] * ux + p.cframe[12] * uz)).toBeCloseTo(1, EPS)
			expect(math.abs(p.cframe[4] * ux + p.cframe[10] * uz)).toBeCloseTo(0, EPS)
			-- No ground over a step where it is walked, but what the voxels round off beside a cut.
			local at = column(p.cframe[1], p.cframe[3])
			expect(ground.ground[at] <= t.top + 2 + EPS).toBe(true)
		end
	end)

	it("give the entrance its arch, over the road and facing it", function()
		local board = only("Camp/Sign/Board")
		expect(board.cframe[1]).toBeCloseTo(Sites.GATE.x, 1)
		expect(board.cframe[3]).toBeCloseTo(Sites.GATE.z, 3)
		expect(bottom(board) - Heightmap.height(Sites.GATE.x, Sites.GATE.z) > 10).toBe(true)
		local faces = {}
		for _, s in shown.surfaces do
			if s.path == "Camp/Sign/Board" then
				expect(s.text).toBe("Camp Ann")
				expect(s.pixelsPerStud).toBe(35)
				expect(s.size[1]).toBeCloseTo(board.size[1], EPS)
				expect(s.lightInfluence).toBeCloseTo(0.25, EPS)
				expect(s.padding[1]).toBeCloseTo(0.04, EPS)
				expect(s.padding[2]).toBeCloseTo(0.08, EPS)
				expect(s.cframe).toEqual(board.cframe)
				faces[s.face] = true
			end
		end
		expect(faces.Front and faces.Back).toBe(true)
	end)

	it("turn each plaque's words outwards, off the gatehouse and off the parking post", function()
		local post = Entrance.baySignParts()
		local behind = {
			["Camp/Greybox/entrance_arch/GatehouseSignFront"] = { x = Entrance.GATEHOUSE_X, z = Sites.GATE.z },
			["Camp/Greybox/entrance_arch/GatehouseSignDoor"] = { x = Entrance.GATEHOUSE_X, z = Sites.GATE.z },
			["Camp/Greybox/parking_bay/ParkingSignBoard"] = { x = post.cx, z = post.cz },
		}
		local plaques = 0
		for _, s in shown.surfaces do
			local from = behind[s.path]
			if from then
				plaques += 1
				-- Which way the face looks: its Z, or against it for the front.
				local way = if s.face == "Back" then 1 else -1
				local x, z = s.cframe[1] - from.x, s.cframe[3] - from.z
				local out = way * (x * s.cframe[6] + z * s.cframe[12])
				expect(out > 0.9 * math.sqrt(x * x + z * z)).toBe(true)
			end
		end
		expect(plaques).toBe(4)
	end)

	it("draw a lamp post in its real box, and say it stands in for a mesh", function()
		local art = WorldArt.PROPS.lampPost
		local lamps = {}
		for _, e in Decor.world() do
			if e.kind == "lampPost" then
				table.insert(lamps, e)
			end
		end
		local drawn = {}
		for _, p in shown.parts do
			if p.mesh and p.mesh.id == art.id then
				table.insert(drawn, p)
			end
		end
		expect(#drawn).toBe(#lamps)
		for i, p in drawn do
			expect(p.mesh.stands).toBe("box")
			expect(p.size[2]).toBeCloseTo(art.size.y * art.scale, EPS)
			local near = math.huge
			for _, e in lamps do
				near = math.min(near, math.abs(p.cframe[1] - e.x) + math.abs(p.cframe[3] - e.z))
			end
			expect(near).toBeCloseTo(0, EPS)
			expect(bottom(p)).toBeCloseTo(Heightmap.height(p.cframe[1], p.cframe[3]), 0.5)
		end
		local trees = 0
		for _, p in shown.parts do
			trees += if p.mesh and p.mesh.stands == "tree" then 1 else 0
		end
		expect(trees > 300).toBe(true)
	end)

	it("keep a car's wheels on the car, and the car on the road", function()
		local cars, wheels = parts("Camp/Car/Root"), parts("Camp/Car/Wheel")
		expect(#cars > 0).toBe(true)
		expect(#wheels).toBe(4 * #cars)
		for _, w in wheels do
			local near, root = math.huge, nil
			for _, c in cars do
				local far = math.abs(w.cframe[1] - c.cframe[1]) + math.abs(w.cframe[3] - c.cframe[3])
				if far < near then
					near, root = far, c
				end
			end
			expect(near < 8).toBe(true)
			-- How far under the car's middle its tyres reach, up the car's own Y: that is where the road should be.
			local r = root.cframe
			local under = (r[1] - w.cframe[1]) * r[5] + (r[2] - w.cframe[2]) * r[8] + (r[3] - w.cframe[3]) * r[11]
			expect(r[2] - under - w.size[2] / 2).toBeCloseTo(Heightmap.drawn(r[1], r[3]), 0.05)
		end
	end)

	it("leave no visible part out without saying so", function()
		expect(#shown.warnings).toBe(0)
		local seen = 0
		for _, thing in shown.world.workspace:GetDescendants() do
			if thing:IsA("BasePart") and thing.ClassName ~= "Terrain" then
				seen += 1
			end
		end
		local told = 0
		local prompts = false
		for _, left in shown.leftOut do
			told += left.parts
			prompts = prompts or string.find(left.what, "prompts", 1, true) ~= nil
		end
		expect(#shown.parts + told).toBe(seen)
		expect(prompts).toBe(true)
	end)
end)

describe("the labels tools/look draws", function()
	it("keep the flagpole's and the dock's size in pixels and how far off they show", function()
		local name = billboard("Flagpole Green")
		local pole = only("Camp/Greybox/flagpole_green/Flagpole")
		expect(name.size[2]).toBe(220)
		expect(name.size[4]).toBe(40)
		expect(name.size[1] + name.size[3]).toBe(0)
		expect(name.range).toBeCloseTo(Sites.labelRange(sites.flagpole_green.x, sites.flagpole_green.z), EPS)
		expect(name.at[1]).toBeCloseTo(pole.cframe[1], EPS)
		expect(name.at[2]).toBeCloseTo(pole.cframe[2], EPS)
		expect(name.wrapped).toBe(false)
		expect(name.onTop).toBe(false)
		local lot = billboard("Swim Dock\nFor sale $8,000")
		expect(lot.size[4]).toBe(44)
		expect(lot.offset[2]).toBe(3)
		expect(lot.range).toBeCloseTo(Decor.labelRange("waterfront_dock"), EPS)
	end)

	it("show from anywhere if their range is 0 or endless, as in Roblox", function()
		expect(Scene.range(0)).toBe(1e9)
		expect(Scene.range(math.huge)).toBe(1e9)
		expect(Scene.range(46)).toBe(46)
	end)

	it("float over campers' heads, not at their feet", function()
		expect(#shown.figures > 0).toBe(true)
		for _, f in shown.figures do
			expect(f.feet).toBeCloseTo(f.cframe[2] - f.lift, EPS)
			local label = nil
			for _, b in shown.billboards do
				if b.text == f.name then
					label = b
				end
			end
			if label then
				expect(label.at[2] > f.cframe[2] + 0.5).toBe(true)
				expect(label.at[2] < f.cframe[2] + 3).toBe(true)
			end
		end
	end)
end)

describe("the light and the views", function()
	it("are the hour's", function()
		expect(shown.lighting.clock).toBeCloseTo(HOUR, 0.05)
		local lamps = 0
		for _, l in shown.lights do
			lamps += if l.kind == "PointLight" and l.enabled then 1 else 0
		end
		expect(lamps > 14).toBe(true)
	end)

	it("look from over the ground", function()
		local names = {}
		for _, v in Views.all() do
			names[v.name] = v
			local at = column(v.from[1], v.from[3])
			if at >= 1 and at <= #ground.ground then
				expect(v.from[2] > ground.ground[at] + 2).toBe(true)
			end
		end
		for _, name in
			{
				"county-road",
				"arch",
				"flagpole-green",
				"stairs-foot",
				"stairs-top",
				"footbridge",
				"blob-tower",
				"lake",
				"overview",
			}
		do
			expect(`{name} {names[name] ~= nil}`).toBe(`{name} true`)
		end
		local rise = 0
		for _, f in Treads.FLIGHTS do
			rise = if f.yHigh == names["stairs-top"].head[2] - Views.EYE then f.yHigh - f.yLow else rise
		end
		expect(rise > 0).toBe(true)
		expect(names["stairs-top"].from[2] - names["stairs-foot"].from[2] > rise - 1).toBe(true)
	end)

	it("come in from behind a wall, as Roblox's camera does", function()
		local wall =
			{ shape = "Block", size = { 1, 40, 40 }, cframe = { 6, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, transparency = 0 }
		local view = { name = "a", title = "a", head = { 0, 0, 0 }, from = { 12, 0, 0 }, to = { -9, 0, 0 } }
		expect(Views.clear(view, { wall }).from[1]).toBeCloseTo(5, EPS)
		wall.transparency = 1
		expect(Views.clear(view, { wall }).from[1]).toBe(12)
		wall.transparency, wall.cframe[1] = 0, 14
		expect(Views.clear(view, { wall }).from[1]).toBe(12)
		-- The camera behind the spawn would be in the camp office.
		local seen = shown.views[3]
		expect(seen.name).toBe("flagpole-green")
		expect(seen.from[1] < Views.all()[3].from[1] - 1).toBe(true)
	end)
end)

describe("the scenes of the lodge levels", function()
	-- A made-up scene: a lodge and another thing, a camper, and ground 1 stud a column too high everywhere, under water.
	local function scene(): any
		local ground, water, materials = {}, {}, {}
		local nx, nz = 80, 80
		for c = 1, nx * nz do
			ground[c], water[c], materials[c] = 30, 31, "Sand"
		end
		return {
			parts = { { path = "Camp/Sites/lodge_1/Floor" }, { path = "Camp/Greybox/washhouse/Floor" } },
			billboards = { { path = "Camp/Sites/lodge_1/Roof", range = 85 }, { path = "Camp/Lots/x", range = 85 } },
			figures = { {} },
			terrain = {
				x0 = -260,
				z0 = 40,
				nx = nx,
				nz = nz,
				voxel = 4,
				ground = ground,
				water = water,
				materials = materials,
			},
		}
	end
	local function column(t: any, x: number, z: number): number
		return math.floor((x - t.x0) / t.voxel) * t.nz + math.floor((z - t.z0) / t.voxel) + 1
	end

	it("draws the row alone, nobody in it, its names readable from any distance", function()
		local row = scene()
		Scene.rowOnly(row)
		expect(#row.parts).toBe(1)
		expect(#row.billboards).toBe(1)
		expect(row.billboards[1].range).toBe(1e9)
		expect(#row.figures).toBe(0)
	end)

	it("lays the ground flat and dry just under the lodges' floors, and leaves it alone far off", function()
		local row = scene()
		Scene.rowOnly(row)
		local t = row.terrain
		for _, spot in Views.ROW do
			for _, at in { { -19, -14 }, { 19, 19 }, { 0, 0 } } do
				local c = column(t, spot.x + at[1], spot.z + at[2])
				expect(t.ground[c] < spot.y and t.ground[c] > spot.y - 1).toBe(true)
				expect(t.water[c]).toBe(false)
				expect(t.materials[c]).toBe("Grass")
			end
		end
		local far = column(t, 50, 340)
		expect(t.ground[far]).toBe(30)
		expect(t.water[far]).toBe(31)
		expect(t.materials[far]).toBe("Sand")
	end)

	it("looks at the row from near enough to fill the picture, and at each lodge of it", function()
		local views = Views.lodges()
		expect(#views).toBe(2 + #Views.ROW)
		local head, across = views[1], Views.ROW[4].x - Views.ROW[1].x + 38
		-- A 16:9 picture at Roblox's 70 degrees up and down takes in this much at the lodges' fronts.
		local wide = 2 * (head.from[3] - (Views.ROW[1].z + 19)) * math.tan(math.rad(35)) * 16 / 9
		expect(across < wide and across > 0.8 * wide).toBe(true)
	end)

	it("looks at Lodge 1 in the camp from about 150 studs first, and from the middle of it", function()
		local lodge = sites.lodge_1
		local views = Views.lodgeCamp()
		expect(#views).toBe(2)
		local function off(v: any): number
			return math.sqrt((v.from[1] - lodge.x) ^ 2 + (v.from[3] - lodge.z) ^ 2)
		end
		local head = assert(views[2].head, "a player's view")
		expect(math.sqrt((head[1] - Sites.FLAGPOLE.x) ^ 2 + (head[3] - Sites.FLAGPOLE.z) ^ 2) < 20).toBe(true)
		expect(math.abs(off(views[1]) - 150) < 10).toBe(true)
		for _, v in views do
			expect(math.abs(v.to[1] - lodge.x) + math.abs(v.to[3] - lodge.z) < 1).toBe(true)
		end
	end)
end)

describe("a world nobody draws", function()
	it("records nothing", function()
		expect(Roblox.new(1).drawing).toBe(nil)
	end)
end)
