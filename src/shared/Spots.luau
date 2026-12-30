--!strict
-- Where a camper stands at a site, derived from what is built there: behind the campfire ring's log rows facing the
-- fire, beside the arts & crafts tables' benches, inside a walk-in shell in the aisles beside its furniture (with the
-- doorway and corner it walks in by), spread over a court or field, behind the archery line, beside the hammocks, on
-- the stargazing deck and on the waterfront's walking-level decks. Each list is deterministic; every two spots of a
-- site are APART or more apart.

local Furniture = require("./Furniture")
local Heightmap = require("./Heightmap")
local Props = require("./Props")
local Scale = require("./Scale")
local Sites = require("./Sites")
local ToyTrip = require("./ToyTrip")
local Treads = require("./Treads")
local Waterfront = require("./Waterfront")

type Point = Sites.Point
-- (x, z) on the ground plan; y the floor or deck top it stands on when that is not the terrain; facing the level unit
-- direction to turn to on arrival; inside whether it is in a walk-in shell; via the points it walks through from the
-- site's stop: a walk-in's doorway (and the corner of an L walk, if any), the turns along the H-dock, or the lane over
-- the water to a toy (ToyTrip.lane).
export type Spot = { x: number, z: number, y: number?, facing: Point?, inside: boolean, via: { Point }? }
-- A bed: (x, y, z) the middle of its mattress top, head the level unit direction the sleeper's head points, and stand
-- the standing spot its sleeper gets in from and out to.
export type Bunk = { x: number, y: number, z: number, head: Point, stand: Spot }
export type Position = { x: number, y: number, z: number }

local Spots = {}

