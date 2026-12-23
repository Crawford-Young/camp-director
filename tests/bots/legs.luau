--!strict
-- A player's one pair of legs: where they stand, and the route they are walking. Pure.

local Heightmap = require("../../src/shared/Heightmap")
local Spots = require("../../src/shared/Spots")
local Treads = require("../../src/shared/Treads")

export type Point = { x: number, z: number }

local Legs = {}
Legs.__index = Legs

-- What they stand on: a site's raised floor, the stairs or the bridge, else the ground (as CampService's startFight).
function Legs.floor(x: number, z: number): number
	local site = Spots.siteAt(x, z)
	local floor = if site then Spots.floor(site, x, z) else Treads.height(x, z)
	return floor or Heightmap.height(x, z)
end

function Legs.new(x: number, z: number): any
	return setmetatable({ x = x, z = z, walking = false, walked = 0, route = {} :: { Point }, at = 1 }, Legs)
end

function Legs.go(self: any, route: { Point })
	self.route, self.at, self.walking = route, 1, #route > 0
end

function Legs.stop(self: any)
	self.route, self.at, self.walking = {}, 1, false
end

-- Walks up to `distance` studs along the route.
function Legs.step(self: any, distance: number)
	while self.walking and distance > 0 do
		local to = self.route[self.at]
		local dx, dz = to.x - self.x, to.z - self.z
		local length = math.sqrt(dx * dx + dz * dz)
		if length <= distance then
			self.x, self.z = to.x, to.z
			self.walked += length
			distance -= length
			self.at += 1
			self.walking = self.at <= #self.route
		else
			self.x += dx / length * distance
			self.z += dz / length * distance
			self.walked += distance
			distance = 0
		end
	end
end

return table.freeze(Legs)
