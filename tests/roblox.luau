--!nocheck
-- Small stand-ins for the parts of Roblox the server uses, so tests/whole-camp.spec.luau can run src/server as it is,
-- on a clock the test moves. Instances, datatypes and enums are Lune's own (@lune/roblox), so a misspelt property, a
-- wrong type or a class that doesn't exist still errors. Added here: what only the engine does, that is signals, the
-- task scheduler, players and characters, remotes, prompts, DataStores and passes. Not here: physics, pathfinding,
-- rendering, replication. `world.client` runs src/client for one player in the same world, so it sees at once what the
-- server sets; nothing is laid out or drawn, so its pieces have only the places and sizes it gives them. `drawing`
-- (below) keeps what tools/look draws the camp from. A method, signal or property that neither Lune nor CLASS below has
-- for that class errors, so a gap can't pass unseen, but the arguments of the methods that do nothing here (terrain,
-- Emit) aren't checked. Not --!strict, unlike the rest of tests/: no type describes a stand-in that takes any property.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local lune = require("@lune/roblox")

local SERVER = "src/server"
local SHARED = "src/shared"
local CLIENT = "src/client"

export type World = any

-- By name: the shared modules, which are pure, so Lune loads them as in any other spec, and the server's sources. Both
-- are read now, because reading a file yields to Lune's scheduler and not the world's.
local shared: { [string]: any } = {}
for _, file in fs.readDir(SHARED) do
	local name = string.match(file, "^(%w+)%.luau$")
	if name then
		shared[name] = require(`../{SHARED}/{name}`)
	end
end
local sources: { [string]: string } = {}
for _, file in fs.readDir(SERVER) do
	local name = string.match(file, "^([%w%.]+)%.luau$")
	if name then
		sources[name] = fs.readFile(`{SERVER}/{file}`)
	end
end

local clientSources: { [string]: string } = {}
for _, file in fs.readDir(CLIENT) do
	local name = string.match(file, "^([%w%.]+)%.luau$")
	if name then
		clientSources[name] = fs.readFile(`{CLIENT}/{file}`)
	end
end

local Roblox = {}

local REAL = newproxy() -- the key of a stand-in instance's Lune instance

-- What the stand-ins add to Lune's instances, by the class that has it in Roblox: signals, properties Lune doesn't have
-- or only reads from a file, and methods.
local SIGNALS = {
	Activated = "GuiButton",
	CharacterAdded = "Player",
	ChildAdded = "Instance",
	Destroying = "Instance",
	Died = "Humanoid",
	DescendantAdded = "Instance",
	Heartbeat = "RunService",
	MouseEnter = "GuiObject",
	OnClientEvent = "RemoteEvent",
	OnServerEvent = "RemoteEvent",
	PlayerAdded = "Players",
	PlayerRemoving = "Players",
	PromptGamePassPurchaseFinished = "MarketplaceService",
	RenderStepped = "RunService",
	Triggered = "ProximityPrompt",
}
local EXTRA = {
	AbsoluteSize = "GuiBase2d",
	AssemblyLinearVelocity = "BasePart",
	CurrentCamera = "ViewportFrame",
	JobId = "DataModel",
	LocalPlayer = "Players",
	Occupant = "Seat",
	PreferredInput = "UserInputService",
	ProcessReceipt = "MarketplaceService",
	TextureID = "MeshPart",
	WorldPivot = "Model",
}
local CLASS = {
	AddTag = "CollectionService",
	BindToClose = "DataModel",
	Clear = "Terrain",
	ClearAllChildren = "Instance",
	Clone = "Instance",
	CreateHumanoidModelFromDescription = "Players",
	CreateMeshPartAsync = "InsertService",
	Destroy = "Instance",
	Emit = "ParticleEmitter",
	FillBlock = "Terrain",
	FireClient = "RemoteEvent",
	FireServer = "RemoteEvent",
	GenerateGUID = "HttpService",
	GetAttributeChangedSignal = "Instance",
	GetBoundingBox = "Model",
	GetDataStore = "DataStoreService",
	GetInstanceAddedSignal = "CollectionService",
	GetPlayerByUserId = "Players",
	GetPlayers = "Players",
	GetPivot = "Model",
	GetProductInfo = "MarketplaceService",
	GetPropertyChangedSignal = "Instance",
	GetTagged = "CollectionService",
	IsStudio = "RunService",
	Kick = "Player",
	LoadAnimation = "Animator",
	LoadAsset = "InsertService",
	PivotTo = "Model",
	Play = "Sound",
	PromptGamePassPurchase = "MarketplaceService",
	PromptProductPurchase = "MarketplaceService",
	RequestStreamAroundAsync = "Player",
	ScaleTo = "Model",
	SetAttribute = "Instance",
	SetMaterialColor = "Terrain",
	Stop = "Sound",
	UserOwnsGamePassAsync = "MarketplaceService",
	WaitForChild = "Instance",
	WriteVoxelChannels = "Terrain",
}
local CLOSE_SECONDS = 30 -- how long Roblox gives BindToClose

