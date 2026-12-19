--!strict
-- Seasons open the camp in six tiers that follow the valley outward and upward: a site can be bought only once its
-- tier's season has come (season = rebirths + 1), and the next season needs every site of the current one. After the
-- last season a new one still pays the income bonus, with nothing left to open. Pure.

local Sites = require("./Sites")

export type Tier = { season: number, name: string, sites: { string } }

local Seasons = {}

Seasons.LAST = 6

local function tier(season: number, name: string, sites: { string }): Tier
	return table.freeze({ season = season, name = name, sites = table.freeze(sites) })
end

Seasons.TIERS = table.freeze({
	tier(1, "Opening summer", { "mess_hall", "lodge_1", "campfire_ring", "hammocks" }),
	tier(2, "Main street", { "lodge_2", "snack_shack", "arts_crafts", "soccer_pitch" }),
	tier(3, "Lakeside", { "lodge_3", "lodge_4", "waterfront_dock", "basketball_pavilion", "tennis_court" }),
	tier(4, "First terrace", { "cabin_1", "cabin_2", "cabin_3", "archery", "water_blob", "high_dive" }),
	tier(5, "Upper terrace", { "cabin_4", "cabin_5", "cabin_6", "guitar_clearing", "waterslide" }),
	tier(6, "Summit", { "cabin_7", "cabin_8", "stargazing" }),
}) :: { Tier }

local tierOf: { [string]: number } = {}
for _, t in Seasons.TIERS do
	for _, id in t.sites do
		tierOf[id] = t.season
	end
end

-- The cabin slots' sites in slot order (Sites.CABINS): a profile's `cabins` count owns the first that many.
local slots: { string } = {}
for _, p in Sites.CABINS do
	for _, site in Sites.all() do
		if site.w > 0 and site.x == p.x and site.z == p.z then
			table.insert(slots, site.id)
		end
	end
end
Seasons.CABIN_SLOTS = table.freeze(slots)

local function whole(rebirths: number)
	assert(rebirths >= 0 and rebirths == math.floor(rebirths), `rebirths must be a whole number >= 0, got {rebirths}`)
end

-- The tier a purchasable site opens in; nil for a site that is not sold.
function Seasons.tierOf(id: string): number?
	return tierOf[id]
end

-- The camp's season after `rebirths` new seasons: the first is 1.
function Seasons.season(rebirths: number): number
	whole(rebirths)
	return rebirths + 1
end

-- Whether a purchasable site may be bought this season; never for a site that is not sold.
function Seasons.open(id: string, rebirths: number): boolean
	local t = tierOf[id]
	return t ~= nil and t <= Seasons.season(rebirths)
end

local function sitesWhere(rebirths: number, want: boolean): { string }
	local out: { string } = {}
	for _, t in Seasons.TIERS do
		for _, id in t.sites do
			if Seasons.open(id, rebirths) == want then
				table.insert(out, id)
			end
		end
	end
	return out
end

-- The purchasable sites open this season, in tier order.
function Seasons.unlocked(rebirths: number): { string }
	return sitesWhere(rebirths, true)
end

-- The purchasable sites still locked to a later season, in tier order.
function Seasons.locked(rebirths: number): { string }
	return sitesWhere(rebirths, false)
end

-- Whether every site of the current season's tier is owned; always after the last season. Sites owned above the
-- tier (a save from before seasons) count like any other.
function Seasons.tierComplete(owned: { [string]: boolean }, rebirths: number): boolean
	local season = Seasons.season(rebirths)
	if season > Seasons.LAST then
		return true
	end
	for _, id in Seasons.TIERS[season].sites do
		if not owned[id] then
			return false
		end
	end
	return true
end

-- The sites the next season opens; nil from the last season on.
function Seasons.opensNext(rebirths: number): { string }?
	local nextTier = Seasons.TIERS[Seasons.season(rebirths) + 1]
	return if nextTier then table.clone(nextTier.sites) else nil
end

