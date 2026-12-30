--!strict
-- The test panel, in Studio only: the checks to do by hand (Shared.TestChecks), a line on what to judge and buttons that
-- set each one up, and how fast the server is stepping. It only asks; the server's TestPanel acts, in Studio alone.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local HudLayout = require(Shared:WaitForChild("HudLayout") :: ModuleScript)
local TestChecks = require(Shared:WaitForChild("TestChecks") :: ModuleScript)

local BLUE = Color3.fromRGB(41, 128, 185)
local GRAY = Color3.fromRGB(110, 100, 90)

-- The HUD's building blocks (init.client).
export type Kit = {
	panel: (name: string, parent: Instance) -> Frame,
	list: (parent: GuiObject, spacing: number) -> UIListLayout,
	text: (parent: Instance, height: number, size: number, order: number) -> TextLabel,
	button: (parent: Instance, label: string, color: Color3, order: number, onClick: () -> ()) -> TextButton,
	openOutfits: () -> (),
}

local TestPanel = {}

local function wrapped(kit: Kit, parent: Instance, size: number, order: number, words: string): TextLabel
	local label = kit.text(parent, 0, size, order)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.TextWrapped = true
	label.Text = words
	return label
end

local function number(of: Instance, name: string): number
	local value = of:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

function TestPanel.start(gui: ScreenGui, kit: Kit)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TestPanel") :: RemoteEvent
	local campState = ReplicatedStorage:WaitForChild("CampState")
	-- The server's answer to a button that shows something on this screen.
	remote.OnClientEvent:Connect(function(what: unknown)
		if what == "outfits" then
			kit.openOutfits()
		end
	end)

	local frame = kit.panel("TestPanel", gui)
	frame.ClipsDescendants = true
	kit.list(frame, 6)

	local body: ScrollingFrame
	local server: TextLabel
	local title: TextButton
	local function show(open: boolean)
		body.Visible = open
		server.Visible = open
		title.Text = if open then "Test panel  (hide)" else "Test panel  (show)"
		local rect = HudLayout.testPanel(gui.AbsoluteSize.X, gui.AbsoluteSize.Y, open)
		frame.Position = UDim2.fromOffset(rect.x, rect.y)
		frame.Size = UDim2.fromOffset(rect.width, rect.height)
	end
	title = kit.button(frame, "", GRAY, 1, function()
		show(not body.Visible)
	end)
	title.Size = UDim2.new(1, 0, 0, 28)

	server = kit.text(frame, 52, 14, 2) -- three lines: the first can wrap
	server.TextWrapped = true

	body = Instance.new("ScrollingFrame")
	body.LayoutOrder = 3
	body.Size = UDim2.new(1, 0, 1, -92)
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.ScrollBarThickness = 6
	body.CanvasSize = UDim2.new()
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.Parent = frame
	kit.list(body, 6)
	local gutter = Instance.new("UIPadding")
	gutter.PaddingRight = UDim.new(0, 10) -- clear of the scroll bar
	gutter.Parent = body
	-- On a phone it covers part of the HUD, so there it starts folded.
	show(HudLayout.testPanelFits(gui.AbsoluteSize.Y))
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		show(body.Visible)
	end)

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	wrapped(kit, body, 14, nextOrder(), "Only in Studio. Once you use it, nothing is saved until you press Stop.")
	for i, check in TestChecks.LIST do
		wrapped(kit, body, 18, nextOrder(), `{i}. {check.title}`)
		wrapped(kit, body, 14, nextOrder(), check.judge)
		for _, each in check.buttons do
			local b = kit.button(body, each.label, BLUE, nextOrder(), function()
				remote:FireServer(each.id)
			end)
			b.Size = UDim2.new(1, 0, 0, 30)
			b.TextSize = 15
		end
	end

	while true do
		server.Text = `Server: {number(remote, "Hz")} steps a second, slowest {number(remote, "WorstMs")} ms (last 20 s)\n`
			.. `{number(campState, "Campers")} campers, {number(remote, "Walking")} walking`
		task.wait(1)
	end
end

return TestPanel
