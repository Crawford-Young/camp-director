--!strict
-- The sky and light by code: golden late afternoon over a hazy mountain bowl, warm colour grading.
-- Lighting.Technology is Studio-only (not scriptable); the place holds it (see README). Idempotent:
-- each effect is found by name under Lighting and reused, never stacked.

local Lighting = game:GetService("Lighting")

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

function Sky.apply()
	Lighting.ClockTime = 16.8
	Lighting.GeographicLatitude = 35
	Lighting.Brightness = 2.4
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(72, 64, 60)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 136, 122)
	Lighting.ColorShift_Top = Color3.fromRGB(255, 222, 186)

	-- Roblox's default skybox textures; only the sun is made larger and warmer-looking.
	local sky = ensure("Sky", "Sky")
	sky.SunAngularSize = 16
	sky.CelestialBodiesShown = true

	local atmosphere = ensure("Atmosphere", "Atmosphere")
	atmosphere.Density = 0.3
	atmosphere.Offset = 0.2
	atmosphere.Color = Color3.fromRGB(214, 192, 170)
	atmosphere.Decay = Color3.fromRGB(118, 110, 128)
	atmosphere.Glare = 0.35
	atmosphere.Haze = 1.8

	local grading = ensure("ColorCorrectionEffect", "ColorCorrection")
	grading.Brightness = 0.03
	grading.Contrast = 0.1
	grading.Saturation = 0.18
	grading.TintColor = Color3.fromRGB(255, 240, 222)

	local bloom = ensure("BloomEffect", "Bloom")
	bloom.Intensity = 0.5
	bloom.Size = 24
	bloom.Threshold = 1.4

	local rays = ensure("SunRaysEffect", "SunRays")
	rays.Intensity = 0.08
	rays.Spread = 0.7
end

return Sky
