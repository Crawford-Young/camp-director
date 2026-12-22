--!strict
-- One motion per water toy (camp-director#9): each high dive board and the low dive jump, the blob throws its rider,
-- the slide runs its chute. A motion is the rider's feet over time, from the toy's launch point to deep water at the
-- matching Waterfront entry. Getting from the waiting deck up to the launch point is not part of it. Pure.

local Heightmap = require("./Heightmap")
local Waterfront = require("./Waterfront")

export type Config = {
	gravity: number, -- studs per second squared, well under Roblox's 196 so a jump reads from across the lake
	diveRise: number, -- studs a diver's feet go up off the board
	blobRise: number, -- studs the blob throws its rider up
	slideSpeed: number, -- studs per second along the chute
	dip: number, -- studs under the surface the feet end
	minDepth: number, -- least water column at every entry
}

type Point3 = Waterfront.Point3

export type Motion = {
	name: string, -- its Waterfront.ENTRIES row
	site: string,
	kind: "dive" | "blob" | "slide",
	from: Point3,
}

local ToyMotion = {}

ToyMotion.DEFAULT = table.freeze({
	gravity = 60,
	diveRise = 3,
	blobRise = 14,
	slideSpeed = 30,
	dip = 2,
	minDepth = 8,
}) :: Config

local function motion(name: string, site: string, kind: "dive" | "blob" | "slide", from: Point3): Motion
	return table.freeze({ name = name, site = site, kind = kind, from = table.freeze(from) })
end

local low: Motion, blob: Motion
local high: { Motion } = {}
-- Launch points come off the parts: boards reach out in +x, and the blob's south end is its -z one.
for _, q in Waterfront.PARTS do
	local top = q.cy + q.sy / 2
	local outer = { x = q.cx + q.sx / 2, y = top, z = q.cz }
	if q.name == "LowDive" then
		low = motion("low dive", q.site, "dive", outer)
	elseif q.name == "Board" then
		-- PARTS lists the boards lowest first, the order of their entries.
		table.insert(high, motion(`high dive {#high + 1}`, q.site, "dive", outer))
	elseif q.name == "Blob" then
		blob = motion("blob launch", q.site, "blob", { x = q.cx, y = top, z = q.cz - q.sz / 2 })
	end
end

local chute = Waterfront.CHUTE.points
local slide = motion("slide exit", "waterslide", "slide", table.clone(chute[1]))

ToyMotion.BY_SITE = table.freeze({
	waterfront_dock = table.freeze({ low }),
	high_dive = table.freeze(high),
	water_blob = table.freeze({ blob }),
	waterslide = table.freeze({ slide }),
}) :: { [string]: { Motion } }

local function target(config: Config, m: Motion): Point3
	for _, e in Waterfront.ENTRIES do
		if e.name == m.name then
			return { x = e.x, y = Heightmap.LAKE_WATER_Y - config.dip, z = e.z }
		end
	end
	error(`no entry {m.name}`)
end

local function length(a: Point3, b: Point3): number
	return math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (b.z - a.z) ^ 2)
end

local function lerp(a: Point3, b: Point3, u: number): Point3
	return { x = a.x + (b.x - a.x) * u, y = a.y + (b.y - a.y) * u, z = a.z + (b.z - a.z) * u }
end

local function chuteTime(config: Config): number
	local total = 0
	for i = 2, #chute do
		total += length(chute[i - 1], chute[i])
	end
	return total / config.slideSpeed
end

-- The jump from `a` to `b` going `rise` over `a` first: the seconds up and the seconds down.
local function airtime(config: Config, a: Point3, b: Point3, rise: number): (number, number)
	return math.sqrt(2 * rise / config.gravity), math.sqrt(2 * (a.y + rise - b.y) / config.gravity)
end

-- The jump's start and rise: off the toy, or for the slide a plain drop off the chute's end.
local function jump(config: Config, m: Motion): (Point3, number)
	if m.kind == "slide" then
		return chute[#chute], 0
	end
	return m.from, if m.kind == "blob" then config.blobRise else config.diveRise
end

function ToyMotion.duration(config: Config, m: Motion): number
	local from, rise = jump(config, m)
	local up, down = airtime(config, from, target(config, m), rise)
	return up + down + (if m.kind == "slide" then chuteTime(config) else 0)
end

-- Where the rider's feet are `t` seconds in; `t` is held to the motion's duration.
function ToyMotion.position(config: Config, m: Motion, t: number): Point3
	t = math.clamp(t, 0, ToyMotion.duration(config, m))
	if m.kind == "slide" then
		local run = t * config.slideSpeed
		for i = 2, #chute do
			local len = length(chute[i - 1], chute[i])
			if run < len then
				return lerp(chute[i - 1], chute[i], run / len)
			end
			run -= len
		end
		t = run / config.slideSpeed
	end
	local from, rise = jump(config, m)
	local to = target(config, m)
	local up, down = airtime(config, from, to, rise)
	local p = lerp(from, to, t / (up + down))
	return { x = p.x, y = from.y + rise - config.gravity / 2 * (t - up) ^ 2, z = p.z }
end

return table.freeze(ToyMotion)
