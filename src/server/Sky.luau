--!strict
-- Puts Shared.Skies' light for an hour of the camp day on Lighting and its effects. Lighting.Technology is Studio-only
-- (not scriptable); the place holds it (see README). Each effect is found by name under Lighting and reused, never
-- stacked.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Skies = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Skies") :: ModuleScript)

local Sky = {}

-- The Lighting child with this name and class, created if missing.
local function ensure(className: string, name: string): any
	local existing = Lighting:FindFirstChild(name)
	if existing and existing:IsA(className) then
		return existing
	end
	local made = Instance.new(className :: any)
	made.Name = name
	made.Parent = Lighting
	return made
end

local function rgb(c: Skies.Rgb): Color3
	return Color3.fromRGB(math.round(c[1]), math.round(c[2]), math.round(c[3]))
end

-- What never changes with the hour.
function Sky.apply()
	Lighting.GeographicLatitude = 35
	Lighting.GlobalShadows = true

	-- Roblox's default skybox textures; only the sun is made larger and warmer-looking.
	local sky = ensure("Sky", "Sky")
	sky.SunAngularSize = 16
	sky.CelestialBodiesShown = true

	ensure("Atmosphere", "Atmosphere").Offset = 0.2

	local grading = ensure("ColorCorrectionEffect", "ColorCorrection")
	grading.Brightness = 0.03
	grading.Contrast = 0.1

	local bloom = ensure("BloomEffect", "Bloom")
	bloom.Intensity = 0.5
	bloom.Size = 24
	bloom.Threshold = 1.4

	ensure("SunRaysEffect", "SunRays").Spread = 0.7
end

-- The sun, the light and the air at clock hour `clock`, in [0, 24).
function Sky.set(clock: number)
	local look = Skies.at(clock)
	Lighting.ClockTime = clock
	Lighting.Brightness = look.brightness
	Lighting.Ambient = rgb(look.ambient)
	Lighting.OutdoorAmbient = rgb(look.outdoor)
	Lighting.ColorShift_Top = rgb(look.shift)

	local atmosphere = ensure("Atmosphere", "Atmosphere")
	atmosphere.Density = look.density
	atmosphere.Color = rgb(look.air)
	atmosphere.Decay = rgb(look.decay)
	atmosphere.Glare = look.glare
	atmosphere.Haze = look.haze

	local grading = ensure("ColorCorrectionEffect", "ColorCorrection")
	grading.Saturation = look.saturation
	grading.TintColor = rgb(look.tint)

	ensure("SunRaysEffect", "SunRays").Intensity = look.rays
end

return Sky
