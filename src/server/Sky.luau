--!strict
-- The sky and light by code, with Studio-verified presets for day (warm mountain afternoon matching the look-dev
-- overview), dusk (golden-hour campfire glow) and night (readable starlight over dark upper trails).
-- Lighting.Technology is Studio-only (not scriptable); the place holds it (see README). Idempotent: each effect is
-- found by name under Lighting and reused, never stacked.

local Lighting = game:GetService("Lighting")

export type Preset = "day" | "dusk" | "night"

type Look = {
	clockTime: number,
	latitude: number,
	brightness: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	shiftTop: Color3,
	atmosphere: {
		density: number,
		offset: number,
		color: Color3,
		decay: Color3,
		glare: number,
		haze: number,
	},
	grading: { brightness: number, contrast: number, saturation: number, tint: Color3 },
	bloom: { intensity: number, size: number, threshold: number },
	rays: { intensity: number, spread: number },
}

local Sky = {}

Sky.PRESETS = table.freeze({
	day = table.freeze({
		clockTime = 15.2,
		latitude = 38,
		brightness = 2.8,
		ambient = Color3.fromRGB(78, 84, 88),
		outdoorAmbient = Color3.fromRGB(130, 144, 152),
		shiftTop = Color3.fromRGB(255, 240, 214),
		atmosphere = table.freeze({
			density = 0.24,
			offset = 0.25,
			color = Color3.fromRGB(205, 222, 232),
			decay = Color3.fromRGB(110, 128, 148),
			glare = 0.2,
			haze = 1.0,
		}),
		grading = table.freeze({
			brightness = 0.02,
			contrast = 0.08,
			saturation = 0.12,
			tint = Color3.fromRGB(255, 250, 242),
		}),
		bloom = table.freeze({ intensity = 0.35, size = 20, threshold = 1.6 }),
		rays = table.freeze({ intensity = 0.06, spread = 0.6 }),
	}),
	dusk = table.freeze({
		clockTime = 17.25,
		latitude = 38,
		brightness = 2.0,
		ambient = Color3.fromRGB(68, 58, 70),
		outdoorAmbient = Color3.fromRGB(118, 98, 114),
		shiftTop = Color3.fromRGB(255, 186, 128),
		atmosphere = table.freeze({
			density = 0.28,
			offset = 0.2,
			color = Color3.fromRGB(238, 180, 140),
			decay = Color3.fromRGB(108, 82, 112),
			glare = 0.45,
			haze = 1.5,
		}),
		grading = table.freeze({
			brightness = 0.02,
			contrast = 0.09,
			saturation = 0.16,
			tint = Color3.fromRGB(255, 232, 208),
		}),
		bloom = table.freeze({ intensity = 0.55, size = 24, threshold = 1.25 }),
		rays = table.freeze({ intensity = 0.1, spread = 0.75 }),
	}),
	night = table.freeze({
		clockTime = 22.0,
		latitude = 38,
		brightness = 1.15,
		ambient = Color3.fromRGB(44, 52, 74),
		outdoorAmbient = Color3.fromRGB(64, 78, 108),
		shiftTop = Color3.fromRGB(165, 192, 232),
		atmosphere = table.freeze({
			density = 0.28,
			offset = 0.15,
			color = Color3.fromRGB(48, 64, 96),
			decay = Color3.fromRGB(22, 30, 52),
			glare = 0.0,
			haze = 1.0,
		}),
		grading = table.freeze({
			brightness = 0.0,
			contrast = 0.06,
			saturation = -0.02,
			tint = Color3.fromRGB(228, 236, 255),
		}),
		bloom = table.freeze({ intensity = 0.55, size = 24, threshold = 1.2 }),
		rays = table.freeze({ intensity = 0.0, spread = 0.5 }),
	}),
}) :: { [Preset]: Look }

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

function Sky.apply(preset: Preset?)
	local look = Sky.PRESETS[preset or "day"]
	assert(look ~= nil, `unknown sky preset {tostring(preset)}`)

	Lighting.ClockTime = look.clockTime
	Lighting.GeographicLatitude = look.latitude
	Lighting.Brightness = look.brightness
	Lighting.GlobalShadows = true
	Lighting.Ambient = look.ambient
	Lighting.OutdoorAmbient = look.outdoorAmbient
	Lighting.ColorShift_Top = look.shiftTop

	-- Roblox's default skybox textures; only the sun is made larger and warmer-looking.
	local sky = ensure("Sky", "Sky")
	sky.SunAngularSize = 16
	sky.CelestialBodiesShown = true

	local atmosphere = ensure("Atmosphere", "Atmosphere")
	atmosphere.Density = look.atmosphere.density
	atmosphere.Offset = look.atmosphere.offset
	atmosphere.Color = look.atmosphere.color
	atmosphere.Decay = look.atmosphere.decay
	atmosphere.Glare = look.atmosphere.glare
	atmosphere.Haze = look.atmosphere.haze

	local grading = ensure("ColorCorrectionEffect", "ColorCorrection")
	grading.Brightness = look.grading.brightness
	grading.Contrast = look.grading.contrast
	grading.Saturation = look.grading.saturation
	grading.TintColor = look.grading.tint

	local bloom = ensure("BloomEffect", "Bloom")
	bloom.Intensity = look.bloom.intensity
	bloom.Size = look.bloom.size
	bloom.Threshold = look.bloom.threshold

	local rays = ensure("SunRaysEffect", "SunRays")
	rays.Intensity = look.rays.intensity
	rays.Spread = look.rays.spread
end

return Sky
