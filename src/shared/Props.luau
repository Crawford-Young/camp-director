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

local LAYOUT: { [string]: (list: { Prop }, site: Sites.Site) -> () } = {
	-- Six log seats round the fire pit, 9 out, gaps between them to walk in.
	campfire_ring = function(list, site)
		for i = 0, 5 do
			local yaw = i * math.pi / 3
			prop(list, site, "Log", site.x - 9 * math.sin(yaw), site.z - 9 * math.cos(yaw), 5, 1.2, yaw)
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
