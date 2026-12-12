--!strict
-- Stands Shared.Furniture's pieces in a building: each first as its boxes (Furniture.boxes), solid wood, swapped for
-- its WorldArt.FURNITURE mesh once that has loaded; and a Seat on every spot, taken by its prompt (never by walking
-- into it, so crossing a full hall seats nobody by accident). The meshes load through Art (once per server) in their
-- own thread so no world build or purchase waits; a failed load warns once and its pieces stay boxes. A piece
-- whose building was cleared before its mesh arrived is left alone.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Furniture = require(Shared:WaitForChild("Furniture") :: ModuleScript)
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

-- An invisible Seat whose top is the spot's height, facing the spot's way, with the prompt that sits a player on it.
local function seat(parent: Instance, s: Furniture.Spot, origin: CFrame)
	local part = Instance.new("Seat")
	part.Name = s.name
	part.Anchored = true
	part.CanCollide = false
	part.Transparency = 1
	part.CanTouch = false
	part.Size = SEAT_SIZE
	local at = Vector3.new(s.x, s.y - SEAT_SIZE.Y / 2, s.z)
	part.CFrame = origin * CFrame.lookAt(at, at + Vector3.new(s.faceX, 0, s.faceZ))
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if s.name == "Seat" then "Sit" else "Lie down"
	prompt.ObjectText = if s.name == "Seat" then "" else `{s.name} bunk`
	prompt.MaxActivationDistance = PROMPT_REACH
	prompt.RequiresLineOfSight = false
	prompt.Triggered:Connect(function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and not part.Occupant then
			part:Sit(humanoid)
		end
	end)
	prompt.Parent = part
	part.Parent = parent
end

-- Stands `pieces` (in `origin`'s frame, origin on the floor) in `parent` as boxes and seats now, and swaps in the
-- meshes from their own thread as they load.
function Furnishings.place(parent: Instance, origin: CFrame, pieces: { Furniture.Piece })
	local swaps: { { piece: Furniture.Piece, group: Model, id: number } } = {}
	for _, p in pieces do
		local group = Instance.new("Model")
		group.Name = p.name
		for _, b in Furniture.boxes(p) do
			box(group, b, origin)
		end
		group.Parent = parent
		for _, s in p.spots or {} do
			seat(parent, s, origin)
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