local APART = 2.5
local MIN = 6
local EPS = 1e-6
-- Clearances: furniture and walls inside, props outside, the campfire's pit (CampBuilder's FirePit is 5 across).
local FURNITURE_CLEAR, WALL_CLEAR, PROP_CLEAR = 1, 2, 1.5
local FIRE_KEEP = 2.5 + 4
-- A walk inside keeps its body this far off the furniture.
local WALK_CLEAR = 0.9
-- Spots stand this far out from the side of a piece of furniture, and a log's back edge.
local BESIDE, BEHIND = 1.25, 1.5
-- The doorway: on the door's line, this far in from the door wall's inner face (Routes' exit point).
local DOOR_IN = 3
-- A standing player's half width.
local BODY = 1
-- Inside spots keep this far off the office's buy pads.
local PAD_CLEAR = 3
-- Grid pitches and insets from a pad's edges: courts and fields, the guitar clearing, the stargazing deck.
local FIELD_PITCH, FIELD_INSET = 5, 3
local CLEARING_PITCH, CLEARING_INSET = 4, 2.5
local DECK_PITCH, DECK_INSET = 5, 2.5
-- CampBuilder.archery's shooting line, this far in from the range's -X edge; archers stand in two lines behind it.
local SHOOTING_LINE = 6
local ARCHER_ROWS = { 1.5, 4 }
local ARCHER_PITCH = 3
-- CampBuilder.stargazing's deck top over the ground at the pad's middle (its DECK_LIFT); its telescope stands 8 in -Z.
local STARGAZING_LIFT = 0.3
local TELESCOPE_DZ, TELESCOPE_CLEAR = -8, 2.5
-- Hammocks (Props.hammocks): slung along x between posts 5 either side, at these z offsets; spots stand 2.5 either
-- side of the middle and this far off the hammock's line.
local HAMMOCK_DZ = { -7, 0, 7 }
local HAMMOCK_SIDE = 2.25
-- Waterfront decks: spots this far in from a deck's edge (its rails), solid parts kept this far off.
local DECK_EDGE, DECK_SOLID_CLEAR = 1.5, 1
local FIELDS: { [string]: boolean } = { soccer_pitch = true, basketball_pavilion = true, tennis_court = true }

local byId: { [string]: Sites.Site } = {}
for _, site in Sites.all() do
	byId[site.id] = site
end

local function dist(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

-- Distance from (px, pz) to the box of half sizes hx, hz centred on (cx, cz); 0 inside it.
local function toBox(px: number, pz: number, cx: number, cz: number, hx: number, hz: number): number
	local dx = math.max(math.abs(px - cx) - hx, 0)
	local dz = math.max(math.abs(pz - cz) - hz, 0)
	return math.sqrt(dx * dx + dz * dz)
end

local function toProp(px: number, pz: number, p: Props.Prop): number
	local dx, dz = px - p.x, pz - p.z
	local c, s = math.cos(p.yaw), math.sin(p.yaw)
	return toBox(dx * c - dz * s, dx * s + dz * c, 0, 0, p.sx / 2, p.sz / 2)
end

-- A point in a site's frame (a shell's: Greybox's origin, the door in its -Z wall) in world studs, and back.
local function toWorld(site: Sites.Site, lx: number, lz: number): (number, number)
	local yaw = site.yaw or 0
	local c, s = math.cos(yaw), math.sin(yaw)
	return site.x + lx * c + lz * s, site.z - lx * s + lz * c
end

local function toLocal(site: Sites.Site, x: number, z: number): (number, number)
	local yaw = site.yaw or 0
	local c, s = math.cos(yaw), math.sin(yaw)
	local dx, dz = x - site.x, z - site.z
	return dx * c - dz * s, dx * s + dz * c
end

local function shellOf(id: string): Scale.Building?
	local kind = Sites.shellKind(id)
	return if kind then Scale.BUILDINGS[kind] else nil
end

-- Whether (x, z) is within a walk-in shell's outer walls.
local function inShell(site: Sites.Site, shell: Scale.Building, x: number, z: number): boolean
	local lx, lz = toLocal(site, x, z)
	return math.abs(lx) <= shell.width / 2 + Scale.WALL and math.abs(lz) <= shell.depth / 2 + Scale.WALL
end

local shellSites: { Sites.Site } = {}
for _, site in Sites.all() do
	if shellOf(site.id) then
		table.insert(shellSites, site)
	end
end

-- A shell's floor top: CampBuilder stands it on the highest ground of nine points over its outer footprint.
local floorTops: { [string]: number } = {}
local function floorTop(site: Sites.Site, shell: Scale.Building): number
	local known = floorTops[site.id]
	if known then
		return known
	end
	local hx, hz = shell.width / 2 + Scale.WALL, shell.depth / 2 + Scale.WALL
	if math.abs(math.sin(site.yaw or 0)) > 0.7 then
		hx, hz = hz, hx
	end
	local high = -math.huge
	for _, u in { -1, 0, 1 } do
		for _, v in { -1, 0, 1 } do
			high = math.max(high, Heightmap.height(site.x + u * hx, site.z + v * hz))
		end
	end
	floorTops[site.id] = high
	return high
end

-- A waterfront site's walking-level decks: its deck parts at the lowest deck top, the swim raft left out (it floats
-- off in the lake); and that top.
local function lowDecks(id: string): ({ Waterfront.Part }, number)
	local low = math.huge
	for _, q in Waterfront.PARTS do
		if q.site == id and q.deck and q.piece ~= "raft" then
			low = math.min(low, q.cy + q.sy / 2)
		end
	end
	local out: { Waterfront.Part } = {}
	for _, q in Waterfront.PARTS do
		if q.site == id and q.deck and q.piece ~= "raft" and math.abs(q.cy + q.sy / 2 - low) < EPS then
			table.insert(out, q)
		end
	end
	return out, low
end

-- Adds `spot` unless it is within APART of one already kept.
local function keep(out: { Spot }, spot: Spot)
	for _, o in out do
		if dist(o.x, o.z, spot.x, spot.z) < APART - EPS then
			return
		end
	end
	table.insert(out, table.freeze(spot))
end

-- Whether an outside spot at (x, z) is on dry ground, outside every shell and clear of every prop.
local function openGround(x: number, z: number): boolean
	if Heightmap.water(x, z) ~= nil then
		return false
	end
	for _, site in shellSites do
		if inShell(site, shellOf(site.id) :: Scale.Building, x, z) then
			return false
		end
	end
	for _, p in Props.all() do
		if toProp(x, z, p) < PROP_CLEAR then
			return false
		end
	end
	return true
end

-- Offsets k * pitch from a middle, |offset| <= reach, from the most negative.
local function steps(reach: number, pitch: number): { number }
	local out = {}
	local n = math.floor(reach / pitch + EPS)
	for k = -n, n do
		table.insert(out, k * pitch)
	end
	return out
end

-- Offsets APART apart within -reach..reach, centred on the middle (just the middle when reach < 0).
local function span(reach: number): { number }
	local out = {}
	if reach < 0 then
		return { 0 }
	end
	local n = math.floor(2 * reach / APART + EPS)
	for k = 0, n do
		table.insert(out, -n * APART / 2 + k * APART)
	end
	return out
end

-- Points every APART along a side `length` long, inset BESIDE from its ends.
local function along(length: number): { number }
	return span(length / 2 - BESIDE)
end

-- Candidate standing points round a piece of furniture in its frame, BESIDE out from each side, each facing the piece:
-- (lx, lz, fx, fz). A picnic table's only from its two bench sides.
local function besidePiece(p: Furniture.Piece): { { number } }
	local out = {}
	-- A turned table runs its length (and benches) along z (Furniture.boxes).
	local benchesAlongZ = p.name == "PicnicTable" and math.abs(p.sz - Scale.PICNIC_TABLE.length) < EPS
	local benchesAlongX = p.name == "PicnicTable" and not benchesAlongZ
	if not benchesAlongZ then
		for _, side in { -1, 1 } do
			for _, a in along(p.sx) do
				table.insert(out, { p.cx + a, p.cz + side * (p.sz / 2 + BESIDE), 0, -side })
			end
		end
	end
	if not benchesAlongX then
		for _, side in { -1, 1 } do
			for _, a in along(p.sz) do
				table.insert(out, { p.cx + side * (p.sx / 2 + BESIDE), p.cz + a, -side, 0 })
			end
		end
	end
	return out
end

-- Whether the level leg a -> b (in the shell's frame, along an axis) keeps WALK_CLEAR off every piece.
local function legClear(pieces: { Furniture.Piece }, ax: number, az: number, bx: number, bz: number): boolean
	for _, p in pieces do
		local hx, hz = p.sx / 2 + WALK_CLEAR, p.sz / 2 + WALK_CLEAR
		local overlapX = math.max(ax, bx) > p.cx - hx and math.min(ax, bx) < p.cx + hx
		local overlapZ = math.max(az, bz) > p.cz - hz and math.min(az, bz) < p.cz + hz
		if overlapX and overlapZ then
			return false
		end
	end
	return true
end

local function insideSpots(site: Sites.Site, shell: Scale.Building): { Spot }
	local pieces = Furniture.forSite(site.id)
	local y = floorTop(site, shell)
	local w, d = shell.width / 2 - WALL_CLEAR, shell.depth / 2 - WALL_CLEAR
	local doorX, doorZ = 0, -shell.depth / 2 + DOOR_IN
	local doorway = Spots.doorway(site.id) :: Point
	local out: { Spot } = {}
	local function try(lx: number, lz: number, fx: number?, fz: number?)
		if math.abs(lx) > w + EPS or math.abs(lz) > d + EPS or dist(lx, lz, doorX, doorZ) < APART then
			return
		end
		for _, p in pieces do
			if toBox(lx, lz, p.cx, p.cz, p.sx / 2, p.sz / 2) < FURNITURE_CLEAR - EPS then
				return
			end
		end
		local x, z = toWorld(site, lx, lz)
		for _, pad in Sites.PADS do
			if dist(x, z, pad.x, pad.z) < PAD_CLEAR then
				return
			end
		end
		-- Straight in, or an L: along the door's line then across, or across the entry first then in.
		local corners: { { number } } = if math.abs(lx - doorX) < EPS or math.abs(lz - doorZ) < EPS
			then { {} }
			else { { doorX, lz }, { lx, doorZ } }
		for _, c in corners do
			local cx, cz = c[1] or lx, c[2] or lz
			if legClear(pieces, doorX, doorZ, cx, cz) and legClear(pieces, cx, cz, lx, lz) then
				local via = { doorway }
				if c[1] then
					local wx, wz = toWorld(site, cx, cz)
					table.insert(via, table.freeze({ x = wx, z = wz }))
				end
				local facing: Point? = nil
				if fx and fz then
					local wx, wz = toWorld(site, fx, fz)
					facing = table.freeze({ x = wx - site.x, z = wz - site.z })
				end
				keep(out, { x = x, z = z, y = y, facing = facing, inside = true, via = table.freeze(via) })
				return
			end
		end
	end
	for _, p in pieces do
		for _, c in besidePiece(p) do
			try(c[1], c[2], c[3], c[4])
		end
	end
	-- A room with too few places by its furniture fills from a grid over its floor.
	if #out < MIN then
		for _, lz in steps(d, APART) do
			for _, lx in steps(w, APART) do
				try(lx, lz)
			end
		end
	end
	return out
end

-- The unit direction from (x, z) to the site's middle.
local function toMiddle(site: Sites.Site, x: number, z: number): Point
	local l = dist(x, z, site.x, site.z)
	return table.freeze({ x = (site.x - x) / l, z = (site.z - z) / l })
end

local function campfireSpots(site: Sites.Site): { Spot }
	local hx, hz = Sites.halves(site)
	local out: { Spot } = {}
	for _, p in Props.at(site.id) do
		-- Out from the fire across the log, and along it.
		local ox, oz = -math.sin(p.yaw), -math.cos(p.yaw)
		local ax, az = math.cos(p.yaw), -math.sin(p.yaw)
		local back = p.sz / 2 + BEHIND
		for _, a in { -p.sx / 4, p.sx / 4 } do
			local x, z = p.x + ox * back + ax * a, p.z + oz * back + az * a
			local inPad = math.abs(x - site.x) <= hx - 1 and math.abs(z - site.z) <= hz - 1
			if inPad and dist(x, z, site.x, site.z) >= FIRE_KEEP and openGround(x, z) then
				keep(out, { x = x, z = z, facing = toMiddle(site, x, z), inside = false })
			end
		end
	end
	return out
end

-- Beside the bench sides of the open pavilion's picnic tables (the site's own frame: no yaw), facing the table.
local function tableSpots(site: Sites.Site): { Spot }
	local hx, hz = Sites.halves(site)
	local out: { Spot } = {}
	for _, p in Furniture.forSite(site.id) do
		for _, c in besidePiece(p) do
			local x, z = site.x + c[1], site.z + c[2]
			local clear = true
			for _, q in Furniture.forSite(site.id) do
				clear = clear and toBox(c[1], c[2], q.cx, q.cz, q.sx / 2, q.sz / 2) >= FURNITURE_CLEAR - EPS
			end
			local inPad = math.abs(c[1]) <= hx - 1 and math.abs(c[2]) <= hz - 1
			if clear and inPad and openGround(x, z) then
				keep(out, { x = x, z = z, facing = table.freeze({ x = c[3], z = c[4] }), inside = false })
			end
		end
	end
	return out
end

-- A grid over the pad, `inset` in from its edges; each spot facing the middle when `facing`, or `y` over the ground.
local function gridSpots(site: Sites.Site, pitch: number, inset: number, facing: boolean, y: number?): { Spot }
	local hx, hz = Sites.halves(site)
	local out: { Spot } = {}
	for _, dz in steps(hz - inset, pitch) do
		for _, dx in steps(hx - inset, pitch) do
			local x, z = site.x + dx, site.z + dz
			local nearMiddle = dist(x, z, site.x, site.z) < EPS
			if openGround(x, z) and not (facing and nearMiddle) then
				keep(out, {
					x = x,
					z = z,
					y = y,
					facing = if facing then toMiddle(site, x, z) else nil,
					inside = false,
				})
			end
		end
	end
	return out
end

local function stargazingSpots(site: Sites.Site): { Spot }
	local top = Heightmap.height(site.x, site.z) + STARGAZING_LIFT
	local out: { Spot } = {}
	for _, s in gridSpots(site, DECK_PITCH, DECK_INSET, false, top) do
		if dist(s.x, s.z, site.x, site.z + TELESCOPE_DZ) >= TELESCOPE_CLEAR then
			table.insert(out, s)
		end
	end
	return out
end

-- Two lines of archers behind the shooting line, facing downrange (+X).
local function archerySpots(site: Sites.Site): { Spot }
	local line = site.x - site.w / 2 + SHOOTING_LINE
	local _, hz = Sites.halves(site)
	local out: { Spot } = {}
	for _, back in ARCHER_ROWS do
		for _, dz in steps(hz - FIELD_INSET, ARCHER_PITCH) do
			local x, z = line - back, site.z + dz
			if openGround(x, z) then
				keep(out, { x = x, z = z, facing = table.freeze({ x = 1, z = 0 }), inside = false })
			end
		end
	end
	return out
end

-- Either side of each hammock's middle, a step off its line on both sides, facing it.
local function hammockSpots(site: Sites.Site): { Spot }
	local out: { Spot } = {}
	for _, dz in HAMMOCK_DZ do
		for _, side in { -1, 1 } do
			for _, dx in { -2.5, 2.5 } do
				local x, z = site.x + dx, site.z + dz + side * HAMMOCK_SIDE
				if openGround(x, z) then
					keep(out, { x = x, z = z, facing = table.freeze({ x = 0, z = -side }), inside = false })
				end
			end
		end
	end
	return out
end

-- A grid over each walking-level deck, DECK_EDGE in from its edges and clear of the solid parts at its height.
local function deckSpots(id: string): { Spot }
	local decks, top = lowDecks(id)
	local out: { Spot } = {}
	for _, q in decks do
		for _, dz in span(q.sz / 2 - DECK_EDGE) do
			for _, dx in span(q.sx / 2 - DECK_EDGE) do
				local x, z = q.cx + dx, q.cz + dz
				local clear = true
				for _, r in Waterfront.PARTS do
					local spans = r.cy - r.sy / 2 < top + 5 and r.cy + r.sy / 2 > top + EPS
					if r.solid and not r.deck and spans then
						clear = clear and toBox(x, z, r.cx, r.cz, r.sx / 2, r.sz / 2) >= DECK_SOLID_CLEAR
					end
				end
				if clear then
					local via = ToyTrip.lane(id)
					if #via == 0 then
						via = Waterfront.turns(id, x, z)
					end
					keep(out, {
						x = x,
						z = z,
						y = top,
						inside = false,
						via = if #via > 0 then table.freeze(table.clone(via)) else nil,
					})
				end
			end
		end
	end
	return out
end

local function build(id: string): { Spot }
	local site = byId[id]
	if not site then
		return {}
	end
	local shell = shellOf(id)
	if shell then
		return insideSpots(site, shell)
	elseif id == "campfire_ring" then
		return campfireSpots(site)
	elseif id == "arts_crafts" then
		return tableSpots(site)
	elseif id == "archery" then
		return archerySpots(site)
	elseif id == "hammocks" then
		return hammockSpots(site)
	elseif id == "stargazing" then
		return stargazingSpots(site)
	elseif id == "guitar_clearing" then
		return gridSpots(site, CLEARING_PITCH, CLEARING_INSET, true)
	elseif FIELDS[id] then
		return gridSpots(site, FIELD_PITCH, FIELD_INSET, false)
	elseif site.water then
		return deckSpots(id)
	end
	return {}
end

-- The inner face of a lodge's back wall at the level with `beds` beds, in the shell's frame: the level's depth behind
-- the front wall, which every level shares (Greybox.lodge).
local function backFace(shell: Scale.Building, beds: number): number
	return -shell.depth / 2 + Scale.lodgeShell(beds).depth
end

local cache: { [string]: { Spot } } = {}

-- A site's standing spots, in a fixed order; empty for a site with nothing to stand at. A lodge with `beds` beds has
-- those in its level's room, WALL_CLEAR off the back wall.
function Spots.forSite(id: string, beds: number?): { Spot }
	local list = cache[id]
	if not list then
		list = table.freeze(build(id))
		cache[id] = list
	end
	local out = table.clone(list :: { Spot })
	if beds and Sites.shellKind(id) == "lodge" then
		local site, limit = byId[id], backFace(shellOf(id) :: Scale.Building, beds) - WALL_CLEAR
		for i = #out, 1, -1 do
			local _, lz = toLocal(site, out[i].x, out[i].z)
			if lz > limit + EPS then
				table.remove(out, i)
			end
		end
	end
	return out
end

local bunkCache: { [string]: { Bunk } } = {}

-- The fewest beds of a lodge level that has bed number `n`.
local function firstWith(n: number): number
	for _, level in Scale.LODGE_LEVELS do
		if level.beds >= n then
			return level.beds
		end
	end
	error(`no lodge level has a bed {n}`)
end

-- The beds of a lodge or cabin, one per Furniture bunk spot in its order, each with a standing spot of its own: the
-- nearest still free, the bed furthest from any spot choosing first. A lodge with `beds` beds has its first that many,
-- each with the stand it has at the top level, in the room of the first level with that bed, so that no bed's stand is
-- another's after an upgrade. Empty for any other site.
function Spots.bunks(id: string, beds: number?): { Bunk }
	local lodge = Sites.shellKind(id) == "lodge"
	local key = if beds and lodge then `{id} {beds}` else id
	local known = bunkCache[key]
	if known then
		return known
	end
	if beds and lodge then
		local all = Spots.bunks(id)
		local first = table.freeze(table.move(all, 1, beds, 1, table.create(beds)))
		bunkCache[key] = first
		return first
	end
	local site, shell = byId[id], shellOf(id)
	local stands = Spots.forSite(id)
	-- Whether bed number `n` may have `stand`.
	local function may(n: number, stand: Spot): boolean
		if not lodge then
			return true
		end
		local _, lz = toLocal(site, stand.x, stand.z)
		return lz <= backFace(shell :: Scale.Building, firstWith(n)) - WALL_CLEAR + EPS
	end
	-- The nearest of `stands` bed `n` may have to its mattress, and how far off it is.
	local function nearest(n: number, x: number, z: number): (number, number)
		local best, bestD = 0, math.huge
		for i, stand in stands do
			local d = dist(x, z, stand.x, stand.z)
			if d < bestD and may(n, stand) then
				best, bestD = i, d
			end
		end
		return best, bestD
	end
	type Bed = { n: number, x: number, y: number, z: number, head: Point, off: number }
	local mattresses: { Bed } = {}
	if site and shell then
		local floor = floorTop(site, shell)
		for _, p in Furniture.forSite(id) do
			for _, s in p.spots or {} do
				if s.name ~= "Seat" then
					local x, z = toWorld(site, s.x, s.z)
					local hx, hz = toWorld(site, -s.faceX, -s.faceZ)
					local n = #mattresses + 1
					local _, off = nearest(n, x, z)
					local head = table.freeze({ x = hx - site.x, z = hz - site.z })
					table.insert(mattresses, { n = n, x = x, y = floor + s.y, z = z, head = head, off = off })
				end
			end
		end
	end
	table.sort(mattresses, function(a, b)
		return if math.abs(a.off - b.off) > EPS then a.off > b.off else a.n < b.n
	end)
	local out: { Bunk } = table.create(#mattresses)
	for _, bed in mattresses do
		local best = nearest(bed.n, bed.x, bed.z)
		local stand = assert(table.remove(stands, best), `{id} has fewer standing spots than beds`)
		out[bed.n] = table.freeze({ x = bed.x, y = bed.y, z = bed.z, head = bed.head, stand = stand })
	end
	bunkCache[key] = table.freeze(out)
	return out
end

-- Studs between two points of the rooms' search for a free place.
local STEP = 0.5

-- Whether a body at (lx, lz) in a lodge's frame is into a side or the back wall of the level with `beds` beds, or a
-- piece of its furniture.
local function caught(id: string, shell: Scale.Building, beds: number, lx: number, lz: number): boolean
	if math.abs(lx) > shell.width / 2 - BODY + EPS or lz > backFace(shell, beds) - BODY + EPS then
		return true
	end
	for _, p in Furniture.forSite(id, beds) do
		if toBox(lx, lz, p.cx, p.cz, p.sx / 2, p.sz / 2) < BODY - EPS then
			return true
		end
	end
	return false
end

-- Whether a body at (x, z) overlaps one at any of `taken`.
local function shares(x: number, z: number, taken: { Point }): boolean
	for _, o in taken do
		if dist(x, z, o.x, o.z) < 2 * BODY - EPS then
			return true
		end
	end
	return false
end

-- Where a player at (x, y, z) goes when the lodge `id` is rebuilt round them with `beds` beds: caught in its back or a
-- side wall or in a bunk, to the centre aisle (clear at every level) at the same depth, or just in front of the back
-- wall; with someone at one of `taken` there, to the free place in the room nearest that. Nil leaves them: free in the
-- room, outside the walls, on the roof, or no lodge.
function Spots.rebuilt(id: string, beds: number, x: number, y: number, z: number, taken: { Point }?): Point?
	if Sites.shellKind(id) ~= "lodge" then
		return nil
	end
	local site, shell = byId[id], shellOf(id) :: Scale.Building
	local lx, lz = toLocal(site, x, z)
	local front, back, side = -shell.depth / 2, backFace(shell, beds), shell.width / 2
	local reach = Scale.WALL + BODY - EPS
	-- Every comparison false for a position that is no number: a client says where its character is.
	local within = math.abs(lx) < side + reach and lz > front and lz < back + reach
	if
		not (within and y < floorTop(site, shell) + Scale.lodgeShell(beds).ceiling and caught(id, shell, beds, lx, lz))
	then
		return nil
	end
	local others: { Point } = taken or {}
	local aim = math.min(lz, back - BODY)
	local wx, wz = toWorld(site, 0, aim)
	if shares(wx, wz, others) then
		local best = math.huge
		for dz = back - BODY, front + BODY, -STEP do
			for _, dx in steps(side - BODY, STEP) do
				local off = dist(dx, dz, 0, aim)
				if off < best and not caught(id, shell, beds, dx, dz) then
					local px, pz = toWorld(site, dx, dz)
					if not shares(px, pz, others) then
						best, wx, wz = off, px, pz
					end
				end
			end
		end
	end
	return table.freeze({ x = wx, z = wz })
end

-- Where each of the players at `at` goes when the lodge `id` is rebuilt round them with `beds` beds, by its index in
-- `at`; none for a player it leaves. A moved player shares no one's place: not a player's, and not a bunk's stand,
-- where its camper gets up or is on its way to.
function Spots.makeRoom(id: string, beds: number, at: { Position }): { [number]: Point }
	local taken: { Point } = {}
	for _, bunk in Spots.bunks(id, beds) do
		table.insert(taken, bunk.stand)
	end
	local moving: { number } = {}
	for i, p in at do
		if Spots.rebuilt(id, beds, p.x, p.y, p.z) then
			table.insert(moving, i)
		else
			table.insert(taken, { x = p.x, z = p.z })
		end
	end
	local out: { [number]: Point } = {}
	for _, i in moving do
		local p = at[i]
		local to = Spots.rebuilt(id, beds, p.x, p.y, p.z, taken) :: Point
		out[i] = to
		table.insert(taken, to)
	end
	return out
end

-- The point inside a walk-in shell's door that a camper walks in and out by; nil for a site with no shell.
function Spots.doorway(id: string): Point?
	local site, shell = byId[id], shellOf(id)
	if not (site and shell) then
		return nil
	end
	local x, z = toWorld(site, 0, -shell.depth / 2 + DOOR_IN)
	return table.freeze({ x = x, z = z })
end

-- The points a camper on the raised floor of site `id` at (x, z) walks back out through. On a waterfront deck or
-- a toy's lane they follow from where it is alone, whatever it was walking to, and end at the landing or on shore; in a
-- walk-in shell they are the via points of the spot it holds there, last first from the leg it stands by, or just the
-- doorway when it holds none. Empty where it walks straight off.
function Spots.wayOut(id: string, x: number, z: number, held: Spot?): { Point }
	local site = byId[id]
	if #ToyTrip.lane(id) > 0 then
		return ToyTrip.wayBack(id, x, z)
	elseif site and site.water then
		local turns = Waterfront.turns(id, x, z)
		local back: { Point } = {}
		for k = #turns, 1, -1 do
			table.insert(back, turns[k])
		end
		local landing = Waterfront.landing(id)
		if landing then
			table.insert(back, landing)
		end
		return back
	end
	if not held then
		local door = Spots.doorway(id)
		return if door then { door } else {}
	end
	local spot: Spot = held
	local via = spot.via or {}
	local passed, nearest = 0, math.huge
	for k, a in via do
		local b = via[k + 1] or spot
		local dx, dz = b.x - a.x, b.z - a.z
		local long = dx * dx + dz * dz
		local t = if long > 0 then math.clamp(((x - a.x) * dx + (z - a.z) * dz) / long, 0, 1) else 0
		local off = dist(x, z, a.x + dx * t, a.z + dz * t)
		if off < nearest - EPS then
			passed, nearest = k, off
		end
	end
	local out: { Point } = {}
	for k = passed, 1, -1 do
		table.insert(out, via[k])
	end
	return out
end

-- The top of a site's raised floor under (x, z): a shell's floor within its outer walls, the stargazing deck, or a
-- waterfront site's walking-level deck, or the height a camper swims or wades at on the lane out to it
-- (ToyTrip.height); nil anywhere else (the walker stands on the terrain).
function Spots.floor(id: string, x: number, z: number): number?
	local site = byId[id]
	if not site then
		return nil
	end
	local shell = shellOf(id)
	if shell then
		return if inShell(site, shell, x, z) then floorTop(site, shell) else nil
	elseif id == "stargazing" then
		local hx, hz = Sites.halves(site)
		local on = toBox(x, z, site.x, site.z, hx, hz) == 0
		return if on then Heightmap.height(site.x, site.z) + STARGAZING_LIFT else nil
	elseif site.water then
		local decks, top = lowDecks(id)
		for _, q in decks do
			if toBox(x, z, q.cx, q.cz, q.sx / 2, q.sz / 2) == 0 then
				return top
			end
		end
		return ToyTrip.height(id, x, z)
	end
	return nil
end

-- The site whose raised floor or lane (Spots.floor) is under (x, z); nil on the terrain.
function Spots.siteAt(x: number, z: number): string?
	for _, site in Sites.all() do
		if Spots.floor(site.id, x, z) then
			return site.id
		end
	end
	return nil
end

-- Where a counselor stands by a fight at (x, z) on the site's raised floor: the nearest standing spot from `gap` to
-- `reach` off, else (a small deck's stand close together) the one whose distance is closest to `gap`.
function Spots.beside(id: string, x: number, z: number, gap: number, reach: number, beds: number?): Spot
	local best: Spot?, bestD = nil, math.huge
	local other: Spot?, otherOff = nil, math.huge
	for _, spot in Spots.forSite(id, beds) do
		local d = dist(x, z, spot.x, spot.z)
		if d >= gap and d <= reach and d < bestD then
			best, bestD = spot, d
		end
		if math.abs(d - gap) < otherOff then
			other, otherOff = spot, math.abs(d - gap)
		end
	end
	return assert(best or other, `{id} has no standing spots`)
end

-- Sides of a fight Spots.openBeside tries.
local OPEN_SIDES = 12

-- Whether the straight walk from (ax, az) to (bx, bz) stays on open ground: dry or on the bridge, off every raised
-- floor (a deck, a walk-in shell), and not over the side of the stairs or the bridge (Treads.overSide).
function Spots.openHop(ax: number, az: number, bx: number, bz: number): boolean
	if Treads.overSide(ax, az, bx, bz) then
		return false
	end
	local studs = math.max(1, math.ceil(dist(ax, az, bx, bz)))
	for k = 0, studs do
		local x, z = ax + (bx - ax) * k / studs, az + (bz - az) * k / studs
		if (Heightmap.water(x, z) and not Treads.height(x, z)) or Spots.siteAt(x, z) then
			return false
		end
	end
	return true
end

-- Where a counselor coming from (ax, az) stands by a fight at (x, z) on open ground, the stairs or the bridge: `gap`
-- off on its own side, or the nearest way round from there with open ground in between. The fight's own point when no
-- side has any.
function Spots.openBeside(x: number, z: number, ax: number, az: number, gap: number): (number, number)
	local own = math.atan2(az - z, ax - x)
	for k = 0, OPEN_SIDES do
		-- 0, 1, -1, 2, -2, ... steps round from its own side.
		local turn = if k % 2 == 1 then (k + 1) / 2 else -k / 2
		local angle = own + turn * 2 * math.pi / OPEN_SIDES
		local bx, bz = x + math.cos(angle) * gap, z + math.sin(angle) * gap
		if Spots.openHop(bx, bz, x, z) then
			return bx, bz
		end
	end
	return x, z
end

return table.freeze(Spots)
