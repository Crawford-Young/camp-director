--!strict
-- Stands Shared.Furniture's pieces in a building: each first as its boxes (Furniture.boxes), solid wood, swapped for
-- its WorldArt.FURNITURE mesh once that has loaded; and a spot on every seat and mattress, taken by its prompt (never by
-- walking into it, so crossing a full hall seats nobody by accident): sit at a table, lie flat in a bunk. The meshes
-- load through Art (once per server) in their own thread so no world build or purchase waits; a failed load warns once
-- and its pieces stay boxes. A piece whose building was cleared before its mesh arrived is left alone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Furniture = require(Shared:WaitForChild("Furniture") :: ModuleScript)
local Spots = require(Shared:WaitForChild("Spots") :: ModuleScript)
local WorldArt = require(Shared:WaitForChild("WorldArt") :: ModuleScript)

local Art = require(script.Parent:WaitForChild("Art") :: ModuleScript)

local Furnishings = {}

local WOOD = Color3.fromRGB(120, 81, 45)
local SEAT_SIZE = Vector3.new(2, 0.5, 2)
local PROMPT_REACH = 6 -- studs from a seat at which its sit prompt shows
-- The WorldArt.FURNITURE mesh for each piece name; other pieces stay boxes.
local MESHES: { [string]: string } = { PicnicTable = "picnicTable", BunkDouble = "bunk" }

-- A clone of `t` scaled so its long side is the piece's, turned a quarter if that fits the footprint better, its
-- bounding box's bottom on the floor at the piece's centre.
local function mesh(t: Art.Template, p: Furniture.Piece, origin: CFrame): Model
	local k = math.max(p.sx, p.sz) / math.max(t.size.X, t.size.Z)
	local straight = math.abs(p.sx - t.size.X * k) + math.abs(p.sz - t.size.Z * k)
	local turned = math.abs(p.sx - t.size.Z * k) + math.abs(p.sz - t.size.X * k)
	local clone = t.model:Clone()
	clone.Name = p.name
	if math.abs(k - 1) > 1e-3 then
		clone:ScaleTo(k)
	end
	clone:PivotTo(
		origin * CFrame.new(p.cx, 0, p.cz) * CFrame.Angles(0, if turned < straight then math.pi / 2 else 0, 0)
	)
	return clone
end

local function box(parent: Instance, b: Furniture.Piece, origin: CFrame)
	local part = Instance.new("Part")
	part.Name = b.name
	part.Anchored = true
	part.Size = Vector3.new(b.sx, b.sy, b.sz)
	part.CFrame = origin * CFrame.new(b.cx, b.sy / 2, b.cz)
	part.Color = WOOD
	part.Material = Enum.Material.Wood
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
end

-- Stands a player's character upright on the floor `out` studs from `part` along its local `way`.
local STAND_UP = 3.5 -- studs from a spot's surface up to a standing character's middle
local function standBeside(character: Model, part: BasePart, way: Vector3, drop: number)
	character:PivotTo(part.CFrame * CFrame.new(way) * CFrame.new(0, STAND_UP - drop, 0))
end

local function spotPart(className: string, s: Furniture.Spot, origin: CFrame): BasePart
	local part = Instance.new(className) :: BasePart
	part.Name = s.name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = SEAT_SIZE
	local at = Vector3.new(s.x, s.y - SEAT_SIZE.Y / 2, s.z)
	part.CFrame = origin * CFrame.lookAt(at, at + Vector3.new(s.faceX, 0, s.faceZ))
	return part
end

