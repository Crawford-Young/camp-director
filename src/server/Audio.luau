--!strict
-- Plays the camp's sounds (Shared.Sounds) from their places in the world: the bell by the mess hall door, one sound for
-- each activity site while campers are at it, and the splashes of the water toys' riders. Each is a single Sound, so
-- playing it again starts it over and never stacks. The server plays them and every client hears them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)
local Sounds = require(Shared:WaitForChild("Sounds") :: ModuleScript)

local CampBuilder = require(script.Parent:WaitForChild("CampBuilder") :: ModuleScript)

local LIFT = 5 -- studs over the ground or the lake a sound comes from

-- `nextIn`: seconds one camper has still to be there before a now-and-then sound plays again.
type Emitter = { sound: Sound, clip: Sounds.Clip, gap: number?, playing: boolean, nextIn: number }

local Audio = {}

-- Persistent, so a client far from a sound's place still has it: the bell carries past what streams in.
local model = Instance.new("Model")
model.Name = "Sounds"
model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
model.Parent = workspace

local function place(name: string, at: Sites.Point, clip: Sounds.Clip): Sound
	local anchor = CampBuilder.part({
		size = Vector3.new(1, 1, 1),
		cframe = CFrame.new(at.x, math.max(Heightmap.height(at.x, at.z), Heightmap.LAKE_WATER_Y) + LIFT, at.z),
		color = Color3.new(1, 1, 1),
		collide = false,
		transparency = 1,
		name = name,
	}, model)
	anchor.CanTouch = false
	anchor.CanQuery = false
	local sound = Instance.new("Sound")
	sound.Name = "Sound"
	sound.SoundId = clip.id
	sound.Volume = clip.volume
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = clip.near
	sound.RollOffMaxDistance = clip.far
	sound.Parent = anchor
	return sound
end

local bell = place("Bell", Sounds.bellAt(), Sounds.BELL)
bell.PlaybackSpeed = Sounds.BELL_SPEED

local emitters: { [string]: Emitter } = {}
for id, activity in Sounds.ACTIVITIES do
	local sound = place(id, Sites.ACTIVITIES[id], activity.clip)
	sound.Looped = activity.gap == nil
	emitters[id] = { sound = sound, clip = activity.clip, gap = activity.gap, playing = false, nextIn = 0 }
end

local random = Random.new()
local splashes: { [string]: Sound } = {}
for _, site in Sites.all() do
	if Sounds.splashes(site.id) then
		splashes[site.id] = place(`{site.id} splash`, site, Sounds.SPLASH)
	end
end

-- Rings the bell.
function Audio.bell()
	bell:Play()
end

-- A rider lands in the water at `site`.
function Audio.splash(site: string)
	splashes[site]:Play()
end

-- Moves the activity sounds on `dt` seconds with `here` campers at each activity (none where it has no entry). Nothing
-- is heard where nobody is.
function Audio.step(here: { [string]: number }, dt: number)
	for id, e in emitters do
		local count = here[id] or 0
		if count == 0 then
			if e.playing then
				e.sound:Stop()
				e.playing = false
			end
			continue
		end
		e.sound.Volume = e.clip.volume * Sounds.loudness(count)
		if e.gap then
			e.nextIn -= dt * Sounds.pace(count)
			if e.nextIn <= 0 then
				e.sound:Play()
				e.nextIn = Sounds.wait(e.gap, random:NextNumber())
			end
		elseif not e.playing then
			e.sound:Play()
		end
		e.playing = true
	end
end

return Audio
