--!strict
-- The cars on the road and drive (Shared.Cars): each a code-built body on an anchored root, moved along its lane
-- every frame. Nothing about them collides, so a car never shoves or traps anyone.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Cars = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Cars") :: ModuleScript)

local CampBuilder = require(script.Parent:WaitForChild("CampBuilder") :: ModuleScript)

local CarModels = {}

local PAINTS = {
	Color3.fromRGB(192, 57, 43),
	Color3.fromRGB(41, 98, 155),
	Color3.fromRGB(236, 236, 230),
	Color3.fromRGB(58, 125, 92),
	Color3.fromRGB(222, 170, 62),
	Color3.fromRGB(96, 104, 112),
}
local GLASS = Color3.fromRGB(52, 66, 78)
local TYRE = Color3.fromRGB(32, 32, 34)
local HEADLIGHT = Color3.fromRGB(255, 244, 210)
local TAIL_LIGHT = Color3.fromRGB(200, 40, 40)

local WHEEL, WHEEL_WIDTH = 2, 0.8
-- The body's underside and height; the root is the body, so its centre rides RIDE above the ground.
local UNDER, BODY = 0.9, 1.9
local RIDE = UNDER + BODY / 2

local models: { [number]: Model } = {}

local function build(id: number, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "Car"
	local root = CampBuilder.part({
		size = Vector3.new(Cars.WIDTH, BODY, Cars.LENGTH),
		cframe = CFrame.identity,
		color = PAINTS[id % #PAINTS + 1],
		collide = false,
		name = "Root",
	}, model)
	model.PrimaryPart = root
	-- At `at` from the root's centre; the car's front is -Z.
	local function piece(name: string, size: Vector3, at: CFrame, color: Color3, shape: Enum.PartType?)
		local p = CampBuilder.part({
			size = size,
			cframe = at,
			color = color,
			collide = false,
			shape = shape,
			name = name,
		}, model)
		p.Massless = true
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = p
		weld.Parent = p
		p.Anchored = false
	end
	local top = BODY / 2
	piece("Cabin", Vector3.new(Cars.WIDTH - 0.8, 1.7, 6.2), CFrame.new(0, top + 0.85, 0.9), GLASS)
	piece("Roof", Vector3.new(Cars.WIDTH - 0.7, 0.3, 5.6), CFrame.new(0, top + 1.85, 0.9), root.Color)
	for _, side in { -1, 1 } do
		for _, z in { -Cars.WHEELBASE / 2, Cars.WHEELBASE / 2 } do
			-- A cylinder's axis is its X, the car's width.
			local at = CFrame.new(side * (Cars.WIDTH / 2 - WHEEL_WIDTH / 2 + 0.05), WHEEL / 2 - RIDE, z)
			piece("Wheel", Vector3.new(WHEEL_WIDTH, WHEEL, WHEEL), at, TYRE, Enum.PartType.Cylinder)
		end
		local light = Vector3.new(1, 0.6, 0.1)
		piece("Headlight", light, CFrame.new(side * 2.1, 0.2, -Cars.LENGTH / 2 - 0.05), HEADLIGHT)
		piece("TailLight", light, CFrame.new(side * 2.1, 0.2, Cars.LENGTH / 2 + 0.05), TAIL_LIGHT)
	end
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			p.CanTouch = false
			p.CanQuery = false
		end
	end
	model.Parent = parent
	return model
end

-- Shows `cars` in `parent`: builds a new one, puts each where it is, and removes those that have gone.
function CarModels.show(cars: { Cars.Car }, parent: Instance)
	local here: { [number]: boolean } = {}
	for _, car in cars do
		here[car.id] = true
		local front, back = Cars.axles(car.lane, car.at)
		local a, b = CampBuilder.ground(back, RIDE), CampBuilder.ground(front, RIDE)
		local at = CFrame.lookAt((a + b) / 2, b)
		local model = models[car.id] or build(car.id, parent)
		models[car.id] = model
		local root = model.PrimaryPart :: BasePart
		-- A waiting car stands still: nothing to send the players.
		if root.CFrame ~= at then
			root.CFrame = at
		end
	end
	for id, model in models do
		if not here[id] then
			model:Destroy()
			models[id] = nil
		end
	end
end

return CarModels
