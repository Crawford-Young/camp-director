--!strict
-- A player's one pair of legs: which way they go, how far they get, and what is in reach. Pure.

local Heightmap = require("../../src/shared/Heightmap")
local Routes = require("../../src/shared/Routes")
local Scale = require("../../src/shared/Scale")
local Spots = require("../../src/shared/Spots")
local Treads = require("../../src/shared/Treads")

export type Point = { x: number, z: number }

local CHEST = 3 -- a character's root part over the floor it stands on
local SLOPE_STEP = 2 -- studs between the heights a slope is read from

local Legs = {}
Legs.__index = Legs

-- What they stand on: a site's raised floor, the stairs or the bridge, else the ground (as CampService's startFight).
function Legs.floor(x: number, z: number): number
	local site = Spots.siteAt(x, z)
	local floor = if site then Spots.floor(site, x, z) else Treads.height(x, z)
	return floor or Heightmap.height(x, z)
end

-- Whether the stud around (x, z) is dry (or bridged) and off every raised floor, kept because walks cross the same ones.
-- A building's floor counts whether it stands or not: its lot is walked round too, where a real player could cross it.
local open: { [number]: boolean } = {}
local function isOpen(x: number, z: number): boolean
	x, z = math.round(x), math.round(z)
	local key = x * 65536 + z
	if open[key] == nil then
		open[key] = (Heightmap.water(x, z) == nil or Treads.height(x, z) ~= nil) and Spots.siteAt(x, z) == nil
	end
	return open[key]
end

-- Whether the straight line can be walked: open all the way (as Spots.openHop), and no steeper than Scale.WALK_GRADE_MAX
-- off the stairs and the bridge. `banks`: any slope will do, as Roblox lets a character climb up to 89 degrees.
function Legs.clear(ax: number, az: number, bx: number, bz: number, banks: boolean?): boolean
	if Treads.overSide(ax, az, bx, bz) then
		return false
	end
	local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
	local studs = math.max(1, math.ceil(length))
	for k = 0, studs do
		if not isOpen(ax + (bx - ax) * k / studs, az + (bz - az) * k / studs) then
			return false
		end
	end
	if banks then
		return true
	end
	local steps = math.max(1, math.ceil(length / SLOPE_STEP))
	local last: number? = nil -- the ground a step back; nil on a tread
	for k = 0, steps do
		local x, z = ax + (bx - ax) * k / steps, az + (bz - az) * k / steps
		local ground = if Treads.height(x, z) then nil else Heightmap.drawn(x, z)
		if ground and last and math.abs(ground - last) > Scale.WALK_GRADE_MAX * length / steps + 1e-9 then
			return false
		end
		last = ground
	end
	return true
end

-- The way from a to b: straight when that is clear. Else along the campers' trail, but from each of its points straight
-- to the furthest one in the clear, as someone who sees the place and cuts the corners. `walk`: "trails" keeps to the
-- trail, "banks" goes straight up any slope.
function Legs.route(ax: number, az: number, bx: number, bz: number, walk: string?): { Point }
	local trail = Routes.path(ax, az, bx, bz)
	if walk == "trails" then
		return trail
	end
	local route, at = { trail[1] }, 1
	while at < #trail do
		local to = #trail
		while to > at + 1 and not Legs.clear(trail[at].x, trail[at].z, trail[to].x, trail[to].z, walk == "banks") do
			to -= 1
		end
		table.insert(route, trail[to])
		at = to
	end
	return route
end

-- `detour`: how many studs they walk for each one of the route.
function Legs.new(x: number, z: number, detour: number): any
	return setmetatable({
		x = x,
		z = z,
		detour = detour,
		walking = false,
		walked = 0, -- studs of route covered
		route = {} :: { Point },
		at = 1,
	}, Legs)
end

function Legs.height(self: any): number
	return Legs.floor(self.x, self.z) + CHEST
end

-- How far off a world position is.
function Legs.off(self: any, at: { X: number, Y: number, Z: number }): number
	return math.sqrt((at.X - self.x) ^ 2 + (at.Y - Legs.height(self)) ^ 2 + (at.Z - self.z) ^ 2)
end

function Legs.go(self: any, route: { Point })
	self.route, self.at, self.walking = route, 1, #route > 0
end

function Legs.stop(self: any)
	self.route, self.at, self.walking = {}, 1, false
end

-- Walks `distance` studs, or to the end of the route.
function Legs.step(self: any, distance: number)
	local left = distance / self.detour
	while self.walking and left > 0 do
		local to = self.route[self.at]
		local dx, dz = to.x - self.x, to.z - self.z
		local length = math.sqrt(dx * dx + dz * dz)
		if length <= left then
			self.x, self.z = to.x, to.z
			self.walked += length
			left -= length
			self.at += 1
			self.walking = self.at <= #self.route
		else
			self.x += dx / length * left
			self.z += dz / length * left
			self.walked += left
			left = 0
		end
	end
end

return table.freeze(Legs)
