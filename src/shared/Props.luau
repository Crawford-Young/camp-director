--!strict
-- Where each site's solid props stand: the logs, stumps, posts and nets a walker bumps into, as world-space boxes
-- turned by a yaw. CampBuilder stands the props here; Paths ends its trails at these sites' edges.

local Greybox = require("./Greybox")
local Scale = require("./Scale")
local Sites = require("./Sites")

-- Centre and footprint (sx across, sz along local Z), turned by yaw about the vertical.
export type Prop = { site: string, name: string, x: number, z: number, sx: number, sz: number, yaw: number }

local Props = {}

-- The half sizes along world X and Z of a prop's footprint once turned by its yaw.
function Props.halves(p: Prop): (number, number)
	local c, s = math.abs(math.cos(p.yaw)), math.abs(math.sin(p.yaw))
	return (p.sx * c + p.sz * s) / 2, (p.sx * s + p.sz * c) / 2
end

local function prop(
	list: { Prop },
	site: Sites.Site,
	name: string,
	x: number,
	z: number,
	sx: number,
	sz: number,
	yaw: number?
)
	table.insert(list, table.freeze({ site = site.id, name = name, x = x, z = z, sx = sx, sz = sz, yaw = yaw or 0 }))
end

local function pavilionPosts(list: { Prop }, site: Sites.Site, width: number, depth: number)
	for _, b in Greybox.pavilion(width, depth, Scale.BUILDINGS.pavilion.ceiling) do
		if string.sub(b.name, 1, 4) == "Post" then
			prop(list, site, "Post", site.x + b.cx, site.z + b.cz, b.sx, b.sz)
		end
	end
end

-- The campfire ring: a clear circle CLEAR across round the fire, then rows of straight log benches LOG_SEATS seats
-- long, each turned to the fire, a row aisle apart, in the four quadrants between walk-in gaps GAP wide along the
-- site's x and z axes; whole rows are added until Scale.CAPACITY.campfire sit.
local CLEAR, GAP, LOG_SEATS = 10, 6, 2

-- Whether a log at radius r (its centre) and yaw keeps every corner GAP / 2 off both axes in its own quadrant.
local function inQuadrant(r: number, yaw: number, length: number): boolean
	local c, s = math.cos(yaw), math.sin(yaw)
	local qx, qz = -math.sign(s), -math.sign(c)
	for _, u in { -1, 1 } do
		for _, v in { -1, 1 } do
			local lx, lz = u * length / 2, v * Scale.BENCH_DEPTH / 2
			local x, z = -r * s + lx * c + lz * s, -r * c - lx * s + lz * c
			if x * qx < GAP / 2 or z * qz < GAP / 2 then
				return false
			end
		end
	end
	return true
end

-- Log benches round a fire at the origin, centre radius and yaw each, until `people` sit.
function Props.campfireLogs(people: number): { { r: number, yaw: number, length: number } }
	local length = LOG_SEATS * Scale.SEAT_WIDTH
	local logs = {}
	local inner, seats = CLEAR / 2, 0
	while seats < people do
		local r = inner + Scale.BENCH_DEPTH / 2
		-- Neighbouring logs in a row meet at their inner corners.
		local pitch = 2 * math.atan(length / 2 / inner)
		for q = 0, 3 do
			local mid = math.pi / 4 + q * math.pi / 2
			for n = 40, 1, -1 do
				local fits = true
				for i = 0, n - 1 do
					fits = fits and inQuadrant(r, mid + (i - (n - 1) / 2) * pitch, length)
				end
				if fits then
					for i = 0, n - 1 do
						table.insert(logs, { r = r, yaw = mid + (i - (n - 1) / 2) * pitch, length = length })
						seats += LOG_SEATS
					end
					break
				end
			end
		end
		inner = math.sqrt((r + Scale.BENCH_DEPTH / 2) ^ 2 + (length / 2) ^ 2) + Scale.ROW_AISLE
	end
	return logs
end

local LAYOUT: { [string]: (list: { Prop }, site: Sites.Site) -> () } = {
	campfire_ring = function(list, site)
		for _, l in Props.campfireLogs(Scale.CAPACITY.campfire) do
			local x, z = site.x - l.r * math.sin(l.yaw), site.z - l.r * math.cos(l.yaw)
			prop(list, site, "Log", x, z, l.length, Scale.BENCH_DEPTH, l.yaw)
		end
	end,
	-- Six stump seats in a ring 6 out.
	guitar_clearing = function(list, site)
		for i = 0, 5 do
			local a = i * math.pi / 3
			prop(list, site, "Stump", site.x + 6 * math.cos(a), site.z + 6 * math.sin(a), 2, 2)
		end
	end,
	-- Three hammocks along z, each slung between a post either side.
	hammocks = function(list, site)
		for _, dz in { -7, 0, 7 } do
			for _, dx in { -5, 5 } do
				prop(list, site, "HammockPost", site.x + dx, site.z + dz, 0.8, 0.8)
			end
		end
	end,
	-- A low net across the court's middle.
	tennis_court = function(list, site)
		prop(list, site, "Net", site.x, site.z, site.w - 4, 0.3)
	end,
	-- A goal at each end: two posts 22 apart.
	soccer_pitch = function(list, site)
		for _, side in { -1, 1 } do
			for _, gz in { -11, 11 } do
				prop(list, site, "GoalPost", site.x + side * (site.w / 2 - 3), site.z + gz, 0.5, 0.5)
			end
		end
	end,
	-- Scale's open pavilion with a hoop pole 3 in from each end.
	basketball_pavilion = function(list, site)
		local spec = Scale.BUILDINGS.pavilion
		pavilionPosts(list, site, spec.width, spec.depth)
		for _, side in { -1, 1 } do
			prop(list, site, "HoopPole", site.x, site.z + side * (spec.depth / 2 - 3), 1, 1)
		end
	end,
	-- The pavilion's posts and roof on the site's own pad.
	arts_crafts = function(list, site)
		pavilionPosts(list, site, site.w, site.d)
	end,
}

local all: { Prop } = {}
for _, site in Sites.all() do
	local layout = LAYOUT[site.id]
	if layout then
		layout(all, site)
	end
end

-- Every site's solid props.
function Props.all(): { Prop }
	return table.clone(all)
end

-- One site's solid props.
function Props.at(id: string): { Prop }
	local out: { Prop } = {}
	for _, p in all do
		if p.site == id then
			table.insert(out, p)
		end
	end
	return out
end

return table.freeze(Props)