-- How many cabin slots the open tiers hold: the most cabins a camp may own this season.
function Seasons.maxCabins(rebirths: number): number
	local n = 0
	for _, id in slots do
		if Seasons.open(id, rebirths) then
			n += 1
		end
	end
	return n
end

-- The sites a profile owns: its first `cabins` cabin slots and its activities' sites (unknown ids ignored).
function Seasons.ownedSites(cabins: number, activities: { string }): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	for slot = 1, math.min(cabins, #slots) do
		owned[slots[slot]] = true
	end
	for _, activity in activities do
		local id = Sites.activitySite(activity)
		if id then
			owned[id] = true
		end
	end
	return owned
end

local SITE_NAMES: { [string]: string } = {}
for _, site in Sites.all() do
	SITE_NAMES[site.id] = site.name
end

-- A site's name as the camp's signs and shop read it.
function Seasons.siteName(id: string): string
	return SITE_NAMES[id]
end

-- The names of sites, in the order given.
function Seasons.siteNames(ids: { string }): { string }
	local out: { string } = {}
	for _, id in ids do
		table.insert(out, SITE_NAMES[id])
	end
	return out
end

-- "A", "A and B", "A, B and C".
function Seasons.andList(names: { string }): string
	if #names <= 1 then
		return names[1] or ""
	end
	return `{table.concat(names, ", ", 1, #names - 1)} and {names[#names]}`
end

-- The current tier's sites the camp does not own yet, in tier order; none after the last season.
function Seasons.unbought(rebirths: number, cabins: number, activities: { string }): { string }
	local current = Seasons.TIERS[Seasons.season(rebirths)]
	local owned = Seasons.ownedSites(cabins, activities)
	local out: { string } = {}
	if current then
		for _, id in current.sites do
			if not owned[id] then
				table.insert(out, id)
			end
		end
	end
	return out
end

-- What the season pad and the shop say about the seasons: this season's name, what of its current is still unbought,
-- and what the next season opens (or that every building is open).
function Seasons.plan(rebirths: number, cabins: number, activities: { string }): string
	local season = Seasons.season(rebirths)
	local current = Seasons.TIERS[season]
	local lines = { if current then `Season {season}: {current.name}` else `Season {season}` }
	local left = Seasons.unbought(rebirths, cabins, activities)
	if #left > 0 then
		table.insert(lines, `Still to buy: {table.concat(Seasons.siteNames(left), ", ")}`)
	elseif current then
		table.insert(lines, `{current.name}: all built`)
	end
	local opens = Seasons.opensNext(rebirths)
	table.insert(
		lines,
		if opens
			then `Season {season + 1} opens: {table.concat(Seasons.siteNames(opens), ", ")}`
			else "Every building is open: new seasons raise income"
	)
	return table.concat(lines, "\n")
end

-- How many activities the rating weighs owned ones against: those open this season, plus any owned above it (a save
-- from before seasons), so a building the season has not opened never caps the stars. `owned` is a set of activity ids.
function Seasons.activitiesTotal(rebirths: number, owned: { [string]: boolean }): number
	local n = 0
	for activity in Sites.ACTIVITIES do
		if owned[activity] or Seasons.open(Sites.activitySite(activity) :: string, rebirths) then
			n += 1
		end
	end
	return n
end

-- Owned activities campers are never sent to: their standing spots are across open water from their Routes stop
-- (the dock trail's end, the shore at (-48, -100)), and campers walk, they do not swim. They stay buyable and built
-- (and count for the rating), unvisited until swim legs or shore trails reach them. The swim dock is walked on by its
-- gangway, so it stays visitable.
local ACROSS_WATER: { [string]: boolean } = { highDive = true, waterBlob = true, waterslide = true }

-- A copy of a set of owned activity ids without those across open water.
function Seasons.visitable(owned: { [string]: boolean }): { [string]: boolean }
	local out = table.clone(owned)
	for id in ACROSS_WATER do
		out[id] = nil
	end
	return out
end

return table.freeze(Seasons)
