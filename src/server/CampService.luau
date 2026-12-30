--!strict
-- Runs the server's one camp: who directs it and who is on staff, camper arrivals, needs and activities,
-- missing campers and rescues, rating, income, purchases and rebirth. All game math lives in the pure
-- modules under ReplicatedStorage.Shared; this file wires them to parts, prompts and attributes.
-- World coordinates: the valley of Shared.Sites (+Z the mouth and the drop-off, -Z the summit); every position comes
-- from Shared.Sites and Shared.Paths, every ground height from Shared.Heightmap.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArrivalQueue = require(Shared:WaitForChild("ArrivalQueue") :: ModuleScript)
local Boundary = require(Shared:WaitForChild("Boundary") :: ModuleScript)
local CamperNames = require(Shared:WaitForChild("CamperNames") :: ModuleScript)
local Cars = require(Shared:WaitForChild("Cars") :: ModuleScript)
local Decor = require(Shared:WaitForChild("Decor") :: ModuleScript)
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Fights = require(Shared:WaitForChild("Fights") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local HidingSpots = require(Shared:WaitForChild("HidingSpots") :: ModuleScript)
local Lots = require(Shared:WaitForChild("Lots") :: ModuleScript)
local MissingRules = require(Shared:WaitForChild("MissingRules") :: ModuleScript)
local Needs = require(Shared:WaitForChild("Needs") :: ModuleScript)
local Outfits = require(Shared:WaitForChild("Outfits") :: ModuleScript)
local Paths = require(Shared:WaitForChild("Paths") :: ModuleScript)
local Patrol = require(Shared:WaitForChild("Patrol") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local Rating = require(Shared:WaitForChild("Rating") :: ModuleScript)
local Routes = require(Shared:WaitForChild("Routes") :: ModuleScript)
local SaveData = require(Shared:WaitForChild("SaveData") :: ModuleScript)
local Scale = require(Shared:WaitForChild("Scale") :: ModuleScript)
local Seasons = require(Shared:WaitForChild("Seasons") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)
local Speed = require(Shared:WaitForChild("Speed") :: ModuleScript)
local Spots = require(Shared:WaitForChild("Spots") :: ModuleScript)
local Looks = require(Shared:WaitForChild("Looks") :: ModuleScript)
local Team = require(Shared:WaitForChild("Team") :: ModuleScript)
local Timetable = require(Shared:WaitForChild("Timetable") :: ModuleScript)
local ToyMotion = require(Shared:WaitForChild("ToyMotion") :: ModuleScript)
local TestChecks = require(Shared:WaitForChild("TestChecks") :: ModuleScript)
local ToyTrip = require(Shared:WaitForChild("ToyTrip") :: ModuleScript)
local Treads = require(Shared:WaitForChild("Treads") :: ModuleScript)

local Audio = require(script.Parent:WaitForChild("Audio") :: ModuleScript)
local CampBuilder = require(script.Parent:WaitForChild("CampBuilder") :: ModuleScript)
local TerrainBuilder = require(script.Parent:WaitForChild("TerrainBuilder") :: ModuleScript)
local CarModels = require(script.Parent:WaitForChild("CarModels") :: ModuleScript)
local DayClock = require(script.Parent:WaitForChild("DayClock") :: ModuleScript)
local Furnishings = require(script.Parent:WaitForChild("Furnishings") :: ModuleScript)
local Rigs = require(script.Parent:WaitForChild("Rigs") :: ModuleScript)

local config = Economy.DEFAULT
local passAttributes = Products.passAttributes :: { [string]: string }

local TICK = 0.5
-- The test panel's: seconds between the campers that fill a camp, and how far in front of the player a fight starts.
local TEST_SPAWN_GAP, TEST_FIGHT_AHEAD = 0.1, 8
local WALK_SPEED = 8
-- Studs between the ground heights a walk follows, so a camper climbs slopes and stairs instead of gliding level.
local WALK_STEP = 2
-- A stay is most of a camp day (CampDay, 720 s) to a day and a quarter.
local STAY_SECONDS = { 540, 900 }
-- Each camper answers the bell up to this many seconds after it rings, so a camp never turns as one.
local BELL_DELAY = 4
local ACTION_COOLDOWN = 0.2
-- Idle campers wander the open valley floor of these stretches: main street and the athletics meadow.
local WANDER_STRETCHES: { [string]: boolean } = { ["Main St"] = true, Athletic = true }
-- The valley floor contour band (17-22), its bottom raised past the lake beach's sand (16.5-17.5).
local FLOOR_BAND = { 17.5, 22 }
-- Studs between candidate points; a pick is jittered within its cell, so the picks are uniform over the cells.
local GRID = 4
-- Idle points stay this far outside a walk-in building's pad, GRID / 2 of it eaten by the jitter.
local SHELL_MARGIN = 4
-- A walk-in activity's buy pad sits this far in front of its door; an open-air one's pad and owned banner stand
-- this far in from the site's +X and -Z edges, clear of CampBuilder's props.
local PAD_STANDOFF = 4
local OPEN_CORNER = { 4, 5 }
-- A water site's buy pad stands at least this far beside its for-sale sign on the shore, clear of the sign whichever
-- way it faces, its whole 6 x 6 on dry ground within SHORE_PAD_LEVEL of level.
local SHORE_PAD_OFFSET, SHORE_PAD_REACH = 8, 20
local SHORE_PAD_LEVEL = 0.5
local PAD_HALF = 3
-- A lodge's upgrade pad stands this far along its front wall from the door's middle, clear of the porch campers walk in
-- by.
local UPGRADE_PAD_SIDE = 11
-- Bed numbers a cabin slot takes up, whatever its level: a lodge that grows leaves every camper its bed.
local BED_STRIDE = Scale.CAPACITY.lodge
-- The owned-structure band over a door, between the door's top and the ceiling.
local BAND_HEIGHT = 0.7
local BAND_LIFT = 0.55 -- the band's middle over the door's top
local BAND_DEPTH = 0.2
local BANNER_POLE = 10
-- How far a banner's pole goes on under its spot, so that it reaches the ground beside a slope or a cut.
local BANNER_ROOT = 4
-- How long a counselor stands at each stop of its beat (Shared.Patrol).
local COUNSELOR_STAND = { 6, 12 }
-- Fighters stand this far either side of the fight's centre, shoved out to SHOVE_REACH and back each tick.
local FIGHT_GAP = 1.5
local SHOVE_REACH = 2.4
-- Campers that gather to watch one fight, at most (the nearest).
local WATCHERS_PER_FIGHT = 6
-- The "Fight!" sign over a fight: readable from about 150 studs.
local FIGHT_SIGN_DISTANCE = 160
-- A shove's thud, heard as far off as the sign is read. It is the landing sound Roblox's own character script plays, so
-- it ships with the client: nothing to upload or get permission for.
local SHOVE_SOUND = "rbxasset://sounds/action_jump_land.mp3"
local CAMPER_NAMES = {
	"Ava",
	"Ben",
	"Cleo",
	"Dev",
	"Eli",
	"Fern",
	"Gus",
	"Hana",
	"Ivy",
	"Jay",
	"Kai",
	"Lena",
	"Milo",
	"Nia",
	"Omar",
	"Pip",
	"Quinn",
	"Rosa",
	"Sam",
	"Tess",
	"Uma",
	"Vic",
	"Wren",
	"Yuki",
	"Zed",
}

type Needs = Needs.Needs
type Profile = SaveData.Profile
type Point = Sites.Point
type Site = Sites.Site

-- "straying": walking out to a hideout, still inside the fence, looking like any walker (no marker, flag or penalty);
-- it turns "missing" once outside (MissingRules.stage).
-- "arriving": walking in from the drop-off. "leaving": walking to the kerb there, then waiting for its ride.
-- "boarding": its car is at the stop, and it gets in. "fighting": in a fight (Shared.Fights), held where it stands.
-- "coolingOff": broken up, standing at the cool-off site until coolLeft runs out. "watching": gathered round a fight.
-- "asleep": lying in its bunk. "riding": on its turn on a water toy (ride), which it always finishes.
type CamperState =
	"arriving"
	| "walking"
	| "activity"
	| "idle"
	| "returning"
	| "straying"
	| "missing"
	| "leaving"
	| "boarding"
	| "fighting"
	| "coolingOff"
	| "watching"
	| "asleep"
	| "riding"

type Camper = {
	id: string,
	name: string,
	order: number,
	model: Model,
	root: BasePart,
	-- The root centre's height above the ground (Rigs.lift).
	lift: number,
	needs: Needs,
	state: CamperState,
	moving: boolean,
	striding: boolean,
	-- The activity it is at or walking to, and how long it stays (math.huge: until the bell).
	activityId: string?,
	activityLeft: number,
	stayLeft: number,
	-- Its bed for the whole stay, counted BED_STRIDE to a cabin slot (Timetable.bunk), and the bunk itself while it is in
	-- it or on its way there.
	bed: number,
	bunk: Spots.Bunk?,
	-- Seconds until it answers a bell that has rung (Timetable.answersBell can hold it longer); nil once it has.
	bell: number?,
	-- Why a straying camper left; it is told once the camper turns missing.
	reason: MissingRules.Reason?,
	-- "Call back" while straying, "Bring back" while missing.
	prompt: ProximityPrompt?,
	marker: BillboardGui?,
	-- 0..1 (MissingRules.restless); full, it slips away. Never put on the model, where any client could read it.
	restless: number,
	-- The standing spot it holds at spotSite (Shared.Spots), from when it sets off for an activity until it sets off
	-- again; a spot is free while no camper in the camp holds it.
	spot: Spots.Spot?,
	spotSite: string?,
	-- 0..Fights.MAX (Shared.Fights.step); two low-mood campers near each other fight.
	mood: number,
	-- Seconds of cooling off left while "coolingOff"; they run once it is at the cool-off site.
	coolLeft: number,
	-- The fight it is in while "fighting", or gathered round while "watching".
	fight: Fight?,
	watches: Fight?,
	-- When it joined the queue at a water toy (its arrival, or the end of its last turn), and its turn while "riding":
	-- the turn and how many seconds in it is.
	queued: number,
	ride: { turn: ToyTrip.Turn, t: number }?,
	-- Its spot at the kerb (Cars.KERB) once it is going home, and how long it has stood there.
	kerb: number?,
	waited: number,
}

-- A running fight between campers a and b, centred at (x, z): how long it has run, how long a counselor has stood
-- near it (Fights.counselorStep), the anchor at its centre carrying its sign, dust, "Break up" prompt and
-- `thud` (played at each shove), the campers watching and the counselor sent to it.
type Fight = {
	a: Camper,
	b: Camper,
	elapsed: number,
	nearFor: number,
	x: number,
	z: number,
	anchor: BasePart,
	thud: Sound,
	watchers: { Camper },
	counselor: Counselor?,
	shoved: boolean,
}

-- Anything the walk stepper moves: its body's root part, carried `lift` above the ground along a walk while `moving`.
-- `striding` is whether its walk plays.
type Walker = { model: Model, root: BasePart, lift: number, moving: boolean, striding: boolean }

-- A walker that can hold a standing spot (setOff).
type Stander = Walker & { spot: Spots.Spot?, spotSite: string? }

-- A counselor patrolling its beat (Shared.Patrol): the site it is at or walking to, how many beat stops it has
-- taken, and how long it still stands once it is there.
type Counselor = {
	model: Model,
	root: BasePart,
	lift: number,
	moving: boolean,
	striding: boolean,
	at: string,
	step: number,
	standLeft: number,
	-- The fight it was sent to, off its beat until that fight ends.
	fight: Fight?,
	-- The standing spot it took by a fight on a raised floor, until it sets off again.
	spot: Spots.Spot?,
	spotSite: string?,
}

-- The running camp, owned by the director.
type Camp = {
	player: Player,
	profile: Profile,
	model: Model,
	campers: { Camper },
	nextOrder: number,
	-- Campers waiting for a bed, and every car on the road (Cars), theirs included.
	queue: ArrivalQueue.Queue,
	traffic: Cars.Traffic,
	stars: number,
	-- Cash per minute and missing campers at the last tick.
	income: number,
	missing: number,
	rng: Random,
	-- By index, counselor 1 first: kept across structure rebuilds, outside the Dynamic folder.
	counselors: { Counselor },
	fights: { Fight },
	-- By site: when the next rider may stand at the foot of its water toy (ToyTrip.clears), and the turns taken there.
	toys: { [string]: { clear: number, turns: number } },
	-- The block of the day (CampDay) at the last tick.
	block: string,
}

-- Every opened player: the director, and staff ready to be promoted from their own profile.
type Member = {
	profile: Profile,
	-- What staff earn into and spend from: their profile, or a copy of it beside a Studio debug camp.
	own: Profile,
	-- When the player last bought something (guarded).
	lastAction: number,
}

local CampService = {}

-- Set by the entry script so a new season is saved straight away, for the director and the staff who earned it.
CampService.onRebirth = nil :: ((Player) -> ())?

local roles = Team.new()
-- What every client's HUD shows of the camp and its team, as attributes (ReplicatedStorage.CampState).
local campState: Folder
local campModel: Model
local running: Camp? = nil
-- Studio only: workspace attribute DebugFullCamp = true before Play fills the director's camp, on a copy of their save
-- (read once in start).
local debugFullCamp = false
-- Studio only: workspace attribute DebugSeason = N (1 or more) before Play starts the director's camp at season N
-- with only the starting buildings (read once in start); nil when unset.
local debugSeason: number? = nil
local members: { [Player]: Member } = {}
-- Studio only, the test panel's (TestPanel): whether it has been used, after which nobody's save is played on, and the
-- camp it last started, which a new director starts too.
local testing = false
local testCamp: TestChecks.Camp? = nil
local notifyEvent: RemoteEvent

-- Helpers ------------------------------------------------------------------------------------

local function tell(player: Player, text: string)
	notifyEvent:FireClient(player, text)
end

-- Camp news, for everyone in it.
local function notify(text: string)
	for player in members do
		tell(player, text)
	end
end

local function setSign(text: string)
	local sign = campModel:FindFirstChild("Sign")
	local ownerLabel = sign and sign:FindFirstChild("OwnerLabel", true)
	if ownerLabel and ownerLabel:IsA("TextLabel") then
		ownerLabel.Text = text
	end
end

-- A body standing on the ground at (x, z), its root centre `lift` (Rigs.lift) above it.
local function standAt(x: number, z: number, lift: number): CFrame
	return CFrame.new(CampBuilder.ground({ x = x, z = z }, lift))
end

-- Layout -------------------------------------------------------------------------------------------------------

-- The dataset site at a point Sites hands out (ACTIVITIES, CABINS).
local function siteAt(point: Point): Site
	for _, site in Sites.all() do
		if site.w > 0 and site.x == point.x and site.z == point.z then
			return site
		end
	end
	error(`no site at {point.x}, {point.z}`)
end

local ACTIVITY_SITES: { [string]: Site } = {}
for id, point in Sites.ACTIVITIES do
	ACTIVITY_SITES[id] = siteAt(point)
end
local CABIN_SITES: { Site } = {}
for slot, point in Sites.CABINS do
	CABIN_SITES[slot] = siteAt(point)
end

-- The walk-in shell CampBuilder builds on a site, if any.
local function shellOf(site: Site): Scale.Building?
	local kind = Sites.shellKind(site.id)
	return if kind then Scale.BUILDINGS[kind] else nil
end

local SHELL_SITES: { Site } = {}
for _, site in Sites.all() do
	if shellOf(site) then
		table.insert(SHELL_SITES, site)
	end
end

-- The unit vector (x, z) a site's door faces: local -Z turned by its yaw.
local function doorFacing(site: Site): (number, number)
	local yaw = site.yaw or 0
	return -math.sin(yaw), -math.cos(yaw)
end

-- The point `out` studs in front of a shell's front wall, `side` studs along the wall from the door's middle.
local function frontOf(site: Site, shell: Scale.Building, out: number, side: number): Point
	local fx, fz = doorFacing(site)
	local reach = shell.depth / 2 + Scale.WALL + out
	return { x = site.x + fx * reach - fz * side, z = site.z + fz * reach + fx * side }
end

-- An open-air site's buy-pad and banner spot, in from its +X and -Z edges.
local function cornerOf(site: Site): Point
	local hx, hz = Sites.halves(site)
	return { x = site.x + hx - OPEN_CORNER[1], z = site.z - hz + OPEN_CORNER[2] }
end

-- Whether a buy pad centred at (x, z) stands wholly on dry ground, level enough that none of it is buried, and off
-- every path and every other site's pad.
local function shorePadFits(x: number, z: number): boolean
	for _, site in Sites.all() do
		local hx, hz = Sites.halves(site)
		if
			site.w > 0
			and not site.water
			and math.abs(x - site.x) < hx + PAD_HALF
			and math.abs(z - site.z) < hz + PAD_HALF
		then
			return false
		end
	end
	local y = Heightmap.height(x, z)
	for dx = -PAD_HALF, PAD_HALF, PAD_HALF do
		for dz = -PAD_HALF, PAD_HALF, PAD_HALF do
			local off = Heightmap.drawn(x + dx, z + dz) - y
			local wet, trodden = Heightmap.water(x + dx, z + dz) ~= nil, Paths.surface(x + dx, z + dz) ~= nil
			if wet or trodden or math.abs(off) > SHORE_PAD_LEVEL then
				return false
			end
		end
	end
	return true
end

-- A water site's buy-pad spot: the nearest fit one beside its for-sale sign on the shore (Decor), never in the lake.
local function shorePad(site: Site): Point
	local sign = Decor.forLot(site.id)
	for reach = SHORE_PAD_OFFSET, SHORE_PAD_REACH, 0.5 do
		for turn = 0, 15 do
			local angle = turn * math.pi / 8
			local x, z = sign.x + reach * math.cos(angle), sign.z + reach * math.sin(angle)
			if shorePadFits(x, z) then
				return { x = x, z = z }
			end
		end
	end
	error(`{site.id}'s buy pad has no level dry ground near its sign`)
end

-- Where an owned open-air activity's banner stands: its corner, or for a water site the shore spot its for-sale
-- sign stood on.
local function bannerSpot(site: Site): Point
	if site.water then
		local sign = Lots.lot(site.id).sign
		return { x = sign.x, z = sign.z }
	end
	return cornerOf(site)
end

local GREEN: Site = (function()
	for _, site in Sites.all() do
		if site.id == "flagpole_green" then
			return site
		end
	end
	error("no flagpole_green site")
end)()
-- Arrivals stop on main street at the green's north edge.
local ARRIVE_AT: Point = { x = GREEN.x + 3, z = GREEN.z + 12 }

-- Whether (x, z) is inside a walk-in shell's pad grown by `margin`.
local function inShell(x: number, z: number, margin: number): boolean
	for _, site in SHELL_SITES do
		local hx, hz = Sites.halves(site)
		if math.abs(x - site.x) <= hx + margin and math.abs(z - site.z) <= hz + margin then
			return true
		end
	end
	return false
end

-- Idle points: the GRID cells on open, dry, flat valley floor within the main street and athletics sites' extent,
-- inside the fence and clear of every walk-in shell.
local WANDER: { Point } = (function()
	local xMin, xMax, zMin, zMax = math.huge, -math.huge, math.huge, -math.huge
	for _, site in Sites.all() do
		if WANDER_STRETCHES[site.stretch] and site.w > 0 then
			local hx, hz = Sites.halves(site)
			xMin, xMax = math.min(xMin, site.x - hx), math.max(xMax, site.x + hx)
			zMin, zMax = math.min(zMin, site.z - hz), math.max(zMax, site.z + hz)
		end
	end
	local out: { Point } = {}
	for x = xMin + GRID / 2, xMax, GRID do
		for z = zMin + GRID / 2, zMax, GRID do
			if Boundary.inside(x, z) and not inShell(x, z, SHELL_MARGIN) and Heightmap.water(x, z) == nil then
				local h = Heightmap.height(x, z)
				if h >= FLOOR_BAND[1] and h <= FLOOR_BAND[2] then
					table.insert(out, { x = x, z = z })
				end
			end
		end
	end
	assert(#out > 0, "no open valley floor to wander")
	return out
end)()

-- A random point of `pool`, jittered within its GRID cell unless the jitter lands in water.
local function pick(pool: { Point }, rng: Random): Point
	local p = pool[rng:NextInteger(1, #pool)]
	local x, z = p.x + rng:NextNumber(-GRID / 2, GRID / 2), p.z + rng:NextNumber(-GRID / 2, GRID / 2)
	return if Heightmap.water(x, z) == nil then { x = x, z = z } else p
end

local function ownedActivities(profile: Profile): { [string]: boolean }
	local owned = {}
	for _, id in profile.activities do
		owned[id] = true
	end
	return owned
end

local function counselorCount(camp: Camp): number
	return camp.profile.counselors + (if camp.player:GetAttribute("HeadCounselor") == true then 1 else 0)
end

local function canHire(camp: Camp): boolean
	local profile = camp.profile
	return Economy.canHire(
		config,
		profile.counselors,
		Economy.capacity(config, profile.cabinLevels),
		camp.player:GetAttribute("HeadCounselor") == true
	)
end

local function multiplier(camp: Camp): number
	return Economy.incomeMultiplier(config, camp.profile.rebirths, camp.player:GetAttribute("Cash2x") == true)
end

-- The income multiplier of a staff member's own save and pass: what their pay is scaled by.
local function ownMultiplier(player: Player, member: Member): number
	return Economy.incomeMultiplier(config, member.own.rebirths, player:GetAttribute("Cash2x") == true)
end

-- Takes `cost` from `profile` (the camp's, or a staff member's own) for `by`, or tells them it's short.
local function spend(profile: Profile, by: Player, cost: number): boolean
	if profile.cash < cost then
		tell(by, `Not enough cash: need {Format.cash(cost)}`)
		return false
	end
	profile.cash -= cost
	return true
end

-- Camper bodies ------------------------------------------------------------------------------

local function setStatus(camper: Camper, status: string)
	camper.model:SetAttribute("Status", status)
end

-- A walk in progress: body-centre points on the ground (WALK_STEP apart along each Routes leg), the point it last
-- passed and how far past it, in studs over the ground plan, and the level direction it turns to on arrival. `swims`
-- marks the points where its feet are under water.
type Walk = { points: { Vector3 }, swims: { [number]: boolean }, leg: number, along: number, face: Vector3? }
-- A raised floor a leg's points stand on where it reaches (Spots.floor of one site): nil off it, on the terrain.
type Floor = (x: number, z: number) -> number?
local walks: { [Walker]: Walk } = {}

local function flatDistance(a: Vector3, b: Vector3): number
	return math.sqrt((b.X - a.X) ^ 2 + (b.Z - a.Z) ^ 2)
end

-- The one place `moving` and `striding` change: the body plays its walk while it moves on foot, and holds its standing
-- pose once it stops, swims or rides a water toy.
local function setMoving(walker: Walker, moving: boolean, onFoot: boolean?)
	walker.moving = moving
	local striding = moving and onFoot ~= false
	if walker.striding ~= striding then
		walker.striding = striding
		Rigs.walking(walker.model, striding)
	end
end

-- Ends a walker's walk where it stands; one Heartbeat step (stepWalks) moves every walker, campers and counselors,
-- so a dropped walk leaves no tween, connection or callback behind.
local function stopWalking(walker: Walker)
	walks[walker] = nil
	setMoving(walker, false)
end

-- Turns the walker where it stands to face the level direction `face`.
local function turnTo(walker: Walker, face: Vector3)
	local at = walker.root.Position
	walker.root.CFrame = CFrame.lookAt(at, at + face)
end

-- Walks the walker from where it stands through `route`'s waypoints after the first (where it stands), its root
-- centre its own `lift` above the ground; `moving` stays true until it arrives. Leg i (route[i] -> route[i + 1])
-- stands on raise[i] where that floor reaches, else on the stairs or the bridge (Treads.height), else on the terrain:
-- only the hops into and out of a standing spot carry a raise. On arrival it turns to `face` when given. A new walk
-- replaces the one in progress (a walker already walking keeps its walk animation playing).
local function walkAlong(walker: Walker, route: { Point }, raise: { [number]: Floor }?, face: Point?)
	walks[walker] = nil
	local turn = if face then Vector3.new(face.x, 0, face.z) else nil
	local points = { walker.root.Position }
	local swims: { [number]: boolean } = {}
	for i = 2, #route do
		local a, b = route[i - 1], route[i]
		local floor = if raise then raise[i - 1] else nil
		local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) / WALK_STEP))
		for k = 1, n do
			local t = k / n
			local x, z = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
			local y = (if floor then floor(x, z) else nil) or Treads.height(x, z)
			table.insert(points, if y then Vector3.new(x, y + walker.lift, z) else standAt(x, z, walker.lift).Position)
			local water = if y then Heightmap.water(x, z) else nil
			if y and water and y < water then
				swims[#points] = true
			end
		end
	end
	if #points < 2 then
		setMoving(walker, false)
		if turn then
			turnTo(walker, turn)
		end
		return
	end
	walks[walker] = { points = points, swims = swims, leg = 1, along = 0, face = turn }
	setMoving(walker, true, not swims[2])
end

-- Walks the walker along the path network (Routes.path) to `target`, through the stop of `siteId` when the
-- destination is a site (see walkAlong).
local function walkTo(walker: Walker, target: Point, siteId: string?)
	local here = walker.root.Position
	walkAlong(walker, Routes.path(here.X, here.Z, target.x, target.z, siteId))
end

-- Moves every walker WALK_SPEED * dt along its walk, facing along the leg it is on.
local function stepWalks(dt: number)
	for walker, w in walks do
		local left = WALK_SPEED * dt
		local a, b = w.points[w.leg], w.points[w.leg + 1]
		local span = flatDistance(a, b)
		while left >= span - w.along do
			left -= span - w.along
			w.leg += 1
			w.along = 0
			if w.leg >= #w.points then
				break
			end
			a, b = w.points[w.leg], w.points[w.leg + 1]
			span = flatDistance(a, b)
		end
		if w.leg >= #w.points then
			walker.root.CFrame = CFrame.new(w.points[#w.points]) * walker.root.CFrame.Rotation
			if w.face then
				turnTo(walker, w.face)
			end
			stopWalking(walker)
		else
			w.along += left
			local at = a:Lerp(b, w.along / span)
			walker.root.CFrame = CFrame.lookAt(at, at + Vector3.new(b.X - a.X, 0, b.Z - a.Z))
			setMoving(walker, true, not w.swims[w.leg + 1])
		end
	end
end

-- Moves every camper on a water toy `dt` along its turn (ToyTrip.at), facing the way it goes; a finished one is back at
-- its waiting spot and joins the queue again.
local function stepRides(dt: number)
	local camp = running
	if not camp then
		return
	end
	for _, camper in camp.campers do
		local ride = camper.ride
		if ride then
			local landing = ride.t < ride.turn.splash and ride.t + dt >= ride.turn.splash
			ride.t += dt
			if landing and camper.spotSite then
				Audio.splash(camper.spotSite)
			end
			local feet, on = ToyTrip.at(ride.turn, ride.t)
			local at = Vector3.new(feet.x, feet.y + camper.lift, feet.z)
			local heading = at - camper.root.Position
			local level = Vector3.new(heading.X, 0, heading.Z)
			camper.root.CFrame = if level.Magnitude > 1e-3
				then CFrame.lookAt(at, at + level)
				else CFrame.new(at) * camper.root.CFrame.Rotation
			setMoving(camper, true, on == "foot")
			if ride.t >= ride.turn.seconds then
				camper.ride = nil
				camper.state = "activity"
				camper.queued = os.clock()
				stopWalking(camper)
			end
		end
	end
end

-- Camper `order`'s body (Shared.Looks, Rigs) standing beside its car at the drop-off, named for the camper, and its
-- root and lift.
-- Prompts and the missing marker hang off the root; the client finds a camper by the invisible "Body" part welded to
-- it, and the name label floats over the head.
local function makeBody(camp: Camp, name: string, order: number): (Model, BasePart, number)
	local model = Rigs.make(Looks.camper(order))
	model.Name = name
	local root = model.PrimaryPart :: BasePart
	local lift = Rigs.lift(model)
	model:PivotTo(standAt(Cars.GET_OUT.x, Cars.GET_OUT.z, lift))
	local body = CampBuilder.part({
		size = Vector3.new(1, 1, 1),
		cframe = root.CFrame,
		color = Color3.new(1, 1, 1),
		collide = false,
		transparency = 1,
		name = "Body",
	}, model)
	body.Anchored = false
	body.CanTouch = false
	body.CanQuery = false
	body.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = body
	weld.Parent = body
	CampBuilder.label(name, model:FindFirstChild("Head") :: BasePart, 1.6, 24)
	model.Parent = camp.model:FindFirstChild("Campers")
	return model, root, lift
end

-- A random idle point on the open valley floor (main street and the athletics meadow).
local function randomIdle(camp: Camp): Point
	return pick(WANDER, camp.rng)
end

-- Where a camper stands at a site (Shared.Spots): rng picks among the spots no other camper holds, or among them all
-- once every one is held.
local function activitySpot(camp: Camp, camper: Camper, siteId: string): Spots.Spot
	local spots = Spots.forSite(siteId)
	assert(#spots > 0, `{siteId} has no standing spots`)
	local held: { [Spots.Spot]: boolean } = {}
	for _, other in camp.campers do
		if other ~= camper and other.spotSite == siteId and other.spot then
			held[other.spot] = true
		end
	end
	local free: { Spots.Spot } = {}
	for _, spot in spots do
		if not held[spot] then
			table.insert(free, spot)
		end
	end
	local pool = if #free > 0 then free else spots
	return pool[camp.rng:NextInteger(1, #pool)]
end

-- The beds of the cabin slot at site `id`, a lodge's by its level; nil where no one sleeps.
local function bedsAt(profile: Profile, id: string): number?
	for slot, sleeps in Economy.slotBeds(config, profile.cabinLevels) do
		if CABIN_SITES[slot].id == id then
			return sleeps
		end
	end
	return nil
end

-- A plan for setOff: the route from a point, the first of its legs that stands on `floor` (where that reaches).
type Plan = (from: Point) -> ({ Point }, number?, Floor?)

-- Along the network to `target`, through the stop of `siteId` when given (Routes.path).
local function network(target: Point, siteId: string?): Plan
	return function(from)
		return Routes.path(from.x, from.z, target.x, target.z, siteId), nil, nil
	end
end

-- Along the network to the site's stop, then (into a walk-in) to its doorway and on by the spot's L to the spot; the
-- hops after the stop stand on the site's floor or deck where they reach it.
local function toSpot(siteId: string, spot: Spots.Spot): Plan
	return function(from)
		local via = spot.via or {}
		local first = via[1] or spot
		local route = Routes.path(from.x, from.z, first.x, first.z, siteId)
		local last = math.max(#route - 1, 1)
		for k = 2, #via do
			table.insert(route, via[k])
		end
		if via[1] then
			table.insert(route, { x = spot.x, z = spot.z })
		end
		local floor: Floor? = if spot.y
			then function(x: number, z: number): number?
				return Spots.floor(siteId, x, z)
			end
			else nil
		return route, last, floor
	end
end

-- Sets the walker going from where it stands, releasing the spot it holds: when it stands on a site's raised floor,
-- whichever site it was heading for, first back out of there by Spots.wayOut (those legs, and the plan's first hop, on
-- the floor where they reach it), then along `plan` from there.
local function setOff(walker: Stander, plan: Plan, face: Point?)
	local here = walker.root.Position
	local route: { Point } = { { x = here.X, z = here.Z } }
	local raise: { [number]: Floor } = {}
	local site = Spots.siteAt(here.X, here.Z)
	local held = if walker.spotSite == site then walker.spot else nil
	walker.spot, walker.spotSite = nil, nil
	if site then
		for _, point in Spots.wayOut(site, here.X, here.Z, held) do
			table.insert(route, point)
		end
		local siteId: string = site
		local floor = function(x: number, z: number): number?
			return Spots.floor(siteId, x, z)
		end
		for i = 1, #route do
			raise[i] = floor
		end
	end
	local rest, from, floor = plan(route[#route])
	local offset = #route - 1
	for i = 2, #rest do
		table.insert(route, rest[i])
	end
	if from and floor then
		for i = from, #rest - 1 do
			raise[offset + i] = floor
		end
	end
	walkAlong(walker, route, raise, face)
end

local function clearMissing(camper: Camper)
	if camper.prompt then
		camper.prompt:Destroy()
		camper.prompt = nil
	end
	if camper.marker then
		camper.marker:Destroy()
		camper.marker = nil
	end
	camper.reason = nil
	camper.model:SetAttribute("Missing", false)
	camper.model:SetAttribute("Reason", nil)
end

-- Says who brought the camper back, and pays a staff member's bonus into their own save.
local function thank(camper: Camper, by: Player)
	local member = members[by]
	if member and Team.roleOf(roles, by.UserId) == "staff" then
		local bonus = Team.rescueBonus(roles, Team.DEFAULT, by.UserId, ownMultiplier(by, member))
		member.own.cash += bonus
		notify(`{by.DisplayName} brought {camper.name} back`)
		tell(by, `{camper.name} is back at camp: +{Format.cash(bonus)} for you`)
	else
		notify(`{camper.name} is back at camp`)
	end
end

local function rescue(camper: Camper, by: Player)
	clearMissing(camper)
	camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
	camper.mood = Fights.calm(camper.mood)
	-- "returning" skips the boundary check until the camper is back inside the fence.
	camper.state = "returning"
	camper.restless = 0
	setStatus(camper, "Heading back to camp")
	walkTo(camper, MissingRules.RESCUE_TO)
	thank(camper, by)
end

-- Puts a hold prompt on the camper for anyone running the camp, from within reach (checked here too, since the
-- prompt's own range is client-side), and only while the camper is still `state`. Replaces any prompt it had.
local function crewPrompt(camper: Camper, action: string, state: CamperState, act: (by: Player) -> ())
	if camper.prompt then
		camper.prompt:Destroy()
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = camper.name
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = MissingRules.RESCUE_RANGE
	prompt.RequiresLineOfSight = false
	prompt.Parent = camper.root
	prompt.Triggered:Connect(function(by: Player)
		if Team.roleOf(roles, by.UserId) == nil or camper.state ~= state then
			return
		end
		local character = by.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if
			hrp
			and hrp:IsA("BasePart")
			and MissingRules.canRescue((hrp.Position - camper.root.Position).Magnitude, MissingRules.RESCUE_RANGE + 4)
		then
			act(by)
		end
	end)
	camper.prompt = prompt
end

-- A straying camper past the fence: marked, flagged, counted and told, with "Bring back" in place of "Call back". It
-- keeps walking to its hideout.
local function goMissing(camper: Camper)
	local reason: MissingRules.Reason = camper.reason or "wandered"
	camper.state = "missing"
	camper.model:SetAttribute("Missing", true)
	camper.model:SetAttribute("Reason", reason)
	setStatus(camper, if reason == "wandered" then "Missing: wandered off" else "Missing: unhappy")

	local marker = Instance.new("BillboardGui")
	marker.Name = "MissingMarker"
	marker.AlwaysOnTop = true
	marker.Size = UDim2.fromOffset(36, 36)
	marker.StudsOffset = Vector3.new(0, 5, 0)
	marker.Parent = camper.root
	local icon = Instance.new("TextLabel")
	icon.Size = UDim2.fromScale(1, 1)
	icon.BackgroundColor3 = Color3.fromRGB(231, 76, 60)
	icon.TextColor3 = Color3.new(1, 1, 1)
	icon.Font = Enum.Font.FredokaOne
	icon.TextScaled = true
	icon.Text = "!"
	icon.Parent = marker
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = icon
	camper.marker = marker

	crewPrompt(camper, "Bring back", "missing", function(by)
		rescue(camper, by)
	end)

	notify(if reason == "wandered" then `{camper.name} wandered off!` else `{camper.name} is unhappy and ran off!`)
end

-- A new camper at the drop-off, with bed number `bed` for its stay.
local function spawnCamper(camp: Camp, bed: number)
	camp.nextOrder += 1
	local used: { [string]: boolean } = {}
	for _, other in camp.campers do
		used[other.name] = true
	end
	local name = CamperNames.pick(CAMPER_NAMES, used, camp.rng:NextNumber())
	local model, root, lift = makeBody(camp, name, camp.nextOrder)
	local camper: Camper = {
		id = tostring(camp.nextOrder),
		name = name,
		order = camp.nextOrder,
		model = model,
		root = root,
		lift = lift,
		needs = Needs.full(),
		state = "arriving",
		moving = false,
		striding = false,
		activityId = nil,
		activityLeft = 0,
		stayLeft = camp.rng:NextNumber(STAY_SECONDS[1], STAY_SECONDS[2]),
		bed = bed,
		bunk = nil,
		bell = nil,
		reason = nil,
		prompt = nil,
		marker = nil,
		restless = 0,
		spot = nil,
		spotSite = nil,
		mood = Fights.START,
		coolLeft = 0,
		fight = nil,
		watches = nil,
		kerb = nil,
		waited = 0,
		queued = 0,
	}
	model:SetAttribute("Missing", false)
	model:SetAttribute("Mood", camper.mood)
	setStatus(camper, "Arriving")
	table.insert(camp.campers, camper)
	walkTo(camper, ARRIVE_AT, GREEN.id)
end

-- Takes the camper out of any fight it is in or watches (defined with the fights, below).
local leaveFight: (camp: Camp, camper: Camper) -> ()

-- The lowest bed number no camper has; nil while every bed is taken.
local function freeBed(camp: Camp): number?
	local taken: { [number]: boolean } = {}
	for _, camper in camp.campers do
		taken[camper.bed] = true
	end
	return Timetable.freeBed(taken, Economy.slotBeds(config, camp.profile.cabinLevels), BED_STRIDE)
end

-- Lays the camper, standing by its bunk, down in it: flat on its back, head to the bunk's head. A player lying there
-- is got up, and the bunk offers no one else its prompt until the camper is up (Furnishings.reserve).
local function lieDown(camper: Camper, bunk: Spots.Bunk)
	local top = Vector3.new(bunk.x, bunk.y, bunk.z)
	Furnishings.reserve(top, true)
	camper.state = "asleep"
	camper.root.CFrame = Furnishings.lying(top, Vector3.new(bunk.head.x, 0, bunk.head.z))
end

-- Stands a sleeping camper back up beside its bunk; every way out of "asleep" starts here. Nothing to do for any
-- other camper.
local function getUp(camper: Camper)
	local bunk = camper.bunk
	if camper.state ~= "asleep" or not bunk then
		return
	end
	Furnishings.reserve(Vector3.new(bunk.x, bunk.y, bunk.z), false)
	local stand = bunk.stand
	local y = stand.y or Heightmap.height(stand.x, stand.z)
	camper.root.CFrame = CFrame.new(stand.x, y + camper.lift, stand.z)
	camper.state = "idle"
	camper.bunk = nil
end

local function removeCamper(camp: Camp, camper: Camper)
	leaveFight(camp, camper)
	getUp(camper)
	stopWalking(camper)
	camper.ride = nil
	camper.spot, camper.spotSite = nil, nil
	camper.model:Destroy()
	local index = table.find(camp.campers, camper)
	if index then
		table.remove(camp.campers, index)
	end
end

-- What the owned activities offer a camper now, itself not counted among their heads.
local function places(camp: Camp, camper: Camper): { Timetable.Place }
	local owned = ownedActivities(camp.profile)
	local out: { Timetable.Place } = {}
	for _, activity in Economy.ACTIVITIES do
		if owned[activity.id] then
			local heads = 0
			for _, other in camp.campers do
				if other ~= camper and other.activityId == activity.id then
					heads += 1
				end
			end
			table.insert(out, {
				id = activity.id,
				need = activity.need,
				heads = heads,
				room = #Spots.forSite(ACTIVITY_SITES[activity.id].id),
			})
		end
	end
	return out
end

-- Sends the camper where the block of the day has it go (Timetable.goal): from its bunk once it is up, from an
-- activity when its time there is over, from anywhere at the bell. One already at or on its way to the place for the
-- whole block (breakfast, from wake-up on) carries on, and one at a water toy's site that is to go there again stays,
-- in the queue if it was.
local function nextStop(camp: Camp, camper: Camper)
	getUp(camper)
	camper.bell = nil
	local goal = Timetable.goal(camp.block, camper.needs, places(camp, camper), camp.rng:NextNumber())
	local stay = goal.seconds or math.huge
	if
		goal.id
		and goal.id == camper.activityId
		and (
			(stay == math.huge and (camper.state == "walking" or camper.state == "activity"))
			or (camper.state == "activity" and ToyMotion.BY_SITE[ACTIVITY_SITES[goal.id].id] ~= nil)
		)
	then
		camper.activityLeft = stay
		return
	end
	camper.activityId, camper.activityLeft, camper.bunk = goal.id, stay, nil
	if goal.kind == "bed" then
		local slot, place = Timetable.bunk(camper.bed, BED_STRIDE)
		local siteId = CABIN_SITES[slot].id
		local bunk = Spots.bunks(siteId, bedsAt(camp.profile, siteId))[place]
		camper.state = "walking"
		camper.bunk = bunk
		setStatus(camper, "Going to bed")
		setOff(camper, toSpot(siteId, bunk.stand), nil)
		camper.spot, camper.spotSite = bunk.stand, siteId
	elseif goal.id then
		local activity = Economy.activity(goal.id)
		local siteId = ACTIVITY_SITES[goal.id].id
		local spot = activitySpot(camp, camper, siteId)
		camper.state = "walking"
		setStatus(camper, `Going to {if activity then activity.name else goal.id}`)
		setOff(camper, toSpot(siteId, spot), spot.facing)
		camper.spot, camper.spotSite = spot, siteId
	else
		camper.state = "idle"
		setStatus(camper, goal.why or "")
		setOff(camper, network(randomIdle(camp)))
	end
end

-- Sends the next rider up each water toy that has room at the foot of its climb: of the campers waiting there, the one
-- that has queued longest. Riders take a site's boards in turn.
local function boardToys(camp: Camp)
	for siteId, motions in ToyMotion.BY_SITE do
		local first: Camper? = nil
		for _, camper in camp.campers do
			local spot = camper.spot
			if camper.state == "activity" and camper.spotSite == siteId and spot and ToyTrip.queues(siteId, spot.x) then
				if not first or camper.queued < first.queued then
					first = camper
				end
			end
		end
		if first then
			local toy = camp.toys[siteId] or { clear = 0, turns = 0 }
			local spot = first.spot :: Spots.Spot
			local turn = ToyTrip.turn(siteId, spot, toy.turns % #motions + 1, WALK_SPEED)
			local now = os.clock()
			if now + turn.foot >= toy.clear then
				camp.toys[siteId] = { clear = now + ToyTrip.clears(turn), turns = toy.turns + 1 }
				first.state = "riding"
				first.ride = { turn = turn, t = 0 }
			end
		end
	end
end

-- A straying camper called back before it got out: topped up and calm, on to its next stop. No penalty, and the
-- notice and bonus of a rescue. One already past the fence, not yet counted missing, is brought back as if it were:
-- sent to its next stop from out there, it could stray again at the next tick.
local function callBack(camp: Camp, camper: Camper, by: Player)
	local at = camper.root.Position
	if MissingRules.isOutside(at.X, at.Z) then
		rescue(camper, by)
		return
	end
	clearMissing(camper)
	camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
	camper.mood = Fights.calm(camper.mood)
	camper.restless = 0
	nextStop(camp, camper)
	thank(camper, by)
end

-- Sets the camper walking out to a random hideout (HidingSpots, MissingRules.walkOut), its status left as it was:
-- nothing shows until it is outside (tickCamp). Whoever catches it on the way can "Call back".
local function stray(camp: Camp, camper: Camper, reason: MissingRules.Reason)
	getUp(camper)
	camper.state = "straying"
	camper.activityId = nil
	camper.reason = reason
	local hideouts = HidingSpots.spots()
	local hideout = hideouts[camp.rng:NextInteger(1, #hideouts)]
	setOff(camper, function(from)
		return MissingRules.walkOut(from.x, from.z, hideout), nil, nil
	end)
	crewPrompt(camper, "Call back", "straying", function(by)
		callBack(camp, camper, by)
	end)
end

-- Fights (Shared.Fights) -----------------------------------------------------------------------------------------

local fightsFolder: Folder

local function setFightState(camper: Camper, state: Fights.FightState?)
	camper.model:SetAttribute("FightState", state)
end

-- Ends the fight: its sign, dust and prompt go, its counselor goes back to its beat and its watchers on to their next
-- stop. The fighters are the caller's to move on; their `fight` is cleared here.
local function endFight(camp: Camp, fight: Fight)
	local index = table.find(camp.fights, fight)
	if index then
		table.remove(camp.fights, index)
	end
	fight.anchor:Destroy()
	for _, camper in { fight.a, fight.b } do
		if camper.fight == fight then
			camper.fight = nil
			setFightState(camper, nil)
		end
	end
	local counselor = fight.counselor
	if counselor and counselor.fight == fight then
		counselor.fight = nil
		-- Back on its beat: at the next patrol it walks on to its next stop.
		counselor.standLeft = 0
		counselor.at = ""
	end
	for _, watcher in fight.watchers do
		if watcher.watches == fight then
			watcher.watches = nil
			if watcher.state == "watching" then
				nextStop(camp, watcher)
			end
		end
	end
end

-- Sends the camper to a free standing spot at `siteId` to cool off for `seconds`; then it rejoins (tickCamp).
local function coolOff(camp: Camp, camper: Camper, seconds: number, siteId: string)
	camper.state = "coolingOff"
	camper.activityId = nil
	camper.coolLeft = seconds
	camper.restless = 0
	setFightState(camper, "coolingOff")
	setStatus(camper, `Cooling off at the {Seasons.siteName(siteId)}`)
	local spot = activitySpot(camp, camper, siteId)
	setOff(camper, toSpot(siteId, spot), spot.facing)
	camper.spot, camper.spotSite = spot, siteId
end

-- A fight broken up by `by` (a player's name, or a counselor): both calmed and sent to cool off (Fights.breakUp).
local function breakUpFight(camp: Camp, fight: Fight, by: string)
	local a, b = fight.a, fight.b
	local result = Fights.breakUp(a.mood, b.mood)
	a.mood, b.mood = result.moodA, result.moodB
	endFight(camp, fight)
	coolOff(camp, a, result.coolLeft, result.site)
	coolOff(camp, b, result.coolLeft, result.site)
	notify(`{by} broke up {a.name} and {b.name}'s fight`)
end

-- A fight left too long: the stormer (Fights.stormer) strays towards the boundary like any camper (MissingRules),
-- the other cools off.
local function stormOff(camp: Camp, fight: Fight)
	local a, b = fight.a, fight.b
	local id = Fights.stormer({ id = a.id, mood = a.mood }, { id = b.id, mood = b.mood })
	local stormer = if id == a.id then a else b
	local other = if stormer == a then b else a
	endFight(camp, fight)
	other.mood = Fights.calm(other.mood)
	coolOff(camp, other, Fights.COOL_OFF, Fights.COOL_OFF_SITE)
	setStatus(stormer, "Storming off")
	stray(camp, stormer, "unhappy")
	notify(`{stormer.name} stormed off after a fight!`)
end

-- Steps the walker to (x, z) at the ground height it stands on now, turning to `face` (a fighter on a raised floor
-- stays on it; one on the stairs or the bridge follows them).
local function standTo(walker: Walker, x: number, z: number, face: Point)
	local here = walker.root.Position
	local y = here.Y - walker.lift
	local level: Floor = function(px: number, pz: number): number?
		return Treads.height(px, pz) or y
	end
	walkAlong(walker, { { x = here.X, z = here.Z }, { x = x, z = z } }, { [1] = level }, face)
end

-- The fighters face each other across the centre, one shoved back each tick, the other the next. A shove that would put
-- one off the deck, stairs or bridge they fight on leaves it where it is. Each shove lands with a thud, by turns lower
-- and higher.
local function shove(fight: Fight)
	local pa, pb = fight.a.root.Position, fight.b.root.Position
	local dx, dz = pb.X - pa.X, pb.Z - pa.Z
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 1e-3 then
		dx, dz, d = 1, 0, 1
	end
	dx, dz = dx / d, dz / d
	fight.shoved = not fight.shoved
	local reachA = if fight.shoved then SHOVE_REACH else FIGHT_GAP
	local reachB = if fight.shoved then FIGHT_GAP else SHOVE_REACH
	local deck = Spots.siteAt(fight.x, fight.z)
	local onTreads = Treads.height(fight.x, fight.z) ~= nil
	local function put(fighter: Camper, x: number, z: number, face: Point)
		if (deck and Spots.siteAt(x, z) ~= deck) or (onTreads and not Treads.height(x, z)) then
			local at = fighter.root.Position
			x, z = at.X, at.Z
		end
		standTo(fighter, x, z, face)
	end
	put(fight.a, fight.x - dx * reachA, fight.z - dz * reachA, { x = dx, z = dz })
	put(fight.b, fight.x + dx * reachB, fight.z + dz * reachB, { x = -dx, z = -dz })
	fight.thud.PlaybackSpeed = if fight.shoved then 0.8 else 1
	fight.thud:Play()
end

-- The fight's anchor at its centre: a "Fight!" sign readable from about 150 studs, a dust cloud, and the "Break up"
-- prompt any player with a role in the camp may use from within reach (checked here too, as in crewPrompt).
local function fightAnchor(camp: Camp, fight: Fight)
	local anchor = fight.anchor
	local sign = Instance.new("BillboardGui")
	sign.Name = "FightSign"
	sign.AlwaysOnTop = true
	-- Studs plus pixels: it grows up close and stays legible far off.
	sign.Size = UDim2.new(6, 60, 2, 24)
	sign.StudsOffset = Vector3.new(0, 7, 0)
	sign.MaxDistance = FIGHT_SIGN_DISTANCE
	sign.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(231, 76, 60)
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Text = "Fight!"
	label.Parent = sign
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = label

	local dust = Instance.new("ParticleEmitter")
	dust.Name = "Dust"
	dust.Color = ColorSequence.new(Color3.fromRGB(196, 170, 130))
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 3) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	dust.Lifetime = NumberRange.new(0.6, 1.2)
	dust.Speed = NumberRange.new(2, 5)
	dust.SpreadAngle = Vector2.new(60, 60)
	dust.Rate = 15
	dust.Parent = anchor

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Break up"
	prompt.ObjectText = `{fight.a.name} and {fight.b.name}`
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = MissingRules.RESCUE_RANGE
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor
	prompt.Triggered:Connect(function(by: Player)
		if running ~= camp or not table.find(camp.fights, fight) or Team.roleOf(roles, by.UserId) == nil then
			return
		end
		local character = by.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if
			hrp
			and hrp:IsA("BasePart")
			and MissingRules.canRescue((hrp.Position - anchor.Position).Magnitude, MissingRules.RESCUE_RANGE + 4)
		then
			breakUpFight(camp, fight, by.DisplayName)
		end
	end)
end

-- Idle and walking campers within WATCH_RADIUS gather round to watch, the nearest first, up to WATCHERS_PER_FIGHT. One
-- that would cross water, a deck, a shell or the side of the stairs or the bridge to get there watches from where it
-- stands.
local function gather(camp: Camp, fight: Fight)
	local room = WATCHERS_PER_FIGHT
	for _, watcher in fight.watchers do
		if watcher.watches == fight and watcher.state == "watching" then
			room -= 1
		end
	end
	if room <= 0 then
		return
	end
	local near: { { camper: Camper, d: number } } = {}
	for _, camper in camp.campers do
		local p = camper.root.Position
		if Fights.canWatch(camper.state) and not camper.watches and not ToyTrip.onLane(p.X, p.Z) then
			local d = (p.X - fight.x) ^ 2 + (p.Z - fight.z) ^ 2
			if d <= Fights.WATCH_RADIUS ^ 2 then
				table.insert(near, { camper = camper, d = d })
			end
		end
	end
	table.sort(near, function(l, r)
		return l.d < r.d
	end)
	for i = 1, math.min(#near, room) do
		local camper = near[i].camper
		local p = camper.root.Position
		local gx, gz = Fights.gatherAt(fight.x, fight.z, p.X, p.Z)
		camper.state = "watching"
		camper.activityId = nil
		camper.watches = fight
		setStatus(camper, "Watching a fight")
		if Spots.openHop(p.X, p.Z, gx, gz) then
			setOff(camper, function(from)
				return { from, { x = gx, z = gz } }, nil, nil
			end, { x = fight.x - gx, z = fight.z - gz })
		else
			stopWalking(camper)
			turnTo(camper, Vector3.new(fight.x - p.X, 0, fight.z - p.Z))
		end
		table.insert(fight.watchers, camper)
	end
end

-- Sends the nearest counselor not already at a fight, when none of the camp's is on its way to this one: beside it on
-- open ground, the stairs or the bridge, to the standing spot by it on a raised floor.
local function sendCounselor(camp: Camp, fight: Fight)
	local sent = fight.counselor
	if sent and table.find(camp.counselors, sent) then
		return
	end
	fight.counselor = nil
	local best: Counselor? = nil
	local bestD = math.huge
	for _, counselor in camp.counselors do
		if not counselor.fight then
			local p = counselor.root.Position
			local d = (p.X - fight.x) ^ 2 + (p.Z - fight.z) ^ 2
			if d < bestD then
				best, bestD = counselor, d
			end
		end
	end
	if best then
		best.fight = fight
		fight.counselor = best
		local site = Spots.siteAt(fight.x, fight.z)
		if site then
			local beds = bedsAt(camp.profile, site)
			local spot = Spots.beside(site, fight.x, fight.z, Fights.GATHER_RING, Fights.COUNSELOR_RANGE, beds)
			setOff(best, toSpot(site, spot), { x = fight.x - spot.x, z = fight.z - spot.z })
			best.spot, best.spotSite = spot, site
		else
			local p = best.root.Position
			local gx, gz = Spots.openBeside(fight.x, fight.z, p.X, p.Z, Fights.GATHER_RING)
			setOff(best, network({ x = gx, z = gz }), { x = fight.x - gx, z = fight.z - gz })
		end
	end
end

-- Campers `a` and `b` start fighting: both stop where they are and square up at their midpoint, the sign, dust and
-- prompt go up, watchers gather and the nearest free counselor heads over.
local function startFight(camp: Camp, a: Camper, b: Camper)
	local pa, pb = a.root.Position, b.root.Position
	local x, z = (pa.X + pb.X) / 2, (pa.Z + pb.Z) / 2
	local site = Spots.siteAt(x, z)
	local floor = if site then Spots.floor(site, x, z) else Treads.height(x, z)
	local anchor = CampBuilder.part({
		size = Vector3.new(1, 1, 1),
		cframe = if floor then CFrame.new(x, floor + 0.5, z) else CFrame.new(CampBuilder.ground({ x = x, z = z }, 0.5)),
		color = Color3.new(1, 1, 1),
		collide = false,
		transparency = 1,
		name = `Fight {a.name} {b.name}`,
	}, fightsFolder)
	local thud = Instance.new("Sound")
	thud.Name = "Thud"
	thud.SoundId = SHOVE_SOUND
	thud.Volume = 1
	thud.RollOffMode = Enum.RollOffMode.InverseTapered
	thud.RollOffMinDistance = 25
	thud.RollOffMaxDistance = FIGHT_SIGN_DISTANCE
	thud.Parent = anchor
	local fight: Fight = {
		a = a,
		b = b,
		elapsed = 0,
		nearFor = 0,
		x = x,
		z = z,
		anchor = anchor,
		thud = thud,
		watchers = {},
		counselor = nil,
		shoved = false,
	}
	table.insert(camp.fights, fight)
	for _, camper in { a, b } do
		local other = if camper == a then b else a
		local watched = camper.watches
		if watched then
			camper.watches = nil
			local index = table.find(watched.watchers, camper)
			if index then
				table.remove(watched.watchers, index)
			end
		end
		stopWalking(camper)
		camper.state = "fighting"
		camper.activityId = nil
		camper.fight = fight
		setFightState(camper, "fighting")
		setStatus(camper, `Squaring up to {other.name}`)
	end
	shove(fight)
	fightAnchor(camp, fight)
	gather(camp, fight)
	sendCounselor(camp, fight)
	notify(`{a.name} and {b.name} are fighting!`)
end

leaveFight = function(camp: Camp, camper: Camper)
	local watched = camper.watches
	if watched then
		camper.watches = nil
		local index = table.find(watched.watchers, camper)
		if index then
			table.remove(watched.watchers, index)
		end
	end
	local fight = camper.fight
	if fight then
		local other = if fight.a == camper then fight.b else fight.a
		endFight(camp, fight)
		if other.state == "fighting" then
			other.mood = Fights.calm(other.mood)
			nextStop(camp, other)
		end
	end
end

-- Starts at most one fight a tick: the pair Fights.pair picks among the free campers, within the camp's cap.
local function pairUp(camp: Camp)
	local records: { Fights.Camper } = {}
	local byId: { [string]: Camper } = {}
	for _, camper in camp.campers do
		local p = camper.root.Position
		-- Nobody fights on the swim out to a toy.
		local busy = not Fights.canFight(camper.state) or ToyTrip.onLane(p.X, p.Z)
		table.insert(records, { id = camper.id, x = p.X, z = p.Z, mood = camper.mood, busy = busy })
		byId[camper.id] = camper
	end
	local idA, idB = Fights.pair(records, #camp.fights)
	if idA and idB then
		startFight(camp, byId[idA], byId[idB])
	end
end

-- Runs every fight `dt` on: a counselor near long enough breaks it up, one left to STORM_OFF_AT ends with a camper
-- storming off; otherwise the fighters shove, watchers gather and a counselor is on its way. Returns the stars the
-- running fights cost (Fights.penalty, summed).
local function tickFights(camp: Camp, dt: number): number
	local counselors: { Point } = {}
	for _, counselor in camp.counselors do
		table.insert(counselors, { x = counselor.root.Position.X, z = counselor.root.Position.Z })
	end
	for i = #camp.fights, 1, -1 do
		local fight = camp.fights[i]
		fight.elapsed += dt
		local broken
		fight.nearFor, broken = Fights.counselorStep(fight.nearFor, dt, { x = fight.x, z = fight.z }, counselors)
		if broken then
			breakUpFight(camp, fight, "A counselor")
		elseif Fights.stage(fight.elapsed) == "stormOff" then
			stormOff(camp, fight)
		else
			shove(fight)
			gather(camp, fight)
			sendCounselor(camp, fight)
		end
	end
	local penalty = 0
	for _, fight in camp.fights do
		penalty += Fights.penalty(fight.elapsed)
	end
	return penalty
end

-- The camper's mood `dt` on (Fights.step), shown on its model; Studio only, a DebugMood = n attribute sets it first.
local function stepMood(camper: Camper, dt: number, conditions: Fights.Conditions)
	local forced = camper.model:GetAttribute("DebugMood")
	if type(forced) == "number" and RunService:IsStudio() then
		camper.model:SetAttribute("DebugMood", nil)
		camper.mood = math.clamp(forced, 0, Fights.MAX)
	end
	camper.mood = Fights.step(camper.mood, dt, conditions)
	camper.model:SetAttribute("Mood", math.round(camper.mood * 100) / 100)
end

-- Camp structures ----------------------------------------------------------------------------

local refreshStructures: (camp: Camp) -> ()

local function pad(
	folder: Instance,
	at: Point,
	title: string,
	action: string,
	onBuy: (by: Player) -> (), -- checks who may (asSpender, asDirector)
	hold: number?,
	detail: string? -- more lines under the title, on a wider label
)
	local part = CampBuilder.part({
		size = Vector3.new(2 * PAD_HALF, 0.6, 2 * PAD_HALF),
		cframe = CFrame.new(CampBuilder.ground(at, 0.3)),
		color = Color3.fromRGB(46, 204, 113),
		material = Enum.Material.Neon,
		name = "BuyPad",
	}, folder)
	if detail then
		CampBuilder.label(`{title}\n{detail}`, part, 6, 150, 420)
	else
		CampBuilder.label(title, part, 3, 44)
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = title
	prompt.HoldDuration = hold or 0.3
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	prompt.Triggered:Connect(onBuy)
end

local NEED_COLORS: { [string]: Color3 } = {
	food = Color3.fromRGB(230, 126, 34),
	rest = Color3.fromRGB(52, 152, 219),
	fun = Color3.fromRGB(155, 89, 182),
}
local CABIN_COLOR = Color3.fromRGB(46, 204, 113)

-- What an owned walk-in building adds: a slim colour band on the lintel over the door, outside the wall
-- and walked through, so the door and the room stay clear.
local function doorBand(folder: Instance, site: Site, shell: Scale.Building, color: Color3)
	local door = Scale.doorSize(shell.door or "single")
	local fx, fz = doorFacing(site)
	local face = shell.depth / 2 + Scale.WALL + BAND_DEPTH / 2
	local x, z = site.x + fx * face, site.z + fz * face
	-- The shell's floor is its site's flat pad; the band is a slim lintel just over the door.
	local y = CampBuilder.ground(site).Y + door.height + BAND_LIFT
	CampBuilder.part({
		size = Vector3.new(door.width + 2, BAND_HEIGHT, BAND_DEPTH),
		cframe = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x + fx, y, z + fz)),
		color = color,
		material = Enum.Material.SmoothPlastic,
		collide = false,
		name = "DoorBand",
	}, folder)
	-- No label on the band: the building carries its own name sign (CampBuilder).
end

-- What an owned open-air activity adds beside CampBuilder's props: a banner on a pole at its corner (a water site's
-- on the shore, bannerSpot), walked through, and a lit fire in the campfire ring's pit.
local function openBanner(folder: Instance, site: Site, color: Color3, lit: boolean)
	local corner = bannerSpot(site)
	local foot = CampBuilder.ground(corner)
	CampBuilder.part({
		size = Vector3.new(0.4, BANNER_POLE + BANNER_ROOT, 0.4),
		cframe = CFrame.new(foot + Vector3.new(0, (BANNER_POLE - BANNER_ROOT) / 2, 0)),
		color = Color3.fromRGB(120, 81, 45),
		material = Enum.Material.Wood,
		collide = false,
		name = "BannerPole",
	}, folder)
	CampBuilder.part({
		size = Vector3.new(0.2, 2, 3),
		cframe = CFrame.new(foot + Vector3.new(0, BANNER_POLE - 1.2, 1.7)),
		color = color,
		material = Enum.Material.Fabric,
		collide = false,
		name = "Banner",
	}, folder)
	-- The site carries its own name sign (CampBuilder); the banner is only the flag.
	if lit then
		local flame = CampBuilder.part({
			size = Vector3.new(1.6, 2.4, 1.6),
			cframe = CFrame.new(CampBuilder.ground(site, 1.6)),
			color = Color3.fromRGB(255, 150, 40),
			material = Enum.Material.Neon,
			collide = false,
			name = "Flame",
		}, folder)
		local light = Instance.new("PointLight")
		light.Color = flame.Color
		light.Range = 20
		light.Parent = flame
	end
end

-- An unbuilt activity's buy pad: in front of a walk-in building's door, beside a water site's for-sale sign on the
-- shore, or at an open-air site's corner.
local function activityPad(id: string): Point
	local site = ACTIVITY_SITES[id]
	local shell = shellOf(site)
	if shell then
		return frontOf(site, shell, PAD_STANDOFF, 0)
	end
	return if site.water then shorePad(site) else cornerOf(site)
end

local function buildActivity(folder: Instance, activity: Economy.Activity)
	local site = ACTIVITY_SITES[activity.id]
	local shell = shellOf(site)
	if shell then
		doorBand(folder, site, shell, NEED_COLORS[activity.need])
	else
		openBanner(folder, site, NEED_COLORS[activity.need], activity.id == "campfire")
	end
end

-- An owned cabin slot's lodge or cabin shell gets its band.
local function buildCabin(folder: Instance, site: Site)
	local shell = shellOf(site) :: Scale.Building
	doorBand(folder, site, shell, CABIN_COLOR)
end

-- What each purchasable site shows now: BUILT (with its beds, a lodge or cabin), LOCKED (nothing), or the text of the
-- lot it shows.
local BUILT = "\0built"
local LOCKED = "\0locked"
local shownSites: { [string]: string } = {}

-- Stands every player whose feet the ground has just come back over on top of it.
local function liftOut(filled: (Vector3) -> boolean)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and humanoid and root and root:IsA("BasePart") then
			-- `filled` first: a client says where its character is, and there is no ground at NaN or infinity to read.
			local at = root.Position
			if filled(at) then
				local up = Heightmap.drawn(at.X, at.Z) + humanoid.HipHeight + root.Size.Y / 2 - at.Y
				if up > 0 then
					character:PivotTo(character:GetPivot() + Vector3.new(0, up, 0))
				end
			end
		end
	end
end

-- Moves every player a rebuilt lodge has walled in, or put a bunk on, into its aisle (Spots.makeRoom).
local function makeRoom(id: string, beds: number)
	local characters: { Model }, at: { Spots.Position } = {}, {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and root and root:IsA("BasePart") then
			table.insert(characters, character)
			table.insert(at, { x = root.Position.X, y = root.Position.Y, z = root.Position.Z })
		end
	end
	for i, to in Spots.makeRoom(id, beds, at) do
		local character, from = characters[i], at[i]
		character:PivotTo(character:GetPivot() + Vector3.new(to.x - from.x, 0, to.z - from.z))
	end
end

-- The one code path for every purchasable site (Lots.PURCHASABLE): owned by `profile` -> its shell, pavilion or
-- props, built the moment it changes hands; unowned in a tier the season has not opened -> nothing at all (no
-- outline, no sign); otherwise its lot, priced where it can be bought now. Load, purchase, New Season and a director
-- leaving (profile nil: a first season's camp) all come through here; an unchanged site is left alone. A lodge that
-- went up a level is rebuilt round its sleepers: its first bunks stand where they did, the campers' still taken
-- (Furnishings.reserve).
local function showSites(profile: Profile?)
	local folder = campModel:FindFirstChild("Sites") :: Folder
	local rebirths = if profile then profile.rebirths else 0
	local owned: { [string]: boolean } = {}
	local beds: { [string]: number } = {}
	local prices: { [string]: number } = {}
	local have = if profile then ownedActivities(profile) else {}
	for _, activity in Economy.ACTIVITIES do
		local id = ACTIVITY_SITES[activity.id].id
		if have[activity.id] then
			owned[id] = true
		else
			prices[id] = activity.cost
		end
	end
	if profile then
		local cabins = #profile.cabinLevels
		for slot, sleeps in Economy.slotBeds(config, profile.cabinLevels) do
			local id = CABIN_SITES[slot].id
			owned[id], beds[id] = true, sleeps
		end
		local nextSlot = CABIN_SITES[cabins + 1]
		if nextSlot and Economy.canAddCabin(config, cabins, rebirths) then
			prices[nextSlot.id] = Economy.cabinCost(config, cabins)
		end
	end
	for _, id in Lots.PURCHASABLE do
		local locked = not owned[id] and not Seasons.open(id, rebirths)
		local lot = if owned[id] or locked then nil else Lots.lot(id, prices[id])
		local want = if lot then lot.text elseif locked then LOCKED else `{BUILT}{beds[id] or ""}`
		if shownSites[id] ~= want then
			local old = folder:FindFirstChild(id)
			if old then
				old:Destroy()
			end
			if lot then
				CampBuilder.lot(lot, folder)
			elseif not locked then
				CampBuilder.site(id, folder, beds[id])
				if beds[id] then
					makeRoom(id, beds[id])
				end
			end
			shownSites[id] = want
		end
	end
	liftOut(TerrainBuilder.refill())
end

-- Counselors ------------------------------------------------------------------------------------------------------

-- The sites counselors patrol (Patrol.beat): the fixed camp's green, office and washhouse, every owned activity and
-- every built cabin.
local function openSites(profile: Profile): { string }
	local open = { GREEN.id, "camp_office", "washhouse" }
	for id in ownedActivities(profile) do
		local site = ACTIVITY_SITES[id]
		if site then
			table.insert(open, site.id)
		end
	end
	for slot in profile.cabinLevels do
		table.insert(open, CABIN_SITES[slot].id)
	end
	return open
end

-- A new counselor at the green's stop, in the counselor's look in `outfit` (Shared.Looks, Rigs), moved by the walk
-- stepper.
local function makeCounselor(index: number, outfit: string): Counselor
	local model = Rigs.make(Looks.counselor(index, false, outfit))
	model.Name = `Counselor {index}`
	local root = model.PrimaryPart :: BasePart
	local lift = Rigs.lift(model)
	local green = Routes.stop(GREEN.id)
	model:PivotTo(standAt(green.x, green.z, lift))
	model.Parent = campModel:FindFirstChild("Counselors")
	return {
		model = model,
		root = root,
		lift = lift,
		moving = false,
		striding = false,
		at = GREEN.id,
		step = 0,
		standLeft = 0,
		fight = nil,
		spot = nil,
		spotSite = nil,
	}
end

local function dismissCounselor(counselor: Counselor)
	stopWalking(counselor)
	counselor.model:Destroy()
end

local function dismissCounselors(camp: Camp)
	for i = #camp.counselors, 1, -1 do
		dismissCounselor(table.remove(camp.counselors, i) :: Counselor)
	end
end

-- The outfits the director owns, the ones whose game pass Roblox says they own included (MarketService's attributes).
local function ownedOutfits(camp: Camp): Outfits.Owned
	return Outfits.owned(camp.profile.outfits, camp.profile.rebirths, function(pass)
		return camp.player:GetAttribute(passAttributes[pass]) == true
	end)
end

local function wornOutfit(camp: Camp): string
	return Outfits.wearing(ownedOutfits(camp), camp.profile.outfit)
end

-- Hires or dismisses counselors (from the last) to match counselorCount; counselor 1 carries the "Head Counselor"
-- label and the head counselor's shade of the outfit while the director has it. Every counselor wears the director's
-- outfit (Outfits.wearing). Counselors already walking are left alone.
local function syncCounselors(camp: Camp)
	local total = counselorCount(camp)
	local outfit = wornOutfit(camp)
	while #camp.counselors > total do
		dismissCounselor(table.remove(camp.counselors) :: Counselor)
	end
	while #camp.counselors < total do
		table.insert(camp.counselors, makeCounselor(#camp.counselors + 1, outfit))
	end
	local first = camp.counselors[1]
	if first then
		local label = first.root:FindFirstChild("HeadLabel")
		local wanted = camp.player:GetAttribute("HeadCounselor") == true
		if wanted and not label then
			local text = CampBuilder.label("Head Counselor", first.root, 4, 24)
			local gui = text.Parent :: BillboardGui
			gui.Name = "HeadLabel"
			Rigs.dress(first.model, Looks.counselor(1, true, outfit))
		elseif label and not wanted then
			label:Destroy()
			Rigs.dress(first.model, Looks.counselor(1, false, outfit))
		end
	end
end

-- Tells every client the worn outfit and every owned one (free and season-earned included), in shop order.
local function showOutfits(camp: Camp)
	campState:SetAttribute("Outfit", wornOutfit(camp))
	campState:SetAttribute("Outfits", table.concat(Outfits.ownedIds(ownedOutfits(camp)), ","))
end

-- Re-dresses every counselor in the worn outfit (counselor 1 in the head shade while it carries the label), after a
-- wear change, a purchase or an answer about a pass.
local function dressCounselors(camp: Camp)
	local outfit = wornOutfit(camp)
	for index, counselor in camp.counselors do
		local isHead = index == 1 and counselor.root:FindFirstChild("HeadLabel") ~= nil
		Rigs.dress(counselor.model, Looks.counselor(index, isHead, outfit))
	end
	showOutfits(camp)
end

-- Each counselor that has stood its time at a stop walks the trails to the next stop of its beat; one sent to a fight
-- stays there until it ends.
local function patrol(camp: Camp, dt: number)
	local open = openSites(camp.profile)
	local total = #camp.counselors
	for index, counselor in camp.counselors do
		if not counselor.moving and not counselor.fight then
			counselor.standLeft -= dt
			if counselor.standLeft <= 0 then
				local beat = Patrol.beat(index, total, open)
				local nextId = beat[counselor.step % #beat + 1]
				counselor.step += 1
				counselor.standLeft = camp.rng:NextNumber(COUNSELOR_STAND[1], COUNSELOR_STAND[2])
				if nextId ~= counselor.at then
					counselor.at = nextId
					setOff(counselor, network(Routes.stop(nextId), nextId))
				end
			end
		end
	end
end

-- Buys the cabin in slot `slot`, the next one. Any number may arrive from the client; one for a slot already bought (a
-- second tap, or two people at once) does nothing, and so with a lodge's level and a counselor.
local function buyCabin(camp: Camp, by: Player, slot: number)
	local profile = camp.profile
	local cabins = #profile.cabinLevels
	if slot ~= cabins + 1 then
		return
	end
	if not Economy.canAddCabin(config, cabins, profile.rebirths) then
		local nextSlot = Seasons.CABIN_SLOTS[cabins + 1]
		if cabins < config.maxCabins and nextSlot then
			tell(by, `{Seasons.siteName(nextSlot)} opens in Season {Seasons.tierOf(nextSlot)}`)
		else
			tell(by, "Your camp has every cabin it can fit")
		end
		return
	end
	if spend(camp.profile, by, Economy.cabinCost(config, cabins)) then
		table.insert(profile.cabinLevels, 1)
		refreshStructures(camp)
	end
end

-- Raises the lodge in cabin slot `slot` to level `level`, its next.
local function upgradeLodge(camp: Camp, by: Player, slot: number, level: number)
	local levels = camp.profile.cabinLevels
	if levels[slot] == nil or level ~= levels[slot] + 1 then
		return
	end
	if not Economy.canUpgrade(config, levels, slot, camp.profile.rebirths) then
		tell(by, "That lodge can't be upgraded now")
		return
	end
	if spend(camp.profile, by, Economy.upgradeCost(config, levels[slot])) then
		levels[slot] += 1
		refreshStructures(camp)
	end
end

-- Hires counselor number `number` (the Head Counselor's not counted), the next.
local function hireCounselor(camp: Camp, by: Player, number: number)
	if number ~= camp.profile.counselors + 1 then
		return
	end
	if not canHire(camp) then
		tell(by, "Your counselors already watch every bed")
		return
	end
	if spend(camp.profile, by, Economy.counselorCost(config, camp.profile.counselors, camp.profile.rebirths)) then
		camp.profile.counselors += 1
		refreshStructures(camp)
	end
end

local function buyActivity(camp: Camp, by: Player, id: string)
	local activity = Economy.activity(id)
	if not activity then
		return
	end
	local ok, why = Economy.canBuyActivity(camp.profile, id)
	if not ok then
		if why == "locked" then
			tell(by, `{activity.name} opens in Season {Seasons.tierOf(Sites.activitySite(id) :: string)}`)
		elseif why == "owned" then
			tell(by, `You already have the {activity.name}`)
		elseif why == "cash" then
			tell(by, `Not enough cash: need {Format.cash(activity.cost)}`)
		end
		return
	end
	if spend(camp.profile, by, activity.cost) then
		table.insert(camp.profile.activities, id)
		notify(`Built the {activity.name}`)
		refreshStructures(camp)
	end
end

-- A cash outfit (Shared.Outfits): bought, saved with the profile and worn at once. Season and Robux outfits are
-- never bought here (a Robux one is a game pass, see outfitBought).
local function buyOutfit(camp: Camp, by: Player, id: string)
	local profile = camp.profile
	local ok, why = Outfits.canBuy(profile.cash, ownedOutfits(camp), id)
	local entry = Outfits.get(id)
	local how = entry and entry.how
	if not ok or not entry or not how or how.kind ~= "cash" then
		local refusal = Outfits.refusal(id, why)
		if refusal then
			tell(by, refusal)
		end
		return
	end
	if spend(camp.profile, by, how.price) then
		profile.outfits = Outfits.grant(profile.outfits, id)
		profile.outfit = id
		dressCounselors(camp)
		tell(by, `Bought {entry.name}: your counselors wear it now`)
	end
end

-- Puts every counselor in an owned outfit.
local function wearOutfit(camp: Camp, id: string)
	local profile = camp.profile
	local entry = Outfits.get(id)
	if not entry or not Outfits.canWear(ownedOutfits(camp), id) then
		return
	end
	if wornOutfit(camp) == id then
		return
	end
	profile.outfit = id
	dressCounselors(camp)
	tell(camp.player, `Your counselors now wear {entry.name}`)
end

-- Whether the player owns the Trail Runner pass and the Trail Shoes (Shared.Speed), from the server's attributes.
local function footwear(player: Player): (boolean, boolean)
	return player:GetAttribute(passAttributes.trailRunner) == true, player:GetAttribute("TrailShoes") == true
end

-- The Trail Shoes: the player's own, kept through New Season. The director pays with the camp's cash and staff with
-- their own. The attribute puts them on (applySpeed). While Roblox hasn't said whether they own the faster pass, there
-- are none to buy.
local function buyShoes(camp: Camp, by: Player)
	local member = members[by]
	if not member then
		return
	end
	if Products.isEnabled(Products.gamePasses.trailRunner) and by:GetAttribute(passAttributes.trailRunner) == nil then
		tell(by, "Checking your game passes: try again in a moment")
		return
	end
	local profile = if by == camp.player then camp.profile else member.own
	local ok, why = Speed.canBuyShoes(Speed.DEFAULT, profile.cash, footwear(by))
	if ok or why == "cash" then
		if spend(profile, by, Speed.DEFAULT.shoesCost) then
			profile.trailShoes = true
			by:SetAttribute("TrailShoes", true)
			tell(by, "Trail Shoes on: you walk faster")
		end
	elseif why == "pass" then
		tell(by, "Trail Runner is already faster than Trail Shoes")
	else
		tell(by, "You already have Trail Shoes")
	end
end

-- Gives the season that just ended to the staff who earned it (Team.endSeason), in their own saves.
local function shareSeason(earned: { number })
	for _, userId in earned do
		local player = Players:GetPlayerByUserId(userId)
		local member = if player then members[player] else nil
		if player and member then
			SaveData.earnSeason(member.own)
			local season = Seasons.season(member.own.rebirths)
			local kept = if player:GetAttribute("Saving") then "" else ", for this session only"
			tell(player, `You earned this season too: your own camp is now in Season {season}{kept}`)
			if CampService.onRebirth then
				CampService.onRebirth(player)
			end
		end
	end
end

local function rebirth(camp: Camp, by: Player)
	local cost = Economy.rebirthCost(config, camp.profile.rebirths)
	if camp.profile.cash < cost then
		tell(by, `A new season needs {Format.cash(cost)}`)
		return
	end
	if not Economy.canStartSeason(config, camp.profile) then
		tell(
			by,
			`Buy the {Seasons.andList(
				Seasons.siteNames(
					Seasons.unbought(camp.profile.rebirths, #camp.profile.cabinLevels, camp.profile.activities)
				)
			)} first`
		)
		return
	end
	-- The camp rebuilds from its starting buildings; the new season's tier appears with the rest (showSites).
	-- Both season clocks end together, so an error in the rebuild can't carry the old times into the new season.
	SaveData.applyRebirth(camp.profile, config.startingCabins, config.startingCash)
	local earned = Team.endSeason(roles, Team.DEFAULT)
	for i = #camp.campers, 1, -1 do
		removeCamper(camp, camp.campers[i])
	end
	dismissCounselors(camp)
	-- The cars on the road go with the campers: they were coming to the old camp.
	camp.queue, camp.traffic = ArrivalQueue.new(ArrivalQueue.DEFAULT), Cars.new()
	refreshStructures(camp)
	-- A season outfit may have just been earned.
	showOutfits(camp)
	local season = Seasons.season(camp.profile.rebirths)
	local opened = Seasons.TIERS[season]
	local news = if opened
		then `Now open: {Seasons.andList(Seasons.siteNames(opened.sites))}`
		else "Nothing new opens: every building is open"
	notify(`Season {season} begins: income x{multiplier(camp)}. {news}`)
	shareSeason(earned)
	if CampService.onRebirth then
		CampService.onRebirth(camp.player)
	end
end

-- Runs a purchase unless `by` made another a moment ago.
local function guarded(by: Player, action: () -> ())
	local member = members[by]
	local now = os.clock()
	if not member or now - member.lastAction < ACTION_COOLDOWN then
		return
	end
	member.lastAction = now
	action()
end

-- Runs a purchase from the camp's cash if `by` may spend it now, else tells them why not.
local function asSpender(by: Player, action: () -> ())
	guarded(by, function()
		if Team.canSpend(roles, by.UserId) then
			action()
		else
			tell(by, "The director hasn't let staff spend the camp's cash")
		end
	end)
end

-- Runs what only the director may do, however staff may spend: the New Season and the counselors' outfit.
local function asDirector(by: Player, action: () -> ())
	guarded(by, function()
		if Team.roleOf(roles, by.UserId) == "director" then
			action()
		else
			tell(by, "Only the director can do that")
		end
	end)
end

refreshStructures = function(camp: Camp)
	showSites(camp.profile)
	local dynamic = camp.model:FindFirstChild("Dynamic") :: Folder
	dynamic:ClearAllChildren()

	local levels = camp.profile.cabinLevels
	local rebirths = camp.profile.rebirths
	for slot, level in levels do
		local site = CABIN_SITES[slot]
		buildCabin(dynamic, site)
		if Economy.canUpgrade(config, levels, slot, rebirths) then
			pad(
				dynamic,
				frontOf(site, shellOf(site) :: Scale.Building, PAD_STANDOFF, UPGRADE_PAD_SIDE),
				`{site.name} level {level + 1} {Format.cash(Economy.upgradeCost(config, level))}`,
				"Upgrade",
				function(by)
					asSpender(by, function()
						upgradeLodge(camp, by, slot, level + 1)
					end)
				end
			)
		end
	end

	local owned = ownedActivities(camp.profile)
	for _, activity in Economy.ACTIVITIES do
		if owned[activity.id] then
			buildActivity(dynamic, activity)
		elseif Seasons.open(ACTIVITY_SITES[activity.id].id, rebirths) then
			pad(dynamic, activityPad(activity.id), `{activity.name} {Format.cash(activity.cost)}`, "Build", function(by)
				asSpender(by, function()
					buyActivity(camp, by, activity.id)
				end)
			end)
		end
	end

	syncCounselors(camp)

	-- The cabin pad stands at the next cabin slot's door while that slot is open this season; else no pad.
	if Economy.canAddCabin(config, #levels, rebirths) then
		local slot = CABIN_SITES[#levels + 1]
		pad(
			dynamic,
			frontOf(slot, shellOf(slot) :: Scale.Building, PAD_STANDOFF, 0),
			`{slot.name} {Format.cash(Economy.cabinCost(config, #levels))}`,
			"Buy",
			function(by)
				asSpender(by, function()
					buyCabin(camp, by, #levels + 1)
				end)
			end
		)
	end
	if canHire(camp) then
		pad(
			dynamic,
			Sites.PADS.counselor,
			`Counselor {Format.cash(Economy.counselorCost(config, camp.profile.counselors, camp.profile.rebirths))}`,
			"Hire",
			function(by)
				asSpender(by, function()
					hireCounselor(camp, by, camp.profile.counselors + 1)
				end)
			end
		)
	end
	-- The season pad and the HUD's shop (CampState's SeasonPlan) say the same: this season, what of its tier is still
	-- unbought, and what the next one opens.
	local plan = Seasons.plan(camp.profile.rebirths, #levels, camp.profile.activities)
	campState:SetAttribute("SeasonPlan", plan)
	pad(
		dynamic,
		Sites.PADS.rebirth,
		`New Season {Format.cash(Economy.rebirthCost(config, camp.profile.rebirths))}`,
		"Start (resets camp)",
		function(by)
			asDirector(by, function()
				rebirth(camp, by)
			end)
		end,
		2, -- a long hold, because a new season wipes the camp
		plan
	)

	setSign(`Camp {camp.player.DisplayName}`)
end

-- Simulation ---------------------------------------------------------------------------------

-- A camper at the kerb faces the drive.
local TO_CARS: Point = { x = 0, z = 1 }

-- Where the camper waits at the kerb for its ride: the first spot no other camper going home has, or the last once
-- all are taken.
local function kerbSpot(camp: Camp, camper: Camper): Point
	local taken: { [number]: boolean } = {}
	for _, other in camp.campers do
		if other ~= camper and other.kerb then
			taken[other.kerb] = true
		end
	end
	local spot = 1
	while taken[spot] and spot < #Cars.KERB do
		spot += 1
	end
	camper.kerb = spot
	return Cars.KERB[spot]
end

-- Moves the cars. One that reaches the stop lets its camper out, who pays the fee and takes a bed, or picks up
-- those that have waited longest at the kerb, as many as it seats.
local function stepCars(dt: number)
	local camp = running
	if not camp then
		CarModels.show({}, campModel)
		return
	end
	local riders: { Camper } = {}
	for _, camper in camp.campers do
		if camper.state == "leaving" and not camper.moving then
			camper.waited += dt
			table.insert(riders, camper)
		end
	end
	table.sort(riders, function(a: Camper, b: Camper): boolean
		return if a.waited == b.waited then a.order < b.order else a.waited > b.waited
	end)
	for _, car in Cars.step(camp.traffic, dt, #riders) do
		if car.lane == "arrivals" then
			local bed = freeBed(camp)
			if bed then
				spawnCamper(camp, bed)
				camp.profile.cash += Economy.fee(config, camp.stars, multiplier(camp))
			end
		else
			for _ = 1, math.min(Cars.SEATS, #riders) do
				local rider = table.remove(riders, 1) :: Camper
				rider.state = "boarding"
				walkAlong(rider, { { x = rider.root.Position.X, z = rider.root.Position.Z }, Cars.GET_OUT })
			end
		end
	end
	CarModels.show(camp.traffic.cars, campModel)
end

local function setStat(player: Player, name: string, value: number)
	local leaderstats = player:FindFirstChild("leaderstats")
	local stat = leaderstats and leaderstats:FindFirstChild(name)
	if stat and (stat:IsA("IntValue") or stat:IsA("NumberValue")) then
		stat.Value = value
	end
end

-- Runs the season's clock into the director's save, and pays staff for their time into their own.
local function runTeam(camp: Camp, dt: number)
	Team.tick(roles, dt)
	SaveData.setSeasonTimes(camp.profile, roles.seasonSeconds, roles.staffSeconds)
	for player, member in members do
		player:SetAttribute("CashPack", CampService.cashPackAmount(player))
		if player ~= camp.player then
			local boost = ownMultiplier(player, member)
			member.own.cash += Team.pay(roles, Team.DEFAULT, player.UserId, dt, boost)
			local cash = math.floor(member.own.cash)
			player:SetAttribute("OwnCash", cash)
			player:SetAttribute("PayPerMinute", Team.DEFAULT.payPerSecond * 60 * boost)
			setStat(player, "Cash", cash)
		end
	end
end

-- Shows every client the camp's figures, and the leaderboard the director's cash and stars.
local function publish(camp: Camp)
	local profile = camp.profile
	local cash, stars = math.floor(profile.cash), Rating.halfStars(camp.stars)
	campState:SetAttribute("Cash", cash)
	campState:SetAttribute("IncomePerMinute", camp.income)
	campState:SetAttribute("Multiplier", multiplier(camp))
	campState:SetAttribute("Stars", stars)
	campState:SetAttribute("Campers", #camp.campers)
	campState:SetAttribute("Waiting", camp.queue.waiting)
	campState:SetAttribute("Missing", camp.missing)
	campState:SetAttribute("Capacity", Economy.capacity(config, profile.cabinLevels))
	campState:SetAttribute("CabinLevels", table.concat(profile.cabinLevels, ","))
	campState:SetAttribute("Counselors", profile.counselors)
	campState:SetAttribute("CanHire", canHire(camp))
	campState:SetAttribute("Rebirths", profile.rebirths)
	campState:SetAttribute("Activities", table.concat(profile.activities, ","))
	showOutfits(camp)
	setStat(camp.player, "Cash", cash)
	setStat(camp.player, "Stars", stars)
end

-- The activity sounds: how many campers are at each.
local function hearCampers(camp: Camp, dt: number)
	local here: { [string]: number } = {}
	for _, camper in camp.campers do
		if camper.state == "activity" and camper.activityId then
			here[camper.activityId] = (here[camper.activityId] or 0) + 1
		end
	end
	Audio.step(here, dt)
end

local function tickCamp(camp: Camp, dt: number)
	local profile = camp.profile
	local boost = multiplier(camp)
	local capacity = Economy.capacity(config, profile.cabinLevels)

	-- The bell: every camper answers it in its own time.
	local block = DayClock.now().block.id
	if block ~= camp.block then
		camp.block = block
		for _, camper in camp.campers do
			camper.bell = camp.rng:NextNumber(0, BELL_DELAY)
		end
	end

	-- Campers turn up all the time and wait on the road while no bed is free; a car on its way in has one. A step
	-- takes one car at most, so a road too full for another lets none in.
	local free = math.max(capacity - #camp.campers - Cars.arriving(camp.traffic), 0)
	local enters
	camp.queue, enters = ArrivalQueue.step(
		ArrivalQueue.DEFAULT,
		camp.queue,
		dt,
		Rating.arrivalInterval(camp.stars),
		if Cars.canEnter(camp.traffic) then free else 0
	)
	Cars.follow(camp.traffic, camp.queue, enters)

	-- Counselors watch the earliest arrivals who are still in camp and not slipping away.
	local order = {}
	for _, camper in camp.campers do
		local state = camper.state
		if state ~= "missing" and state ~= "leaving" and state ~= "boarding" and state ~= "straying" then
			table.insert(order, camper.id)
		end
	end
	local watched = MissingRules.supervised(order, MissingRules.slots(counselorCount(camp), config.counselorSupervises))
	-- Campers near a running fight lose mood watching it (Fights.watching).
	local centres: { Point } = {}
	for _, fight in camp.fights do
		table.insert(centres, { x = fight.x, z = fight.z })
	end

	local offered = Fights.offered(ownedActivities(camp.profile), Economy.ACTIVITIES)

	local present, missing, happiness = 0, 0, 0
	for i = #camp.campers, 1, -1 do
		local camper = camp.campers[i]
		if camper.state == "missing" then
			missing += 1
		elseif camper.state == "leaving" then
			if not camper.moving then
				setStatus(camper, "Waiting for a ride")
			end
		elseif camper.state == "boarding" then
			if not camper.moving then
				removeCamper(camp, camper)
			end
		elseif camper.state == "straying" then
			-- Still counted as in camp, with no penalty, until it is past the fence.
			local at = camper.root.Position
			if MissingRules.stage(at.X, at.Z) == "outside" then
				goMissing(camper)
				missing += 1
			else
				present += 1
				happiness += Needs.happiness(camper.needs)
			end
		elseif camper.state == "fighting" then
			-- Held by its fight: no next stop, no wandering off, no going home until it is over. Its mood holds too:
			-- breaking it up sets it.
			camper.needs = Needs.drain(camper.needs, dt, nil)
			present += 1
			happiness += Needs.happiness(camper.needs)
		elseif camper.state == "coolingOff" then
			-- Looked after at the camp office: needs and mood hold, the clock runs once it is there, and it rejoins
			-- topped up, so it neither fights again at once nor strays for a need the fight ran out.
			present += 1
			happiness += Needs.happiness(camper.needs)
			if not camper.moving then
				camper.coolLeft -= dt
			end
			if camper.coolLeft <= 0 then
				camper.coolLeft = 0
				camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
				setFightState(camper, nil)
				nextStop(camp, camper)
			end
		else
			local supervised = watched[camper.id] == true
			-- A turn on a water toy is part of the visit, and nothing takes a camper off it before it is back out.
			local riding = camper.state == "riding"
			-- The need where it is fills: a sleeper's is rest.
			local activity = if (camper.state == "activity" or riding) and camper.activityId
				then Economy.activity(camper.activityId)
				else nil
			local need: Needs.NeedName? = if camper.state == "asleep"
				then "rest"
				elseif activity then activity.need
				else nil
			camper.needs = Needs.drain(camper.needs, dt, need)
			if need then
				camper.needs = Needs.fill(camper.needs, need, Needs.FILL_RATE * dt)
			end
			if supervised and Needs.isDepleted(camper.needs) then
				camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
			end
			local at = camper.root.Position
			stepMood(camper, dt, {
				at = need,
				needs = camper.needs,
				offered = offered,
				supervised = supervised,
				watching = Fights.watching(at.X, at.Z, centres),
			})

			local returning = camper.state == "returning"
			if returning and not camper.moving then
				camper.state = "idle"
			end
			local reason = if returning or riding
				then nil
				else MissingRules.check({
					depleted = Needs.isDepleted(camper.needs),
					x = camper.root.Position.X,
					z = camper.root.Position.Z,
					supervised = supervised,
				})
			-- It holds on the walk back from a rescue, on a water toy and in a fight, which nobody leaves half way.
			if not returning and not riding then
				camper.restless =
					MissingRules.restless(camper.restless, dt, camper.mood, supervised, camper.state == "asleep")
				if not reason and MissingRules.leaves(camper.restless) then
					reason = MissingRules.reason(camper.mood)
				end
			end
			-- Studio only: a camper model's DebugWander = true sends it straying on the next tick.
			if
				not reason
				and not riding
				and camper.model:GetAttribute("DebugWander") == true
				and RunService:IsStudio()
			then
				camper.model:SetAttribute("DebugWander", nil)
				reason = "wandered"
			end

			camper.stayLeft -= dt
			if reason then
				stray(camp, camper, reason)
				present += 1
				happiness += Needs.happiness(camper.needs)
			elseif not riding and Timetable.goesHome(camper.stayLeft, camp.block) then
				getUp(camper)
				camper.state = "leaving"
				camper.activityId = nil
				setStatus(camper, "Going home")
				setOff(camper, network(kerbSpot(camp, camper)), TO_CARS)
			else
				present += 1
				happiness += Needs.happiness(camper.needs)
				local state = camper.state
				if camper.bell then
					camper.bell -= dt
				end
				-- An arriving, returning or watching camper hears the bell once it is done; its next stop is the block's.
				local rung = camper.bell ~= nil
					and camper.bell <= 0
					and (state == "walking" or state == "activity" or state == "idle" or state == "asleep")
				local bound = if camper.activityId then Economy.activity(camper.activityId) else nil
				local answers = rung and Timetable.answersBell(if bound then bound.need else nil, camper.needs)
				local waiting = (state == "idle" or state == "arriving") and not camper.moving
				if answers or waiting then
					nextStop(camp, camper)
				elseif state == "walking" and not camper.moving then
					if camper.bunk then
						lieDown(camper, camper.bunk)
						setStatus(camper, "Asleep")
					else
						camper.state = "activity"
						camper.queued = os.clock()
						setStatus(camper, `At {if bound then bound.name else "camp"}`)
					end
				elseif state == "activity" or riding then
					camper.activityLeft -= dt
					if camper.activityLeft <= 0 and not riding then
						nextStop(camp, camper)
					end
				end
			end
		end
		camper.model:SetAttribute("Feeling", Timetable.feeling(camper.needs))
	end

	boardToys(camp)
	local penalty = tickFights(camp, dt)
	pairUp(camp)
	hearCampers(camp, dt)

	camp.stars = Rating.stars({
		penalty = penalty,
		happiness = if present > 0 then happiness / present else 1,
		present = present,
		missing = missing,
		activitiesOwned = #profile.activities,
		activitiesTotal = Seasons.activitiesTotal(profile.rebirths, ownedActivities(profile)),
	})
	profile.cash += Economy.tuitionPerSecond(config, present, camp.stars, boost) * dt

	camp.income = Economy.incomePerMinute(config, present, camp.stars, boost)
	camp.missing = missing
	runTeam(camp, dt)
	publish(camp)

	patrol(camp, dt)
end

-- Roles and the camp's lifecycle ---------------------------------------------------------------

local function directorName(): string
	local id = Team.director(roles)
	local director = if id then Players:GetPlayerByUserId(id) else nil
	return if director then director.DisplayName else ""
end

-- Tells every client who directs the camp, who is on staff (user ids, longest here first) and whether they may spend,
-- and every player their own role.
local function updateRoles()
	campState:SetAttribute("Director", directorName())
	campState:SetAttribute("Staff", table.concat(Team.staff(roles), ","))
	campState:SetAttribute("StaffCanSpend", roles.staffCanSpend)
	for player in members do
		player:SetAttribute("Role", Team.roleOf(roles, player.UserId))
	end
end

-- The director's "Staff can spend" switch.
local function letStaffSpend(by: Player, on: boolean)
	if roles.staffCanSpend == on then
		return
	end
	Team.setStaffCanSpend(roles, by.UserId, on)
	updateRoles()
	notify(if on then "Staff can now spend the camp's cash" else "Only the director can spend the camp's cash now")
end

-- DebugSeason's camp: a copy of the profile at season `season` owning only the starting buildings, as if it had just
-- begun that season. The saved profile is never touched.
local function seasonCamp(profile: Profile, season: number): Profile
	local copy = table.clone(profile)
	SaveData.applyRebirth(copy, config.startingCabins, config.startingCash)
	copy.rebirths = season - 1
	return copy
end

-- Opens the camp for its director: structures, the sign and the season under way in their save.
local function startCamp(player: Player, member: Member)
	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats and not leaderstats:FindFirstChild("Stars") then
		local stars = Instance.new("NumberValue")
		stars.Name = "Stars"
		stars.Parent = leaderstats
	end
	for _, name in { "OwnCash", "PayPerMinute" } do
		player:SetAttribute(name, nil) -- staff only (runTeam)
	end

	local profile = member.profile
	if debugSeason then
		profile = seasonCamp(profile, debugSeason)
	end
	if debugFullCamp then
		profile = TestChecks.fullCamp(profile)
	end
	if testCamp then
		profile = TestChecks.profile(member.profile, testCamp)
	end
	local camp: Camp = {
		player = player,
		profile = profile,
		model = campModel,
		campers = {},
		nextOrder = 0,
		queue = ArrivalQueue.new(ArrivalQueue.DEFAULT),
		traffic = Cars.new(),
		stars = 3,
		income = 0,
		missing = 0,
		rng = Random.new(),
		counselors = {},
		fights = {},
		toys = {},
		block = DayClock.now().block.id,
	}
	running = camp
	Team.startSeason(roles, profile.seasonSeconds, SaveData.staffTimes(profile))
	refreshStructures(camp)
	publish(camp)
end

-- Tears the director's camp down to a free camp.
local function stopCamp(camp: Camp)
	running = nil
	for i = #camp.campers, 1, -1 do
		removeCamper(camp, camp.campers[i])
	end
	dismissCounselors(camp)
	Audio.step({}, 0)
	local dynamic = campModel:FindFirstChild("Dynamic")
	if dynamic then
		dynamic:ClearAllChildren()
	end
	showSites(nil)
	setSign("Free camp")
end

-- Hands the camp to the next director in join order, skipping anyone who is no longer opened.
local function promote(userId: number?)
	while userId do
		local heir = Players:GetPlayerByUserId(userId)
		local member = if heir then members[heir] else nil
		if heir and member then
			startCamp(heir, member)
			for player in members do
				local news = if player == heir
					then if heir:GetAttribute("Saving")
						then "you now run the camp, from your own save"
						else "you now run the camp, a new one that won't be saved"
					else `{heir.DisplayName} now runs the camp`
				tell(player, `The director left: {news}`)
			end
			return
		end
		userId = Team.leave(roles, userId)
	end
end

-- Every player spawns (and respawns) at the camp spawn, facing -Z up main street into the camp.
local function sendHome(character: Model)
	task.defer(function()
		local at = CampBuilder.ground(Sites.SPAWN, 4)
		character:PivotTo(CFrame.lookAt(at, at - Vector3.zAxis))
	end)
end

-- Sets the walking speed of the player's character for the pass and shoes they own.
local function applySpeed(player: Player)
	local character = player.Character
	local humanoid = character and character:WaitForChild("Humanoid", 5)
	if humanoid and humanoid:IsA("Humanoid") then
		humanoid.WalkSpeed = Speed.walkSpeed(Speed.DEFAULT, footwear(player))
	end
end

-- Public API ---------------------------------------------------------------------------------

-- Whether a purchase can be granted to the player: they are in, and playing on their save (not so once the test panel is
-- in use).
function CampService.isReady(player: Player): boolean
	return members[player] ~= nil and not testing
end

-- What a Cash Pack pays the player: by their own save, whether they direct the camp or work at it.
function CampService.cashPackAmount(player: Player): number
	local member = assert(members[player], "the player's save is not open yet")
	return Economy.cashPackAmount(config, member.own.cabinLevels, ownMultiplier(player, member))
end

function CampService.notify(player: Player, text: string)
	if members[player] then
		tell(player, text)
	end
end

-- `player` just bought the game pass of outfit `id`: it becomes their pick, worn at once if they run the camp (a Studio
-- debug camp runs on a copy of the profile, so the copy takes the pick too). Before their save has loaded there is no
-- pick to set: they own the outfit and put it on from the shop.
function CampService.outfitBought(player: Player, id: string)
	local member = members[player]
	local entry = Outfits.get(id)
	if not member or not entry then
		return
	end
	member.profile.outfit = id
	local camp = running
	if camp and camp.player == player then
		camp.profile.outfit = id
		dressCounselors(camp)
		tell(player, `{entry.name}: your counselors wear it now`)
	else
		tell(player, `{entry.name} is yours: your counselors wear it when you run the camp`)
	end
end

-- One counselor rig per outfit under ReplicatedStorage.OutfitPreviews (named by outfit id, root at the origin, never
-- in the workspace), cloned by the client's shop into its preview viewport; client code can't build rigs.
local function buildOutfitPreviews()
	local folder = Instance.new("Folder")
	folder.Name = "OutfitPreviews"
	for _, outfit in Outfits.CATALOG do
		local model = Rigs.make(Looks.counselor(1, false, outfit.id))
		model.Name = outfit.id
		model.Parent = folder
	end
	folder.Parent = ReplicatedStorage
end

-- The test panel (TestPanel), Studio only -----------------------------------------------------------------------------
-- `testing` is never true on a live server, so there each of these does nothing, whoever calls it.

-- From now on everyone here plays on a copy of their save, so nothing done after it is kept.
function CampService.leaveSaves()
	if not RunService:IsStudio() or testing then
		return
	end
	testing = true
	local camp = running
	for player, member in members do
		local save = member.profile
		member.profile = TestChecks.copy(save)
		member.own = if member.own == save then member.profile else TestChecks.copy(member.own)
		player:SetAttribute("Saving", false)
		if camp and camp.player == player then
			camp.profile = if camp.profile == save then member.profile else TestChecks.copy(camp.profile)
		end
	end
end

-- Starts the director's camp over as `which`, its beds filled within seconds.
function CampService.testCamp(which: TestChecks.Camp)
	local old = running
	local member = if old then members[old.player] else nil
	if not testing or not old or not member then
		return
	end
	testCamp = which
	stopCamp(old)
	startCamp(old.player, member)
	local camp = running :: Camp
	task.spawn(function()
		-- A few a second: building every camper in one frame would stall the server.
		local bed = freeBed(camp)
		while running == camp and bed do
			spawnCamper(camp, bed)
			task.wait(TEST_SPAWN_GAP)
			bed = freeBed(camp)
		end
		if which == "cars" then
			camp.queue.waiting = #Sites.CAR_QUEUE
		end
	end)
end

-- Whether the camp has this activity built.
function CampService.testOwns(activity: string): boolean
	return running ~= nil and ownedActivities(running.profile)[activity] == true
end

-- How many campers are walking now.
function CampService.testWalking(): number
	local count = 0
	for _, camper in if running then running.campers else {} do
		if camper.moving then
			count += 1
		end
	end
	return count
end

-- The campers up and about in camp, nearest `from` first.
local function freeCampers(camp: Camp, from: Vector3): { Camper }
	local out: { Camper } = {}
	for _, camper in camp.campers do
		local at = camper.root.Position
		if Fights.canFight(camper.state) and not ToyTrip.onLane(at.X, at.Z) then
			table.insert(out, camper)
		end
	end
	table.sort(out, function(a: Camper, b: Camper): boolean
		return (a.root.Position - from).Magnitude < (b.root.Position - from).Magnitude
	end)
	return out
end

-- Where to stand two campers for a fight in front of `at`, or the nearest way round it that is open: dry, inside the
-- fence, and in the same place (a building, a court or neither) as `at`.
local function openBeside(at: CFrame): (Vector3?, Vector3?)
	local here = Spots.siteAt(at.Position.X, at.Position.Z)
	local function floorAt(p: Vector3): Vector3?
		if Spots.siteAt(p.X, p.Z) ~= here or MissingRules.isOutside(p.X, p.Z) then
			return nil
		end
		local floor = (if here then Spots.floor(here, p.X, p.Z) else nil) or Treads.height(p.X, p.Z)
		if not floor and Heightmap.water(p.X, p.Z) then
			return nil
		end
		return Vector3.new(p.X, floor or CampBuilder.ground({ x = p.X, z = p.Z }).Y, p.Z)
	end
	for turn = 0, 7 do
		local facing = at * CFrame.Angles(0, turn * math.pi / 4, 0)
		local a = floorAt((facing * CFrame.new(-2, 0, -TEST_FIGHT_AHEAD)).Position)
		local b = floorAt((facing * CFrame.new(2, 0, -TEST_FIGHT_AHEAD)).Position)
		if a and b then
			return a, b
		end
	end
	return nil, nil
end

-- Two campers fight in front of the player, brought there if they are elsewhere.
function CampService.testFight(player: Player)
	local camp = running
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not testing or not camp or not root or not root:IsA("BasePart") then
		return
	end
	local free = freeCampers(camp, root.Position)
	local pa, pb = openBeside(root.CFrame)
	if #free < 2 then
		tell(player, "Two campers must be up and about: fill the camp first, or wait a moment")
	elseif not pa or not pb then
		tell(player, "There's no room for a fight here: stand on open ground inside the fence")
	else
		for i, at in { pa, pb } do
			stopWalking(free[i])
			free[i].root.CFrame = CFrame.new(at + Vector3.new(0, free[i].lift, 0))
		end
		startFight(camp, free[1], free[2])
	end
end

-- The camper nearest the player slips away on the next tick (tickCamp's DebugWander).
function CampService.testStray(player: Player)
	local camp = running
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not testing or not camp or not root or not root:IsA("BasePart") then
		return
	end
	local camper = freeCampers(camp, root.Position)[1]
	if camper then
		camper.model:SetAttribute("DebugWander", true)
		tell(player, `{camper.name} is slipping away: follow them`)
	else
		tell(player, "No camper is up and about: wait a moment")
	end
end

-- Joins the player to the server's one camp: the first whose save loads directs it, the rest are its staff, paid into their
-- own save, and keep their profile for a later promotion.
function CampService.open(player: Player, profile: Profile, persistent: boolean)
	if testing then
		profile, persistent = TestChecks.copy(profile), false
	end
	local debugging = debugFullCamp or debugSeason ~= nil
	local member: Member = {
		profile = profile,
		own = if debugging then table.clone(profile) else profile,
		lastAction = 0,
	}
	members[player] = member
	player:SetAttribute("Saving", persistent)
	player:SetAttribute("CashPack", CampService.cashPackAmount(player))
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = leaderstats
	leaderstats.Parent = player
	local role = Team.join(roles, player.UserId)
	if role == "director" then
		startCamp(player, member)
	end
	updateRoles()

	-- The pass can arrive mid-game: its counselor, and the hire pad it may close, follow at once.
	player:GetAttributeChangedSignal("HeadCounselor"):Connect(function()
		if running and running.player == player then
			refreshStructures(running)
		end
	end)
	-- A pass outfit's answer can come after the camp opened: the saved pick goes on then.
	for _, outfit in Outfits.CATALOG do
		local how = outfit.how
		if how.kind == "robux" then
			player:GetAttributeChangedSignal(passAttributes[how.pass]):Connect(function()
				if running and running.player == player then
					dressCounselors(running)
				end
			end)
		end
	end
	player.CharacterAdded:Connect(sendHome)
	if player.Character then
		sendHome(player.Character)
	end
	-- Staff too: the pass and the shoes are the player's own. A pass bought or answered mid-game applies at once.
	player:SetAttribute("TrailShoes", profile.trailShoes)
	local function hurry()
		applySpeed(player)
	end
	player.CharacterAdded:Connect(hurry)
	for _, name in { passAttributes.trailRunner, "TrailShoes" } do
		player:GetAttributeChangedSignal(name):Connect(hurry)
	end
	task.spawn(hurry)
	if role == "staff" then
		tell(player, `You're on staff at {directorName()}'s camp: bring back missing campers for a bonus`)
	end
	if not persistent then
		tell(player, "Progress can't be saved right now: this session won't be kept")
	end
end

-- Staff just leave; a leaving director's camp is torn down and handed to the staff member here longest, who runs it
-- from their own save. The season's times are already in the director's profile (runTeam).
function CampService.close(player: Player)
	if not members[player] then
		return
	end
	members[player] = nil
	local camp = running
	if camp and camp.player == player then
		stopCamp(camp)
	end
	promote(Team.leave(roles, player.UserId))
	updateRoles()
end

function CampService.start()
	debugFullCamp = RunService:IsStudio() and workspace:GetAttribute("DebugFullCamp") == true
	local season = workspace:GetAttribute("DebugSeason")
	if RunService:IsStudio() and type(season) == "number" and season >= 1 and season == math.floor(season) then
		debugSeason = season
	end
	-- The remotes exist before the world build yields, so clients joining meanwhile find them.
	local remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	notifyEvent = Instance.new("RemoteEvent")
	notifyEvent.Name = "Notify"
	notifyEvent.Parent = remotes
	local buy = Instance.new("RemoteEvent")
	buy.Name = "Buy"
	buy.Parent = remotes
	local blobLaunch = Instance.new("RemoteEvent") -- BlobService
	blobLaunch.Name = "BlobLaunch"
	blobLaunch.Parent = remotes
	remotes.Parent = ReplicatedStorage
	campState = Instance.new("Folder")
	campState.Name = "CampState"
	campState.Parent = ReplicatedStorage

	campModel = CampBuilder.build()
	-- Counselors live outside Dynamic, so rebuilding the structures never respawns them.
	local counselorFolder = Instance.new("Folder")
	counselorFolder.Name = "Counselors"
	counselorFolder.Parent = campModel
	-- Each running fight's anchor (its sign, dust and prompt), outside Dynamic and Campers.
	fightsFolder = Instance.new("Folder")
	fightsFolder.Name = "Fights"
	fightsFolder.Parent = campModel
	showSites(nil)
	for _, scale in Looks.CAMPER_SCALES do
		Rigs.prepare(scale)
	end
	buildOutfitPreviews()

	-- The client only asks; every argument and the asker's role are checked here, and spending is rate limited.
	buy.OnServerEvent:Connect(function(player: Player, kind: unknown, arg: unknown, more: unknown)
		local camp = running
		if not camp or not members[player] or type(kind) ~= "string" then
			return
		end
		if kind == "cabin" and type(arg) == "number" then
			asSpender(player, function()
				buyCabin(camp, player, arg)
			end)
		elseif kind == "upgrade" and type(arg) == "number" and type(more) == "number" then
			asSpender(player, function()
				upgradeLodge(camp, player, arg, more)
			end)
		elseif kind == "counselor" and type(arg) == "number" then
			asSpender(player, function()
				hireCounselor(camp, player, arg)
			end)
		elseif kind == "activity" and type(arg) == "string" and Economy.activity(arg) then
			asSpender(player, function()
				buyActivity(camp, player, arg)
			end)
		elseif kind == "shoes" then
			guarded(player, function()
				buyShoes(camp, player)
			end)
		elseif kind == "rebirth" then
			asDirector(player, function()
				rebirth(camp, player)
			end)
		elseif kind == "outfit" and type(arg) == "string" and Outfits.get(arg) then
			asDirector(player, function()
				buyOutfit(camp, player, arg)
			end)
		elseif kind == "wear" and type(arg) == "string" and Outfits.get(arg) then
			asDirector(player, function()
				wearOutfit(camp, arg)
			end)
		elseif kind == "staffSpend" and type(arg) == "boolean" then
			asDirector(player, function()
				letStaffSpend(player, arg)
			end)
		end
	end)

	-- Works out the hiding spots now and keeps them (HidingSpots), so that the first camper to stray doesn't stall the
	-- server. Deferred, so the rest of the server starts first; it never yields, so it's done before the first tick. The
	-- scenery has placed the trees it reads by now, which is most of the time it would take.
	task.defer(function()
		assert(#HidingSpots.spots() > 0, "nowhere outside the fence for a camper to hide")
	end)

	Players.PlayerRemoving:Connect(CampService.close)
	RunService.Heartbeat:Connect(stepWalks)
	RunService.Heartbeat:Connect(stepRides)
	RunService.Heartbeat:Connect(stepCars)

	task.spawn(function()
		while true do
			local dt = task.wait(TICK)
			local camp = running
			if camp then
				local ok, err = pcall(tickCamp, camp, dt)
				if not ok then
					warn(`[CampService] tick failed for {camp.player.UserId}: {err}`)
				end
			end
		end
	end)
end

return CampService
