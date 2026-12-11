--!strict
-- The camp's edge: the layout dataset's boundary_fence (valley_sites.json). The county road beyond z = 224 and the
-- entrance arch at its gap are outside it.

local Sites = require("./Sites")

local Boundary = {}

-- Open polygon (the dataset's duplicated closing point dropped; the closing edge is implicit).
Boundary.POLYGON = table.freeze({
	table.freeze({ x = -218, z = 175 }),
	table.freeze({ x = -218, z = -185 }),
	table.freeze({ x = -145, z = -278 }),
	table.freeze({ x = 0, z = -312 }),
	table.freeze({ x = 145, z = -288 }),
	table.freeze({ x = 202, z = -210 }),
	table.freeze({ x = 202, z = 145 }),
	table.freeze({ x = 140, z = 212 }),
	table.freeze({ x = 38, z = 224 }),
	table.freeze({ x = 16, z = 224 }),
	table.freeze({ x = -16, z = 224 }),
	table.freeze({ x = -42, z = 220 }),
	table.freeze({ x = -145, z = 200 }),
}) :: { Sites.Point }

-- Even-odd point in polygon.
function Boundary.inside(x: number, z: number): boolean
	local poly = Boundary.POLYGON
	local inside = false
	local j = #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a.z > z) ~= (b.z > z) and x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x then
			inside = not inside
		end
		j = i
	end
	return inside
end

return table.freeze(Boundary)
