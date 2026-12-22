--!strict
-- Character rigs for campers and counselors: an R15 rig from a HumanoidDescription, its root anchored and moved by
-- CampService's walk stepper, playing the R15 walk while it walks. One template per body scale is built once and
-- cloned, then painted with the look's colours (Shared.Looks). If the rig can't be built, every body falls back to
-- an anchored block with a ball head (one warn), so the camp still runs.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Looks = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Looks") :: ModuleScript)

local CampBuilder = require(script.Parent:WaitForChild("CampBuilder") :: ModuleScript)

type Look = Looks.Look

local Rigs = {}

-- The stock R15 walk, looped while a rig walks; one Animation shared by every rig's Animator.
local walkAnimation = Instance.new("Animation")
walkAnimation.AnimationId = "rbxassetid://507777826"

-- A fallback block body is sized like this at a counselor's scale (0.95), in proportion at a camper's.
local BLOCK_SIZE = Vector3.new(1.8, 3, 1.4)
local BLOCK_HEAD = 1.4
local BLOCK_SCALE = 0.95

-- Which colour of the look each body part wears: a T-shirt (sleeves), shorts, bare forearms and shins.
local PAINT: { [string]: "skin" | "shirt" | "shorts" } = {
	Head = "skin",
	UpperTorso = "shirt",
	LowerTorso = "shorts",
	LeftUpperArm = "shirt",
	RightUpperArm = "shirt",
	LeftLowerArm = "skin",
	RightLowerArm = "skin",
	LeftHand = "skin",
	RightHand = "skin",
	LeftUpperLeg = "shorts",
	RightUpperLeg = "shorts",
	LeftLowerLeg = "skin",
	RightLowerLeg = "skin",
	LeftFoot = "skin",
	RightFoot = "skin",
	-- The fallback block body.
	Root = "shirt",
}

-- By scale in hundredths: the rig every body of that scale is cloned from.
local templates: { [number]: Model } = {}
local rigsFailed = false
-- Each rig's loaded walk track (false: it has no Animator to load one), dropped with the rig.
local tracks: { [Model]: AnimationTrack | false } = setmetatable({}, { __mode = "k" }) :: any

local function rgb(colour: Looks.Rgb): Color3
	return Color3.fromRGB(colour[1], colour[2], colour[3])
end

-- Never collides, touches or blocks a raycast, and adds no mass to the anchored root it hangs from.
local function ghost(part: BasePart)
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
end

local function buildTemplate(scale: number): Model
	local description = Instance.new("HumanoidDescription")
	description.HeightScale = scale
	description.WidthScale = scale
	description.DepthScale = scale
	-- Kids' heads are big for their bodies.
	description.HeadScale = (1 + scale) / 2
	local rig = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	local root = rig:FindFirstChild("HumanoidRootPart")
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	assert(root and root:IsA("BasePart") and humanoid, "rig has no HumanoidRootPart or Humanoid")
	root.Anchored = true
	rig.PrimaryPart = root
	for _, part in rig:GetDescendants() do
		if part:IsA("BasePart") then
			ghost(part)
		end
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	-- Part colours come from the look (paint); a BodyColors would repaint them.
	local bodyColors = rig:FindFirstChildOfClass("BodyColors")
	if bodyColors then
		bodyColors:Destroy()
	end
	return rig
end

-- The cached rig for `scale`, built on first use; nil once building one has failed.
local function template(scale: number): Model?
	local key = math.round(scale * 100)
	local cached = templates[key]
	if cached or rigsFailed then
		return cached
	end
	local ok, result = pcall(buildTemplate, scale)
	if not ok then
		rigsFailed = true
		warn(`[Rigs] character rigs unavailable, campers and counselors fall back to blocks: {result}`)
		return nil
	end
	templates[key] = result
	return result
end

-- Builds the rig for `scale` now. Building one yields, so campers' are ready before any car lets one out.
function Rigs.prepare(scale: number)
	template(scale)
end

-- The fallback body: an anchored block with a welded ball head, sized by the look's scale.
local function blockBody(look: Look): Model
	local model = Instance.new("Model")
	local size = BLOCK_SIZE * (look.scale / BLOCK_SCALE)
	local headSize = BLOCK_HEAD * (look.scale / BLOCK_SCALE)
	local root = CampBuilder.part({ size = size, cframe = CFrame.new(), color = rgb(look.shirt), name = "Root" }, model)
	local head = CampBuilder.part({
		size = Vector3.new(headSize, headSize, headSize),
		cframe = CFrame.new(0, (size.Y + headSize) / 2, 0),
		color = rgb(look.skin),
		shape = Enum.PartType.Ball,
		name = "Head",
	}, model)
	head.Anchored = false
	ghost(root)
	ghost(head)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	model.PrimaryPart = root
	return model
end

-- Paints the body's parts in the look's skin, shirt and shorts colours.
function Rigs.dress(model: Model, look: Look)
	for _, part in model:GetChildren() do
		local which = PAINT[part.Name]
		if which and part:IsA("BasePart") then
			part.Color = rgb(look[which])
		end
	end
end

-- A new body in `look`, its anchored root (PrimaryPart) at the origin, unparented.
function Rigs.make(look: Look): Model
	local rig = template(look.scale)
	if not rig then
		return blockBody(look)
	end
	local model = rig:Clone()
	Rigs.dress(model, look)
	return model
end

-- The root's centre height above the ground the body stands on.
function Rigs.lift(model: Model): number
	local root = model.PrimaryPart :: BasePart
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return (if humanoid then humanoid.HipHeight else 0) + root.Size.Y / 2
end

-- Plays the looped walk while `on`, stops it (the standing pose) while not; the track loads on the first walk.
function Rigs.walking(model: Model, on: boolean)
	local track = tracks[model]
	if track == nil then
		if not on then
			return
		end
		track = false
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
			animator.Parent = humanoid
			local ok, loaded = pcall(animator.LoadAnimation, animator, walkAnimation)
			if ok then
				loaded.Looped = true
				loaded.Priority = Enum.AnimationPriority.Movement
				track = loaded
			end
		end
		tracks[model] = track
	end
	if not track then
		return
	end
	if on and not track.IsPlaying then
		track:Play()
	elseif not on and track.IsPlaying then
		track:Stop()
	end
end

return Rigs