local function spotPrompt(part: BasePart, action: string, object: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	return prompt
end

-- An invisible Seat whose top is the spot's height, facing the spot's way, taken by its prompt. Whoever gets up is
-- stood in the aisle behind the seat, not on the bench.
local SEAT_BACK = 2.5
local function seat(parent: Instance, s: Furniture.Spot, origin: CFrame)
	local part = spotPart("Seat", s, origin) :: Seat
	local prompt = spotPrompt(part, "Sit", "")
	local sitter: Model? = nil
	prompt.Triggered:Connect(function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and not part.Occupant then
			part:Sit(humanoid)
		end
	end)
	part:GetPropertyChangedSignal("Occupant"):Connect(function()
		local occupant = part.Occupant
		prompt.Enabled = occupant == nil
		if occupant then
			sitter = occupant.Parent :: Model
			return
		end
		local left = sitter
		sitter = nil
		if left and left.Parent then
			task.defer(function()
				if left.Parent then
					standBeside(left, part, Vector3.new(0, 0, SEAT_BACK), s.y)
				end
			end)
		end
	end)
	part.Parent = parent
end

-- A bunk mattress: its prompt lays a player flat on it, head to the wall, and the same prompt gets them up again and
-- stands them where its camper would stand. (A Seat would sit them upright through the bunk above.)
local LIE_LIFT = 0.6 -- a lying character's middle above the mattress

-- Where a body lying flat on its back has its middle: `top` is the middle of the mattress's top, `head` the level unit
-- direction to the bunk's head. The body's up runs along the bunk.
function Furnishings.lying(top: Vector3, head: Vector3): CFrame
	local down = Vector3.new(0, -1, 0)
	return CFrame.fromMatrix(top + Vector3.new(0, LIE_LIFT, 0), head:Cross(down), head, down)
end

-- Every bunk standing now, by the middle of its mattress's top, and the tops campers sleep on. Those outlive the bunk,
-- so a cabin rebuilt around a sleeper comes up with that bunk still taken.
type Bed = { top: Vector3, take: (taken: boolean) -> (), free: (player: Player) -> () }
local beds: { Bed } = {}
local reserved: { Vector3 } = {}
local SAME_BED = 1 -- studs

-- Stands a player's character upright by the bunk whose mattress top is at `top`, on its standing spot (Spots.bunks):
-- in the room of a lodge with `sleeps` beds and clear floor at every higher level, so also while the bunk goes in a
-- rebuild.
local function standByBunk(character: Model, top: Vector3, sleeps: number)
	for _, bunk in Spots.bunks(Spots.siteAt(top.X, top.Z) or "", sleeps) do
		if (Vector3.new(bunk.x, bunk.y, bunk.z) - top).Magnitude < SAME_BED then
			local stand = bunk.stand
			character:PivotTo(CFrame.new(stand.x, stand.y :: number + STAND_UP, stand.z))
			return
		end
	end
end

-- Keeps the bunk at `top` for a camper (`on`), getting up any player in it and hiding its prompt, or gives it back.
function Furnishings.reserve(top: Vector3, on: boolean)
	for i = #reserved, 1, -1 do
		if (reserved[i] - top).Magnitude < SAME_BED then
			table.remove(reserved, i)
		end
	end
	if on then
		table.insert(reserved, top)
	end
	for _, b in beds do
		if (b.top - top).Magnitude < SAME_BED then
			b.take(on)
		end
	end
end

-- Frees a player to move if they are lying in a bunk, leaving them where they are.
function Furnishings.getUp(player: Player)
	for _, b in beds do
		b.free(player)
	end
end

-- A bunk of a room that sleeps `sleeps`.
local function bed(parent: Instance, s: Furniture.Spot, origin: CFrame, sleeps: number)
	local part = spotPart("Part", s, origin)
	local prompt = spotPrompt(part, "Lie down", `{s.name} bunk`)
	local top = (part.CFrame * CFrame.new(0, SEAT_SIZE.Y / 2, 0)).Position
	local sleeper: Player? = nil
	-- Up when they die or leave the game (leaving isn't dying).
	local gone: { RBXScriptConnection } = {}

	local function release(stand: boolean)
		local player = sleeper
		sleeper = nil
		prompt.ActionText = "Lie down"
		for _, connection in gone do
			connection:Disconnect()
		end
		table.clear(gone)
		local character = player and player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and root and humanoid then
			root.Anchored = false
			humanoid.PlatformStand = false
			if stand then
				standByBunk(character, top, sleeps)
			end
		end
	end

	prompt.Triggered:Connect(function(player)
		-- A press can still arrive just after a camper took the bunk.
		if not prompt.Enabled then
			return
		end
		if sleeper then
			if sleeper == player then
				release(true)
			end
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (character and root and humanoid) or humanoid.Health <= 0 or root.Anchored then
			return
		end
		sleeper = player
		prompt.ActionText = "Get up"
		humanoid.Sit = false
		humanoid.PlatformStand = true
		-- Head to the wall: away from the way the spot faces.
		root.CFrame = Furnishings.lying(top, -part.CFrame.LookVector)
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		table.insert(
			gone,
			humanoid.Died:Connect(function()
				release(false)
			end)
		)
		table.insert(
			gone,
			Players.PlayerRemoving:Connect(function(leaver: Player)
				if leaver == player then
					release(false)
				end
			end)
		)
	end)
	local entry: Bed = {
		top = top,
		take = function(taken)
			prompt.Enabled = not taken
			if taken and sleeper then
				release(true)
			end
		end,
		free = function(player)
			if sleeper == player then
				release(false)
			end
		end,
	}
	table.insert(beds, entry)
	for _, other in reserved do
		if (other - top).Magnitude < SAME_BED then
			prompt.Enabled = false
		end
	end
	part.Destroying:Connect(function()
		local i = table.find(beds, entry)
		if i then
			table.remove(beds, i)
		end
		if sleeper then
			release(true)
		end
	end)
	part.Parent = parent
end

-- Stands `pieces` (in `origin`'s frame, origin on the floor) in `parent` as boxes and seats now, and swaps in the
-- meshes from their own thread as they load.
function Furnishings.place(parent: Instance, origin: CFrame, pieces: { Furniture.Piece })
	local swaps: { { piece: Furniture.Piece, group: Model, id: number } } = {}
	local sleeps = 0
	for _, p in pieces do
		for _, s in p.spots or {} do
			sleeps += if s.name == "Seat" then 0 else 1
		end
	end
	for _, p in pieces do
		local group = Instance.new("Model")
		group.Name = p.name
		for _, b in Furniture.boxes(p) do
			box(group, b, origin)
		end
		group.Parent = parent
		for _, s in p.spots or {} do
			if s.name == "Seat" then
				seat(parent, s, origin)
			else
				bed(parent, s, origin, sleeps)
			end
		end
		local key = MESHES[p.name]
		if key then
			table.insert(swaps, { piece = p, group = group, id = WorldArt.FURNITURE[key] })
		end
	end
	if #swaps == 0 then
		return
	end
	task.spawn(function()
		for _, s in swaps do
			local t = Art.template(s.id)
			local home = s.group.Parent
			if t and home then
				mesh(t, s.piece, origin).Parent = home
				s.group:Destroy()
			end
		end
	end)
end

return Furnishings