-- A copy of a saved value, which must be what a DataStore takes: strings, finite numbers, booleans, and tables that are
-- lists or string-keyed.
local function saved(value: any): any
	local kind = type(value)
	if kind == "table" then
		assert(getmetatable(value) == nil, "a DataStore can't hold a table with a metatable")
		local copy, list = {}, #value > 0
		for k, v in value do
			assert(type(k) == (if list then "number" else "string"), `a DataStore can't hold the key {k}`)
			copy[k] = saved(v)
		end
		return copy
	end
	assert(
		kind == "string" or kind == "boolean" or kind == "nil" or kind == "number",
		`a DataStore can't hold a {kind}`
	)
	assert(kind ~= "number" or (value == value and math.abs(value) ~= math.huge), "a DataStore can't hold this number")
	return value
end

-- A fresh server that hasn't started. `seed` picks every Random the server makes; `store` is the DataStore's contents,
-- carried from an earlier world to test a rejoin; `swaps` are shared modules, by name, that the server's own requires
-- get in place of the real ones.
function Roblox.new(seed: number, store: { [string]: any }?, swaps: { [string]: any }?): World
	local world = {
		now = 0,
		studio = false, -- a live server, unless a spec says it is Studio
		-- Script errors and warn() calls; what each player was told; who was kicked and why.
		errors = {} :: { string },
		warnings = {} :: { string },
		savesDropped = 0, -- how many of the next saves answer with an error and don't land
		savesUnheard = 0, -- how many of the next saves land and still answer with an error, as Roblox's sometimes do
		told = {} :: { [any]: { string } },
		launched = {} :: { { player: any, action: string, velocity: any } }, -- by the water blob (Remotes.BlobLaunch)
		kicked = {} :: { [any]: string },
		-- By the name of the part a sound is in: how many times it has played, and whether it was last played or stopped.
		played = {} :: { [string]: number },
		playing = {} :: { [string]: boolean },
		store = store or {},
		-- Pass ids a player owns, by user id.
		passes = {} :: { [number]: { [number]: boolean } },
		passesDown = false, -- asking who owns a pass errors
		passAsks = {} :: { [number]: number }, -- how often the server asked, by user
		-- Nil unless set before the server starts, so that no other spec pays for it: what is written to the terrain, in
		-- order ({ writes = {}, fills = {}, colours = {} }), where each welded part sits on its other part
		-- (welds = {}), and `meshSize`, which gives an asset id's real size or nil for one that fails to load.
		drawing = nil :: any,
		-- The player whose client runs (world.client), what it sent the server and what it asked Roblox to sell.
		localPlayer = nil :: any,
		screen = nil :: any,
		sent = {} :: { { any } },
		prompted = {} :: { number },
	}

	-- The task scheduler ------------------------------------------------------------------------

	local sleeping: { { at: number, since: number, thread: thread } } = {}
	local deferred: { { thread: thread, args: any } } = {}

	local function resume(thread: thread, ...)
		local ok, err = coroutine.resume(thread, ...)
		if not ok then
			table.insert(world.errors, `{err}\n{debug.traceback(thread)}`)
		end
	end
	local function asThread(f: any): thread
		return if type(f) == "thread" then f else coroutine.create(f)
	end
	local task = {}
	function task.spawn(f, ...)
		local thread = asThread(f)
		resume(thread, ...)
		return thread
	end
	function task.defer(f, ...)
		local thread = asThread(f)
		table.insert(deferred, { thread = thread, args = table.pack(...) })
		return thread
	end
	function task.delay(seconds: number, f, ...)
		local args = table.pack(...)
		return task.spawn(function()
			task.wait(seconds)
			f(table.unpack(args, 1, args.n))
		end)
	end
	function task.wait(seconds: number?): number
		table.insert(sleeping, {
			at = world.now + (seconds or 0),
			since = world.now,
			thread = coroutine.running(),
		})
		return coroutine.yield()
	end

	local function runDeferred()
		while #deferred > 0 do
			local batch = deferred
			deferred = {}
			for _, d in batch do
				resume(d.thread, table.unpack(d.args, 1, d.args.n))
			end
		end
	end

	-- Signals -----------------------------------------------------------------------------------

	local signals: { [any]: { [string]: any } } = {}

	local function signal(owner: any, name: string)
		signals[owner] = signals[owner] or {}
		local found = signals[owner][name]
		if not found then
			local handlers = {} -- in the order they connected
			found = { handlers = handlers }
			function found:Connect(handler)
				local connection = {}
				table.insert(handlers, { connection = connection, handler = handler })
				function connection:Disconnect()
					for i, each in handlers do
						if each.connection == connection then
							table.remove(handlers, i)
							return
						end
					end
				end
				return connection
			end
			signals[owner][name] = found
		end
		return found
	end

	local function fire(owner: any, name: string, ...)
		local found = signals[owner] and signals[owner][name]
		if found then
			for _, each in table.clone(found.handlers) do
				task.spawn(each.handler, ...)
			end
		end
	end

	-- Instances ---------------------------------------------------------------------------------

	-- Each Lune instance has one stand-in, so either can key a table.
	local standIns = {}
	local meta = {}

	local function wrap(value: any): any
		if typeof(value) == "Instance" then
			local found = standIns[value]
			if not found then
				found = setmetatable({ [REAL] = value }, meta)
				standIns[value] = found
			end
			return found
		elseif type(value) == "table" then
			local list = table.create(#value)
			for i, v in value do
				list[i] = wrap(v)
			end
			return list
		end
		return value
	end
	local function unwrap(value: any): any
		return if type(value) == "table" then rawget(value, REAL) or value else value
	end

	local function create(className: string, name: string?, parent: any): any
		local made = lune.Instance.new(className)
		if name then
			made.Name = name
		end
		if parent then
			made.Parent = unwrap(parent)
		end
		return wrap(made)
	end

	-- The EXTRA properties' values, by stand-in.
	local extra: { [any]: { [string]: any } } = {}

	local METHODS = {}
	local destroyed: { [any]: boolean } = {}

	function meta.__index(self, key: string)
		local real = self[REAL]
		if METHODS[key] and real:IsA(CLASS[key]) then
			return METHODS[key]
		elseif SIGNALS[key] and real:IsA(SIGNALS[key]) then
			return signal(self, key)
		elseif EXTRA[key] and real:IsA(EXTRA[key]) then
			local set = extra[self] and extra[self][key]
			-- The engine measures a gui; here every one is the screen's size until world.resize.
			return if set == nil and key == "AbsoluteSize" then world.screen else set
		end
		if key == "Position" and real:IsA("BasePart") then
			return real.CFrame.Position
		end
		local value = real[key]
		if type(value) == "function" then
			return function(_, ...)
				local args = table.pack(...)
				for i = 1, args.n do
					args[i] = unwrap(args[i])
				end
				return wrap(value(real, table.unpack(args, 1, args.n)))
			end
		end
		return wrap(value)
	end
	function meta.__newindex(self, key: string, value: any)
		local real = self[REAL]
		local watchers = signals[self] and signals[self][`property {key}`]
		local before = watchers and self[key]
		if EXTRA[key] and real:IsA(EXTRA[key]) then
			extra[self] = extra[self] or {}
			extra[self][key] = value
		elseif key == "Position" and real:IsA("BasePart") then
			real.CFrame = lune.CFrame.new(value) * real.CFrame.Rotation
		else
			assert(key ~= "Parent" or not destroyed[self], `the Parent of {self} is locked: it was destroyed`)
			real[key] = unwrap(value)
			if key == "Parent" and value then
				fire(value, "ChildAdded", self)
			end
		end
		if watchers and self[key] ~= before then
			fire(self, `property {key}`)
		end
		-- A weld holds the two parts as they stand when it gets the second. Nothing here moves them after that.
		if world.drawing and (key == "Part0" or key == "Part1") and real.Part0 and real.Part1 then
			world.drawing.welds[self.Part1] = { to = self.Part0, at = self.Part0.CFrame:Inverse() * self.Part1.CFrame }
		end
	end
	function meta.__tostring(self)
		return tostring(self[REAL])
	end

	-- Calls `f` each time the server sets the attribute, changed or not: how the test knows the server ticked.
	local watched: { [any]: { [string]: () -> () } } = {}
	function world.onSet(instance: any, name: string, f: () -> ())
		watched[instance] = watched[instance] or {}
		watched[instance][name] = f
	end

	function METHODS:SetAttribute(name: string, value: any)
		local before = self[REAL]:GetAttribute(name)
		self[REAL]:SetAttribute(name, value)
		if watched[self] and watched[self][name] then
			watched[self][name]()
		end
		if before ~= value then
			fire(self, `attribute {name}`)
		end
	end
	function METHODS:GetAttributeChangedSignal(name: string)
		return signal(self, `attribute {name}`)
	end
	function METHODS:GetPropertyChangedSignal(name: string)
		return signal(self, `property {name}`)
	end

	function METHODS:WaitForChild(name: string, timeout: number?)
		local since = world.now
		while true do
			local found = self:FindFirstChild(name)
			if found then
				return found
			elseif timeout and world.now - since >= timeout then
				return nil
			end
			assert(world.now - since < 60, `waited a minute for {self}.{name}`)
			task.wait()
		end
	end
	-- Lune's own Destroy makes any later use an error. Roblox's takes the instance and all below it out of the tree for
	-- good and drops its connections, but it can still be read and written.
	function METHODS:Destroy()
		if destroyed[self] then
			return
		end
		fire(self, "Destroying")
		destroyed[self] = true
		signals[self] = nil
		self[REAL].Parent = nil
		for _, child in self:GetChildren() do
			child:Destroy()
		end
	end
	function METHODS:ClearAllChildren()
		for _, child in self:GetChildren() do
			child:Destroy()
		end
	end
	function METHODS:Clone()
		local copy = wrap(self[REAL]:Clone())
		extra[copy] = extra[self] and table.clone(extra[self])
		return copy
	end

	-- A model pivots on its primary part, else on its WorldPivot.
	function METHODS:GetPivot()
		local primary = self.PrimaryPart
		return if primary then primary.CFrame else self.WorldPivot or lune.CFrame.new()
	end
	function METHODS:PivotTo(to)
		local move = to * self:GetPivot():Inverse()
		for _, descendant in self[REAL]:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CFrame = move * descendant.CFrame
			end
		end
		self.WorldPivot = to
	end
	function METHODS:GetBoundingBox()
		local part = self:FindFirstChildWhichIsA("BasePart")
		return part.CFrame, part.Size -- the only model measured is a loaded asset: one part
	end
	-- Scales the model about its pivot to `scale` times the size it was made at.
	function METHODS:ScaleTo(scale: number)
		local values = extra[self] or {}
		extra[self] = values
		local by = scale / (values.Scale or 1)
		values.Scale = scale
		local pivot = if self.PrimaryPart then self.PrimaryPart.CFrame else self.WorldPivot or lune.CFrame.new()
		for _, descendant in self[REAL]:GetDescendants() do
			if descendant:IsA("BasePart") then
				local at = pivot:Inverse() * descendant.CFrame
				descendant.CFrame = pivot * (at.Rotation + at.Position * by)
				descendant.Size *= by
			end
		end
	end

	-- Services ----------------------------------------------------------------------------------

	local game = wrap(lune.Instance.new("DataModel"))
	extra[game] = {}
	local Players = game:GetService("Players")
	local Workspace = game:GetService("Workspace")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	create("Terrain", "Terrain", Workspace)
	world.game, world.workspace, world.ReplicatedStorage = game, Workspace, ReplicatedStorage
	world.create = create

	game.JobId = "test-server"
	local closing: { () -> () } = {}
	function METHODS:BindToClose(f)
		table.insert(closing, f)
	end

	function METHODS:IsStudio(): boolean
		return world.studio
	end
	local ids = 0
	function METHODS:GenerateGUID(): string
		ids += 1
		return `guid-{ids}`
	end

	function METHODS:Clear()
		if world.drawing then
			table.clear(world.drawing.writes)
			table.clear(world.drawing.fills)
		end
	end
	function METHODS:SetMaterialColor(material: any, colour: any)
		if world.drawing then
			world.drawing.colours[material.Name] = colour
		end
	end
	function METHODS:FillBlock(cframe: any, size: any, material: any)
		if world.drawing then
			table.insert(world.drawing.fills, {
				cframe = cframe,
				size = size,
				material = material,
				after = #world.drawing.writes, -- a later write covers it
			})
		end
	end
	function METHODS:WriteVoxelChannels(region: any, resolution: number, channels: any)
		if world.drawing then
			table.insert(world.drawing.writes, { region = region, resolution = resolution, channels = channels })
		end
	end

	-- Every asset loads, as a one-part model, unless `drawing` doesn't know its size.
	function METHODS:LoadAsset(id: number)
		task.wait(0.1)
		local size = world.drawing and world.drawing.meshSize(id)
		assert(size or not world.drawing, `nobody knows how big asset {id} is`)
		local model = create("Model", "Asset")
		local mesh = create("MeshPart", "Mesh", model)
		mesh.MeshId = `rbxassetid://{id}`
		if size then
			mesh.Size = size
		end
		return model
	end
	function METHODS:CreateMeshPartAsync(id: string)
		task.wait(0.1)
		local mesh = create("MeshPart")
		mesh.MeshId = id
		return mesh
	end

	function METHODS:AddTag(instance: any, tag: string)
		instance[REAL]:AddTag(tag)
		if instance:IsDescendantOf(game) then
			fire(self, `added {tag}`, instance)
		end
	end
	function METHODS:GetTagged(tag: string)
		local tagged = {}
		for _, instance in Workspace[REAL]:GetDescendants() do
			if instance:HasTag(tag) then
				table.insert(tagged, wrap(instance))
			end
		end
		return tagged
	end
	function METHODS:GetInstanceAddedSignal(tag: string)
		return signal(self, `added {tag}`)
	end

	function METHODS:GetDataStore()
		local dataStore = {}
		function dataStore:UpdateAsync(key: string, change)
			task.wait(0.2)
			-- Roblox doesn't let the callback yield.
			local thread = coroutine.create(change)
			local ok, new = coroutine.resume(thread, saved(world.store[key]))
			assert(ok, new)
			assert(coroutine.status(thread) == "dead", "an UpdateAsync callback yielded")
			if new ~= nil then
				if world.savesDropped > 0 then
					world.savesDropped -= 1
					error("the save didn't land")
				end
				world.store[key] = saved(new)
				if world.savesUnheard > 0 then
					world.savesUnheard -= 1
					error("the save landed, but its answer was lost")
				end
			end
			return new
		end
		return dataStore
	end

	function METHODS:UserOwnsGamePassAsync(userId: number, passId: number): boolean
		world.passAsks[userId] = (world.passAsks[userId] or 0) + 1
		task.wait(0.2)
		assert(not world.passesDown, "the pass service is down")
		return (world.passes[userId] or {})[passId] == true
	end

	-- Players and characters --------------------------------------------------------------------

	-- An R15 rig's shape as far as the server and the specs read it: a root, a head, a torso and a thigh to colour, and
	-- a Humanoid with its hips off the ground.
	local function rig(scale: number): any
		local model = create("Model", "Rig")
		local root = create("Part", "HumanoidRootPart", model)
		root.Size = lune.Vector3.new(2, 2, 1) * scale
		create("Part", "Head", model)
		create("Part", "UpperTorso", model)
		create("Part", "LeftUpperLeg", model)
		local humanoid = create("Humanoid", "Humanoid", model)
		humanoid.HipHeight = 2 * scale
		humanoid.Health = 100
		model.PrimaryPart = root
		return model
	end
	function METHODS:CreateHumanoidModelFromDescription(description)
		task.wait(0.1)
		return rig(description.HeightScale)
	end
	function METHODS:LoadAnimation()
		local track = { IsPlaying = false, Looped = false, Priority = lune.Enum.AnimationPriority.Core }
		function track:Play()
			self.IsPlaying = true
		end
		function track:Stop()
			self.IsPlaying = false
		end
		return setmetatable(track, {
			__index = function(_, key)
				error(`no {key} in an AnimationTrack here`)
			end,
			__newindex = function(_, key)
				error(`no {key} in an AnimationTrack here`)
			end,
		})
	end

	-- A Sound's.
	function METHODS:Play()
		local at = self.Parent.Name
		world.played[at] = (world.played[at] or 0) + 1
		world.playing[at] = true
	end
	function METHODS:Stop()
		world.playing[self.Parent.Name] = false
	end

	function METHODS:GetPlayers()
		return Players:GetChildren()
	end
	function METHODS:GetPlayerByUserId(userId: number)
		for _, player in Players:GetChildren() do
			if player.UserId == userId then
				return player
			end
		end
		return nil
	end
	function METHODS:RequestStreamAroundAsync() end
	function METHODS:Kick(why: string)
		world.kicked[self] = why
	end
	function METHODS:Emit() end
	function METHODS:FireClient(player, text: string, velocity: any)
		if player == world.localPlayer then
			fire(self, "OnClientEvent", text, velocity)
		end
		if self.Name == "TestPanel" then
			return
		end
		if self.Name == "BlobLaunch" then
			table.insert(world.launched, { player = player, action = text, velocity = velocity })
			return
		end
		assert(self.Name == "Notify", `nothing listens to {self} here`)
		world.told[player] = world.told[player] or {}
		table.insert(world.told[player], text)
	end

	function METHODS:FireServer(...)
		table.insert(world.sent, { self.Name, ... })
		fire(self, "OnServerEvent", world.localPlayer, ...)
	end
	function METHODS:PromptGamePassPurchase(_, passId: number)
		table.insert(world.prompted, passId)
	end
	function METHODS:PromptProductPurchase(_, productId: number)
		table.insert(world.prompted, productId)
	end
	function METHODS:GetProductInfo()
		return { PriceInRobux = 99 }
	end

	-- How many handlers listen to `owner`'s signal `name`.
	function world.listening(owner: any, name: string): number
		local found = signals[owner] and signals[owner][name]
		return if found then #found.handlers else 0
	end
	-- A tap or click on a button, and a mouse moving on to a gui.
	function world.tap(button: any)
		fire(button, "Activated")
	end
	function world.hover(gui: any)
		fire(gui, "MouseEnter")
	end
	function world.resize(width: number, height: number)
		local screen = lune.Vector2.new(width, height)
		for _, gui in world.localPlayer.PlayerGui:GetChildren() do
			gui.AbsoluteSize = screen
		end
		world.screen = screen
	end

	-- A player joins and their character spawns.
	function world.join(name: string, userId: number): any
		local player = create("Player", name)
		player.DisplayName = name
		player.UserId = userId
		player.Parent = Players
		fire(Players, "PlayerAdded", player)
		local character = rig(1)
		character.Name = name
		character.Parent = Workspace
		player.Character = character
		fire(player, "CharacterAdded", character)
		return player
	end
	function world.leave(player: any)
		fire(Players, "PlayerRemoving", player)
		player.Character:Destroy()
		player.Parent = nil
	end

	-- The player walks up to the prompt and holds it as long as it asks.
	function world.press(player: any, prompt: any)
		assert(prompt.Enabled, `{player}'s prompt "{prompt.ActionText}" is off`)
		player.Character:PivotTo(prompt.Parent.CFrame)
		fire(prompt, "Triggered", player)
	end
	-- A game pass prompt closes on the player's screen, or their client says one did.
	function world.passPrompt(player: any, passId: any, purchased: any)
		fire(game:GetService("MarketplaceService"), "PromptGamePassPurchaseFinished", player, passId, purchased)
	end
	-- What a player's client sends on a remote, and what its HUD sends.
	function world.send(remote: any, player: any, ...)
		fire(remote, "OnServerEvent", player, ...)
	end
	function world.ask(player: any, ...)
		world.send(ReplicatedStorage.Remotes.Buy, player, ...)
	end

	for name in METHODS do
		assert(CLASS[name], `which class has {name}?`)
	end

	-- The server's scripts ----------------------------------------------------------------------

	local loaded: { [any]: any } = {}
	local environment

	local function run(script: any): any
		local client = script.ClassName == "LocalScript" or script.Parent.ClassName == "LocalScript"
		local name = if script.Name == "Server"
			then "init.server"
			elseif script.ClassName == "LocalScript" then "init.client"
			else script.Name
		local globals = table.clone(environment)
		globals.script = script
		return luau.load((if client then clientSources else sources)[name], {
			debugName = `{if client then CLIENT else SERVER}/{name}.luau`,
			environment = globals,
			codegenEnabled = true,
		})()
	end

	-- Random numbers from the world's seed, so a run repeats.
	local Random = {}
	Random.__index = Random
	function Random.new(from: number?)
		seed = (seed * 16807) % 2147483647
		return setmetatable({ state = (from or seed) % 2147483646 + 1 }, Random)
	end
	function Random:NextNumber(low: number?, high: number?): number
		self.state = (self.state * 16807) % 2147483647
		local low, high = low or 0, high or 1
		return low + (high - low) * (self.state - 1) / 2147483646
	end
	function Random:NextInteger(low: number, high: number): number
		return math.min(low + math.floor(self:NextNumber() * (high - low + 1)), high)
	end

	environment = {
		game = game,
		workspace = Workspace,
		task = task,
		Random = Random,
		Instance = {
			new = function(className: string, parent: any)
				return create(className, nil, parent)
			end,
		},
		os = {
			clock = function(): number
				return world.now
			end,
			time = function(): number
				return 1_800_000_000 + math.floor(world.now)
			end,
		},
		print = function() end,
		warn = function(...)
			table.insert(world.warnings, table.concat({ ... }, " "))
		end,
		typeof = function(value: any): string
			return if type(value) == "table" and rawget(value, REAL) then "Instance" else typeof(value)
		end,
		require = function(script: any): any
			loaded[script] = loaded[script] or run(script)
			return loaded[script]
		end,
	}
	for name, value in lune do
		environment[name] = environment[name] or value
	end

	-- The tree default.project.json makes of src/shared and src/server.
	local sharedFolder = create("Folder", "Shared", ReplicatedStorage)
	for name, module in shared do
		loaded[create("ModuleScript", name, sharedFolder)] = swaps and swaps[name] or module
	end
	local server = create("Script", "Server", game:GetService("ServerScriptService"))
	for name in sources do
		if name ~= "init.server" then
			create("ModuleScript", name, server)
		end
	end

	-- One of the server's modules, as its other scripts have it.
	function world.module(name: string): any
		return environment.require(server[name])
	end

	function world.start()
		task.spawn(run, server)
		runDeferred()
	end

	-- Runs src/client as `player`'s, on a `width` by `height` screen under the top bar, played by touch. BlobClient,
	-- which only flies the player off the water blob, is left out.
	function world.client(player: any, width: number, height: number)
		assert(not world.localPlayer, "one client a world")
		world.localPlayer = player
		world.screen = lune.Vector2.new(width, height)
		Players.LocalPlayer = player
		create("Folder", "PlayerGui", player)
		game:GetService("UserInputService").PreferredInput = lune.Enum.PreferredInput.Touch
		local script = create("LocalScript", "Client")
		for name in clientSources do
			if name ~= "init.client" then
				local module = create("ModuleScript", name, script)
				if name == "BlobClient" then
					loaded[module] = { start = function() end }
				end
			end
		end
		task.spawn(run, script)
		runDeferred()
	end

	-- Moves the clock `dt` seconds on: one frame.
	function world.step(dt: number)
		world.now += dt
		fire(RunService, "RenderStepped", dt)
		fire(RunService, "Heartbeat", dt)
		local due = {}
		for i = #sleeping, 1, -1 do
			if sleeping[i].at <= world.now then
				table.insert(due, table.remove(sleeping, i))
			end
		end
		table.sort(due, function(a, b)
			return a.at < b.at
		end)
		for _, sleeper in due do
			resume(sleeper.thread, world.now - sleeper.since)
		end
		runDeferred()
	end

	-- The server shuts down: BindToClose runs to its end, an error, or the time Roblox gives it.
	function world.close(frame: number)
		local left, before, ends = #closing, #world.errors, world.now + CLOSE_SECONDS
		for _, f in closing do
			task.spawn(function()
				f()
				left -= 1
			end)
		end
		while left > 0 and #world.errors == before and world.now < ends do
			world.step(frame)
		end
		if left > 0 and #world.errors == before then
			table.insert(world.errors, `BindToClose was still running after {CLOSE_SECONDS} s`)
		end
	end

	return world
end

return Roblox
