--!nocheck
-- The shop's outfit card: the real client (src/client, on tests/roblox.luau's stand-ins) against the real server. A
-- picked outfit's counselor turns beside the rows before anything is bought. Not --!strict, like whole-camp.spec: the
-- stand-ins take any property. How it looks on a screen needs Studio.

local lune = require("@lune/roblox")

local Harness = require("./harness")
local Outfits = require("../src/shared/Outfits")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local FRAME = 1 / 4
local ANN, BEN = 11, 22

-- A server that has opened with Ann directing on $50,000 (enough for either cash outfit), her client running, and Ben
-- on her staff if `staff` says the client is his.
local function open(width: number?, height: number?, staff: boolean?): any
	local profile = SaveData.default(50_000, 1)
	local world = Roblox.new(1, { [`player_{ANN}`] = profile })
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
		world.step(FRAME)
	end
	local ann = world.join("Ann", ANN)
	for _ = 1, 8 do
		world.step(FRAME)
	end
	local player = if staff then world.join("Ben", BEN) else ann
	for _ = 1, 8 do
		world.step(FRAME)
	end
	world.client(player, width or 568, height or 262)
	local here = { world = world, player = player }
	here.gui = player.PlayerGui.CampHud
	function here.run(seconds: number)
		for _ = 1, seconds / FRAME do
			world.step(FRAME)
		end
		assert(#world.errors == 0, world.errors[1])
		assert(#world.warnings == 0, world.warnings[1])
	end
	function here.find(parent: any, text: string): any
		for _, child in parent:GetChildren() do
			if child:IsA("TextButton") and child.Text == text then
				return child
			end
		end
		return nil
	end
	function here.tap(button: any)
		assert(button, "there is no such button")
		world.tap(button)
		here.run(FRAME)
	end
	function here.shop(): any
		return here.gui.Shop:FindFirstChildOfClass("ScrollingFrame")
	end
	function here.toggle()
		here.tap(here.find(here.gui, "Shop"))
	end
	function here.back(): any
		return here.shop():FindFirstChild("Top"):FindFirstChild("Back")
	end
	function here.wardrobe()
		here.toggle()
		here.tap(here.shop():FindFirstChild("Wardrobe"))
	end
	function here.row(id: string): any
		return here.shop():FindFirstChild(id)
	end
	function here.card(): any
		return here.gui.OutfitCard
	end
	-- What the card's counselor wears: shirt and shorts, as "r g b / r g b"; nil with no counselor in it.
	function here.wears(): string?
		local rig = here.card().Figure:FindFirstChildOfClass("Model")
		if not rig then
			return nil
		end
		local function rgb(part: any): string
			local c = part.Color
			return `{math.round(c.R * 255)} {math.round(c.G * 255)} {math.round(c.B * 255)}`
		end
		return `{rgb(rig.UpperTorso)} / {rgb(rig.LeftUpperLeg)}`
	end
	function here.camera(): any
		return here.card().Figure.CurrentCamera.CFrame.Position
	end
	function here.frames(): number
		return world.listening(world.game:GetService("RunService"), "RenderStepped")
	end
	here.run(1)
	return here
end

local function colours(id: string): string
	local outfit = assert(Outfits.get(id))
	return `{table.concat(outfit.shirt, " ")} / {table.concat(outfit.shorts, " ")}`
end

describe("the shop's outfits", function()
	local at = open()

	it("are a page of their own, with the card out of the way until then", function()
		at.toggle()
		expect(at.card().Visible).toBe(false)
		expect(at.row("lifeguard")).toBe(nil)
		expect(at.frames()).toBe(0)
		at.tap(at.shop():FindFirstChild("Wardrobe"))
		expect(at.card().Visible).toBe(true)
		expect(at.row("lifeguard") ~= nil).toBe(true)
		expect(at.frames()).toBe(1)
	end)

	it("open on the worn one, with what the card says of it", function()
		expect(at.wears()).toBe(colours("classicGreen"))
		expect(at.card().OutfitName.Text).toBe("Classic Green")
		expect(at.card().How.Text).toBe("Wearing now")
		expect(at.card().Action.Text).toBe("Wearing")
	end)

	it("show each listed outfit in its own colours on a tap, not under a passing mouse, buying nothing", function()
		local listed = 0
		for _, outfit in Outfits.CATALOG do
			local row = at.row(outfit.id)
			if row then
				listed += 1
				at.tap(row)
				expect(at.wears()).toBe(colours(outfit.id))
				expect(at.card().OutfitName.Text).toBe(outfit.name)
				-- On the way to the card's button the mouse crosses other rows; the button must stay this outfit's.
				local says = at.card().Action.Text
				for _, other in Outfits.CATALOG do
					if at.row(other.id) then
						at.world.hover(at.row(other.id))
					end
				end
				expect(at.wears()).toBe(colours(outfit.id))
				expect(at.card().Action.Text).toBe(says)
			end
		end
		expect(listed).toBe(4) -- the two Robux outfits have no pass yet, so the shop leaves them out
		expect(#at.world.sent).toBe(0)
		expect(#at.world.prompted).toBe(0)
	end)

	it("say how each is got, with the same button as its row", function()
		local says = {
			lifeguard = { "Costs $6,000", "$6,000" },
			trailGuide = { "Costs $45,000", "$45,000" },
			storyteller = { "Earned in Season 3", "Season 3" },
		}
		for id, words in says do
			at.tap(at.row(id))
			expect(at.card().How.Text).toBe(words[1])
			expect(at.card().Action.Text).toBe(words[2])
			expect(at.find(at.row(id), words[2]) ~= nil).toBe(true)
		end
	end)

	it("turn the whole counselor round once in eight seconds", function()
		local from = at.camera()
		at.run(2)
		local quarter = at.camera()
		at.run(2)
		local half = at.camera()
		at.run(4)
		local root = at.card().Figure:FindFirstChildOfClass("Model").PrimaryPart.Position
		local function out(p: any): any
			return lune.Vector3.new(p.X - root.X, 0, p.Z - root.Z)
		end
		expect((at.camera() - from).Magnitude < 0.01).toBe(true)
		expect(math.abs(out(from):Dot(out(quarter))) < 0.01).toBe(true)
		expect((out(from) + out(half)).Magnitude < 0.01).toBe(true)
		-- Far enough to see all of it, head to foot, on a 30 degree camera.
		local size = select(2, at.card().Figure:FindFirstChildOfClass("Model"):GetBoundingBox())
		expect(out(from).Magnitude * math.tan(math.rad(15)) >= size.Y / 2).toBe(true)
	end)

	it("keep one counselor, one camera and one loop however often the rows are redrawn", function()
		at.tap(at.row("trailGuide"))
		for i = 1, 6 do
			at.world.ReplicatedStorage.CampState:SetAttribute("SeasonPlan", `plan {i}`)
			at.run(FRAME)
		end
		local models, cameras = 0, 0
		for _, child in at.card().Figure:GetChildren() do
			models += if child:IsA("Model") then 1 else 0
			cameras += if child:IsA("Camera") then 1 else 0
		end
		expect(models).toBe(1)
		expect(cameras).toBe(1)
		expect(at.frames()).toBe(1)
		expect(at.wears()).toBe(colours("trailGuide"))
		local actions = 0
		for _, child in at.card():GetChildren() do
			actions += if child:IsA("TextButton") then 1 else 0
		end
		expect(actions).toBe(1)
	end)

	it("stop when the shop closes, and when it goes back to the camp", function()
		at.toggle()
		expect(at.card().Visible).toBe(false)
		expect(at.frames()).toBe(0)
		expect(at.card().Figure:FindFirstChildOfClass("Model")).toBe(nil)
		at.wardrobe()
		expect(at.frames()).toBe(1)
		expect(at.wears()).toBe(colours("classicGreen"))
		at.tap(at.back())
		expect(at.card().Visible).toBe(false)
		expect(at.frames()).toBe(0)
		expect(at.shop():FindFirstChild("Wardrobe") ~= nil).toBe(true)
		at.tap(at.shop():FindFirstChild("Wardrobe"))
	end)

	it("buy from the card with the row's request, then wear it", function()
		at.tap(at.row("lifeguard"))
		at.tap(at.card().Action)
		at.run(1)
		expect(#at.world.sent).toBe(1)
		expect(table.concat(at.world.sent[1], " ")).toBe("Buy outfit lifeguard")
		expect(at.card().How.Text).toBe("Wearing now")
		expect(at.wears()).toBe(colours("lifeguard"))
		at.tap(at.row("classicGreen"))
		expect(at.card().How.Text).toBe("Owned")
		at.tap(at.card().Action)
		at.run(1)
		expect(table.concat(at.world.sent[2], " ")).toBe("Buy wear classicGreen")
	end)

	it("put the shop and card where HudLayout has them, and follow the screen", function()
		local shop, card = at.gui.Shop, at.card()
		expect(shop.Size.X.Offset).toBe(300)
		expect(card.Position.X.Offset).toBe(320)
		expect(card.Size.X.Offset).toBe(145)
		at.world.resize(320, 510)
		at.run(FRAME)
		expect(card.Position.Y.Offset).toBe(32)
		expect(shop.Position.Y.Offset).toBe(210)
		at.tap(at.back())
		expect(shop.Position.Y.Offset).toBe(66) -- the camp's shop stands where it did
	end)
end)

describe("the outfit card without its counselor", function()
	it("still says what the outfit is, and shows the counselor once it arrives", function()
		local at = open()
		local folder = at.world.ReplicatedStorage.OutfitPreviews
		folder.Parent = nil
		at.wardrobe()
		at.run(1)
		expect(at.card().Visible).toBe(true)
		expect(at.card().OutfitName.Text).toBe("Classic Green")
		expect(at.wears()).toBe(nil)
		folder.Parent = at.world.ReplicatedStorage
		at.run(1)
		expect(at.wears()).toBe(colours("classicGreen"))
	end)

	it("waits for a rig that hasn't loaded its parts", function()
		local at = open()
		local folder = at.world.ReplicatedStorage.OutfitPreviews
		local rig = folder.classicGreen
		rig.Parent = nil
		at.world.create("Model", "classicGreen", folder)
		at.wardrobe()
		at.run(1)
		expect(at.wears()).toBe(nil)
		folder.classicGreen:Destroy()
		rig.Parent = folder
		at.run(1)
		expect(at.wears()).toBe(colours("classicGreen"))
	end)
end)

describe("the outfits page", function()
	it("ignores its buy buttons for a moment after opening, so a double tap buys nothing", function()
		local at = open()
		at.wardrobe() -- a quarter of a second ago
		at.tap(at.find(at.row("lifeguard"), "$6,000"))
		expect(#at.world.sent).toBe(0)
		at.tap(at.back())
		at.tap(at.shop():FindFirstChild("Wardrobe"))
		at.tap(at.row("lifeguard"))
		at.tap(at.back())
		at.tap(at.shop():FindFirstChild("Wardrobe")) -- the earlier opening's wait must not arm this one
		at.tap(at.card().Action)
		expect(#at.world.sent).toBe(0)
	end)

	it("buys and wears from a row's own button", function()
		local at = open()
		at.wardrobe()
		at.run(1)
		at.tap(at.find(at.row("lifeguard"), "$6,000"))
		at.run(1)
		expect(table.concat(at.world.sent[1], " ")).toBe("Buy outfit lifeguard")
		at.tap(at.find(at.row("classicGreen"), "Wear"))
		at.run(1)
		expect(table.concat(at.world.sent[2], " ")).toBe("Buy wear classicGreen")
	end)

	it("shows the camp's cash and keeps it up to date", function()
		local at = open()
		at.wardrobe()
		at.run(1)
		local cash = at.shop():FindFirstChild("Top"):FindFirstChild("Cash")
		local before = cash.Text
		expect(before).toBe("$50,000")
		at.tap(at.find(at.row("lifeguard"), "$6,000"))
		at.run(1)
		expect(at.shop():FindFirstChild("Top"):FindFirstChild("Cash").Text).toBe("$44,000")
	end)

	it("puts a director who becomes staff back on the ordinary shop", function()
		local at = open()
		at.wardrobe()
		at.player:SetAttribute("Role", "Staff")
		at.run(FRAME)
		expect(at.card().Visible).toBe(false)
		expect(at.frames()).toBe(0)
		expect(at.row("lifeguard")).toBe(nil)
		expect(at.shop():FindFirstChild("Top")).toBe(nil)
	end)
end)

describe("the ordinary shop page", function()
	local function messHall(at: any): any
		for _, child in at.shop():GetChildren() do
			if child:IsA("TextButton") and string.find(child.Text, "Mess Hall", 1, true) then
				return child
			end
		end
		return nil
	end

	it("ignores its buy buttons for a moment after it is turned to, so a double tap on Back buys nothing", function()
		local at = open()
		at.toggle() -- a quarter of a second ago
		at.tap(messHall(at))
		expect(#at.world.sent).toBe(0)
		at.run(1)
		at.tap(at.shop():FindFirstChild("Wardrobe"))
		at.tap(at.back())
		at.tap(messHall(at))
		expect(#at.world.sent).toBe(0)
		at.run(1)
		at.tap(messHall(at))
		expect(#at.world.sent).toBe(1)
	end)

	it("stays where it was scrolled to, past the outfits and a closed shop", function()
		local at = open()
		at.toggle()
		local function scroll(): number
			return at.shop().CanvasPosition.Y
		end
		at.shop().CanvasPosition = lune.Vector2.new(0, 120)
		at.tap(at.shop():FindFirstChild("Wardrobe"))
		expect(scroll()).toBe(0)
		at.tap(at.back())
		expect(scroll()).toBe(120)
		at.toggle()
		at.toggle()
		expect(scroll()).toBe(120)
		at.tap(at.shop():FindFirstChild("Wardrobe"))
		at.toggle() -- closed on the outfits page
		at.toggle()
		expect(scroll()).toBe(120)
		at.tap(at.shop():FindFirstChild("Wardrobe"))
		at.player:SetAttribute("Role", "Staff")
		at.run(FRAME)
		expect(scroll()).toBe(120)
	end)
end)

describe("staff's shop", function()
	it("has no outfits to open", function()
		local at = open(568, 262, true)
		at.toggle()
		expect(at.shop():FindFirstChild("Wardrobe")).toBe(nil)
		expect(at.card().Visible).toBe(false)
		expect(at.frames()).toBe(0)
	end)
end)
