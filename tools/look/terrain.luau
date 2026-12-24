--!nocheck
-- Turns what the server wrote to the terrain (tests/roblox.luau's `drawing`) into one ground height and one water
-- height a column. The engine's rule, measured in Studio (TerrainBuilder): ground stands half a voxel above what its
-- occupancy fills to, water where it fills to. Not --!strict: it reads the stand-ins' records and Lune's datatypes.

local lune = require("@lune/roblox")

local Terrain = {}

local SAMPLES = 4 -- points a side in a voxel, to tell how much of it a cut takes

-- The share of the voxel centred on `at` (in the cut's own frame, its axes `x`, `y`, `z`) inside the cut's half size.
local function taken(at: any, x: any, y: any, z: any, half: any): number
	local n = 0
	for a = 1, SAMPLES do
		for b = 1, SAMPLES do
			for c = 1, SAMPLES do
				local u, v, w = (a - 0.5) / SAMPLES - 0.5, (b - 0.5) / SAMPLES - 0.5, (c - 0.5) / SAMPLES - 0.5
				local p = at + x * u + y * v + z * w
				if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
					n += 1
				end
			end
		end
	end
	return n / SAMPLES ^ 3
end

-- The columns, by (i - 1) * nz + k along x then z: ground, water (false: none), the top's material and whether a cut
-- took any of it. A hollow under standing ground has no one height, so it is an error, not a wrong picture.
function Terrain.columns(drawing: any): any
	local voxel = drawing.writes[1].resolution
	local low, high = nil, nil
	for _, write in drawing.writes do
		local half = write.region.Size / 2
		local a, b = write.region.CFrame.Position - half, write.region.CFrame.Position + half
		low = if low then low:Min(a) else a
		high = if high then high:Max(b) else b
	end
	local nx, ny, nz = (high.X - low.X) // voxel, (high.Y - low.Y) // voxel, (high.Z - low.Z) // voxel
	local solid, liquid, material = {}, {}, {}
	local cut = table.create(nx * nz, false)
	local function lay(write: any)
		local corner = (write.region.CFrame.Position - write.region.Size / 2 - low) / voxel
		local i0, j0, k0 = math.round(corner.X), math.round(corner.Y), math.round(corner.Z)
		for i, sheet in write.channels.SolidOccupancy do
			for j, row in sheet do
				local wet, kinds = write.channels.LiquidOccupancy[i][j], write.channels.SolidMaterial[i][j]
				for k, filled in row do
					local at = ((i0 + i - 1) * nz + k0 + k - 1) * ny + j0 + j
					cut[((i0 + i - 1) * nz + k0 + k - 1) + 1] = false
					solid[at], liquid[at], material[at] = filled, wet[k], kinds[k]
				end
			end
		end
	end
	local function dig(fill: any)
		assert(fill.material.Name == "Air", `the ground is filled with {fill.material.Name}: only cuts are drawn`)
		local inverse, half = fill.cframe:Inverse(), fill.size / 2
		local reach = fill.size.Magnitude / 2 + voxel
		local at = (fill.cframe.Position - low) / voxel
		local x = inverse.Rotation * lune.Vector3.new(voxel, 0, 0)
		local y = inverse.Rotation * lune.Vector3.new(0, voxel, 0)
		local z = inverse.Rotation * lune.Vector3.new(0, 0, voxel)
		local far = math.ceil(reach / voxel)
		for i = math.max(0, at.X // 1 - far), math.min(nx - 1, at.X // 1 + far) do
			for k = math.max(0, at.Z // 1 - far), math.min(nz - 1, at.Z // 1 + far) do
				for j = math.max(1, at.Y // 1 - far), math.min(ny, at.Y // 1 + far) do
					local v = (i * nz + k) * ny + j
					if (solid[v] or 0) > 0 then
						local centre = low + lune.Vector3.new(i + 0.5, j - 0.5, k + 0.5) * voxel
						local left = 1 - taken(inverse * centre, x, y, z, half)
						if left < solid[v] then
							solid[v] = left
							cut[i * nz + k + 1] = true
						end
					end
				end
			end
		end
	end
	-- In the order the server made them: the ground it puts back covers an old cut.
	for n, write in drawing.writes do
		lay(write)
		for _, fill in drawing.fills do
			if fill.after == n then
				dig(fill)
			end
		end
	end

	local out = { x0 = low.X, z0 = low.Z, nx = nx, nz = nz, voxel = voxel, ground = {}, water = {}, cut = cut }
	out.materials = {}
	for c = 1, nx * nz do
		local top, open, surface = 0, false, false
		for j = 1, ny do
			local v = (c - 1) * ny + j
			local filled = solid[v] or 0
			if filled > 0 then
				assert(not open, `a hollow under standing ground in column {c}: a height can't show it`)
				top = j
			else
				open = true
			end
			if (liquid[v] or 0) > 0 then
				surface = low.Y + (j - 1 + math.min(1, filled + liquid[v])) * voxel
			end
		end
		assert(top > 0, `column {c} has no ground left`)
		local v = (c - 1) * ny + top
		out.ground[c] = low.Y + (top - 1 + solid[v]) * voxel + voxel / 2
		out.water[c] = surface
		out.materials[c] = material[v].Name
	end
	return out
end

return Terrain
