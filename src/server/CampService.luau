--!strict
-- Runs the server's one camp: who directs it and who visits, camper arrivals, needs and activities,
-- missing campers and rescues, rating, income, purchases and rebirth. All game math lives in the pure
-- modules under ReplicatedStorage.Shared; this file wires them to parts, prompts and attributes.
-- World coordinates: the valley of Shared.Sites (+Z the mouth and the drop-off, -Z the summit); every position comes
-- from Shared.Sites and Shared.Paths, every ground height from Shared.Heightmap.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Boundary = require(Shared:WaitForChild("Boundary") :: ModuleScript)
local CamperNames = require(Shared:WaitForChild("CamperNames") :: ModuleScript)
local Economy = require(Shared:WaitForChild("Economy") :: ModuleScript)
local Format = require(Shared:WaitForChild("Format") :: ModuleScript)
local Heightmap = require(Shared:WaitForChild("Heightmap") :: ModuleScript)
local Lots = require(Shared:WaitForChild("Lots") :: ModuleScript)
local MissingRules = require(Shared:WaitForChild("MissingRules") :: ModuleScript)
local Needs = require(Shared:WaitForChild("Needs") :: ModuleScript)
local Outfits = require(Shared:WaitForChild("Outfits") :: ModuleScript)
local Paths = require(Shared:WaitForChild("Paths") :: ModuleScript)
local Patrol = require(Shared:WaitForChild("Patrol") :: ModuleScript)
local Plots = require(Shared:WaitForChild("Plots") :: ModuleScript)
local Products = require(Shared:WaitForChild("Products") :: ModuleScript)
local Rating = require(Shared:WaitForChild("Rating") :: ModuleScript)
local Routes = require(Shared:WaitForChild("Routes") :: ModuleScript)
local SaveData = require(Shared:WaitForChild("SaveData") :: ModuleScript)
local Scale = require(Shared:WaitForChild("Scale") :: ModuleScript)
local Seasons = require(Shared:WaitForChild("Seasons") :: ModuleScript)
local Sites = require(Shared:WaitForChild("Sites") :: ModuleScript)
local Spots = require(Shared:WaitForChild("Spots") :: ModuleScript)
local Looks = require(Shared:WaitForChild("Looks") :: ModuleScript)

local CampBuilder = require(script.Parent:WaitForChild("CampBuilder") :: ModuleScript)
local Rigs = require(script.Parent:WaitForChild("Rigs") :: ModuleScript)

local config = Economy.DEFAULT
local passAttributes = Products.passAttributes :: { [string]: string }

local TICK = 0.5
local WALK_SPEED = 8
-- Studs between the ground heights a walk follows, so a camper climbs slopes and stairs instead of gliding level.
local WALK_STEP = 2
local ACTIVITY_SECONDS = 8
local STAY_SECONDS = { 150, 240 }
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
-- A water site's buy pad stands this far beside its for-sale sign on the shore, its whole 6 x 6 top on dry ground.
local SHORE_PAD_OFFSET = 5
local PAD_HALF = 3
-- The owned-structure band over a door, between the door's top and the ceiling.
local BAND_HEIGHT = 1.5
local BAND_DEPTH = 0.2
local BANNER_POLE = 10
-- How long a counselor stands at each stop of its beat (Shared.Patrol).
local COUNSELOR_STAND = { 6, 12 }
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
type CamperState = "walking" | "activity" | "idle" | "returning" | "straying" | "missing" | "leaving"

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
	activityId: string?,
	activityLeft: number,
	stayLeft: number,
	-- Why a straying camper left; it is told once the camper turns missing.
	reason: MissingRules.Reason?,
	-- "Call back" while straying, "Bring back" while missing.
	prompt: ProximityPrompt?,
	marker: BillboardGui?,
	graceLeft: number,
	-- The standing spot it holds at spotSite (Shared.Spots), from when it sets off for an activity until it sets off
	-- again; a spot is free while no camper in the camp holds it.
	spot: Spots.Spot?,
	spotSite: string?,
}

-- Anything the walk stepper moves: its body's root part, carried `lift` above the ground along a walk while `moving`.
type Walker = { model: Model, root: BasePart, lift: number, moving: boolean }

-- A counselor patrolling its beat (Shared.Patrol): the site it is at or walking to, how many beat stops it has
-- taken, and how long it still stands once it is there.
type Counselor = {
	model: Model,
	root: BasePart,
	lift: number,
	moving: boolean,
	at: string,
	step: number,
	standLeft: number,
}

-- The running camp, owned by the director.
type Camp = {
	player: Player,
	profile: Profile,
	model: Model,
	campers: { Camper },
	nextOrder: number,
	arrivalTimer: number,
	stars: number,
	rng: Random,
	-- By index, counselor 1 first: kept across structure rebuilds, outside the Dynamic folder.
	counselors: { Counselor },
	lastAction: number,
}

-- Every opened player, kept so a visitor can be promoted to director from their own profile.
type Member = { profile: Profile, persistent: boolean }

local CampService = {}

-- Set by the entry script so a rebirth is saved straight away.
CampService.onRebirth = nil :: ((Player) -> ())?

local roles = Plots.new()
local campModel: Model
local running: Camp? = nil
-- Studio only: workspace attribute DebugFullCamp = true before Play fills the director's camp (read once in start).
local debugFullCamp = false
-- Studio only: workspace attribute DebugSeason = N (1 or more) before Play starts the director's camp at season N
-- with only the starting buildings (read once in start); nil when unset.
local debugSeason: number? = nil
local members: { [Player]: Member } = {}
local notifyEvent: RemoteEvent

-- Helpers ------------------------------------------------------------------------------------

local function tell(player: Player, text: string)
	notifyEvent:FireClient(player, text)
end

local function notify(camp: Camp, text: string)
	tell(camp.player, text)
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

-- Whether a buy pad centred at (x, z) stands wholly on dry ground.
local function dryPad(x: number, z: number): boolean
	for _, d in { { 0, 0 }, { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } do
		if Heightmap.water(x + d[1] * PAD_HALF, z + d[2] * PAD_HALF) ~= nil then
			return false
		end
	end
	return true
end

-- A water site's buy-pad spot: beside its for-sale sign on the shore (Lots), never in the lake; the sign's own spot
-- when no side is dry.
local function shorePad(site: Site): Point
	local sign = Lots.lot(site.id).sign
	for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		local x, z = sign.x + d[1] * SHORE_PAD_OFFSET, sign.z + d[2] * SHORE_PAD_OFFSET
		if dryPad(x, z) then
			return { x = x, z = z }
		end
	end
	return { x = sign.x, z = sign.z }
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

-- Campers arrive at the drop-off box CampBuilder paints at the drive's -Z apex.
local DROP_OFF: Point = Paths.DROP_OFF

-- Leaving campers walk out under the arch to the first car waiting on the county road.
local LEAVE_TO: Point = Sites.CAR_QUEUE[1]

local GREEN: Site = (function()
	for _, site in Sites.all() do
		if site.id == "flagpole_green" then
			return site
		end
	end
	error("no flagpole_green site")
end)()
-- Arrivals stop on main street at the green's north edge; rescued campers come back to the green's east side,
-- between the flagpole and the camp office.
local ARRIVE_AT: Point = { x = GREEN.x + 3, z = GREEN.z + 12 }
local RESCUE_TO: Point = { x = GREEN.x + 12, z = GREEN.z + 8 }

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
		profile.cabins,
		camp.player:GetAttribute("HeadCounselor") == true
	)
end

local function multiplier(camp: Camp): number
	return Economy.incomeMultiplier(config, camp.profile.rebirths, camp.player:GetAttribute("Cash2x") == true)
end

local function spend(camp: Camp, cost: number): boolean
	if camp.profile.cash < cost then
		notify(camp, `Not enough cash: need {Format.cash(cost)}`)
		return false
	end
	camp.profile.cash -= cost
	return true
end

-- Camper bodies ------------------------------------------------------------------------------

local function setStatus(camper: Camper, status: string)
	camper.model:SetAttribute("Status", status)
end

-- A walk in progress: body-centre points on the ground (WALK_STEP apart along each Routes leg), the point it last
-- passed and how far past it, in studs over the ground plan, and the level direction it turns to on arrival.
type Walk = { points: { Vector3 }, leg: number, along: number, face: Vector3? }
-- A raised floor a leg's points stand on where it reaches (Spots.floor of one site): nil off it, on the terrain.
type Floor = (x: number, z: number) -> number?
local walks: { [Walker]: Walk } = {}

local function flatDistance(a: Vector3, b: Vector3): number
	return math.sqrt((b.X - a.X) ^ 2 + (b.Z - a.Z) ^ 2)
end

-- The one place `moving` changes: the body plays its walk while it moves and stands still once it stops.
local function setMoving(walker: Walker, moving: boolean)
	if walker.moving ~= moving then
		walker.moving = moving
		Rigs.walking(walker.model, moving)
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
-- stands on raise[i] where that floor reaches, the terrain elsewhere: only the hops into and out of a standing spot
-- carry one. On arrival it turns to `face` when given. A new walk replaces the one in progress (a walker already
-- walking keeps its walk animation playing).
local function walkAlong(walker: Walker, route: { Point }, raise: { [number]: Floor }?, face: Point?)
	walks[walker] = nil
	local turn = if face then Vector3.new(face.x, 0, face.z) else nil
	local points = { walker.root.Position }
	for i = 2, #route do
		local a, b = route[i - 1], route[i]
		local floor = if raise then raise[i - 1] else nil
		local n = math.max(1, math.ceil(math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) / WALK_STEP))
		for k = 1, n do
			local t = k / n
			local x, z = a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t
			local y = if floor then floor(x, z) else nil
			table.insert(points, if y then Vector3.new(x, y + walker.lift, z) else standAt(x, z, walker.lift).Position)
		end
	end
	if #points < 2 then
		setMoving(walker, false)
		if turn then
			turnTo(walker, turn)
		end
		return
	end
	walks[walker] = { points = points, leg = 1, along = 0, face = turn }
	setMoving(walker, true)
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
		end
	end
end

-- Camper `order`'s body (Shared.Looks, Rigs) standing at the drop-off, named for the camper, and its root and lift.
-- Prompts and the missing marker hang off the root; the client finds a camper by the invisible "Body" part welded to
-- it, and the name label floats over the head.
local function makeBody(camp: Camp, name: string, order: number): (Model, BasePart, number)
	local model = Rigs.make(Looks.camper(order))
	model.Name = name
	local root = model.PrimaryPart :: BasePart
	local lift = Rigs.lift(model)
	model:PivotTo(standAt(DROP_OFF.x, DROP_OFF.z, lift))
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

-- Sets the camper walking from where it stands, releasing the spot it holds: when it stands on a site's raised floor,
-- whichever site it was heading for, first back out of there by Spots.wayOut (those legs, and the plan's first hop, on
-- the floor where they reach it), then along `plan` from there.
local function setOff(camper: Camper, plan: Plan, face: Point?)
	local here = camper.root.Position
	local route: { Point } = { { x = here.X, z = here.Z } }
	local raise: { [number]: Floor } = {}
	local site = Spots.siteAt(here.X, here.Z)
	local held = if camper.spotSite == site then camper.spot else nil
	camper.spot, camper.spotSite = nil, nil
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
	walkAlong(camper, route, raise, face)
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

local function rescue(camp: Camp, camper: Camper)
	clearMissing(camper)
	camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
	-- "returning" skips the boundary check until the camper is back inside the fence.
	camper.state = "returning"
	camper.graceLeft = MissingRules.RESCUE_GRACE
	setStatus(camper, "Heading back to camp")
	walkTo(camper, RESCUE_TO)
	notify(camp, `{camper.name} is back at camp`)
end

-- Puts a hold prompt on the camper that only the director can use, from within reach (checked here too, since the
-- prompt's own range is client-side), and only while the camper is still `state`. Replaces any prompt it had.
local function directorPrompt(camp: Camp, camper: Camper, action: string, state: CamperState, act: () -> ())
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
		if by ~= camp.player or camper.state ~= state then
			return
		end
		local character = by.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if
			hrp
			and hrp:IsA("BasePart")
			and MissingRules.canRescue((hrp.Position - camper.root.Position).Magnitude, MissingRules.RESCUE_RANGE + 4)
		then
			act()
		end
	end)
	camper.prompt = prompt
end

-- A straying camper past the fence: marked, flagged, counted and told, with "Bring back" in place of "Call back". It
-- keeps walking to its hideout.
local function goMissing(camp: Camp, camper: Camper)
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

	directorPrompt(camp, camper, "Bring back", "missing", function()
		rescue(camp, camper)
	end)

	notify(
		camp,
		if reason == "wandered" then `{camper.name} wandered off!` else `{camper.name} is unhappy and ran off!`
	)
end

local function spawnCamper(camp: Camp)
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
		state = "idle",
		moving = false,
		activityId = nil,
		activityLeft = 0,
		stayLeft = camp.rng:NextNumber(STAY_SECONDS[1], STAY_SECONDS[2]),
		reason = nil,
		prompt = nil,
		marker = nil,
		graceLeft = 0,
		spot = nil,
		spotSite = nil,
	}
	model:SetAttribute("Missing", false)
	setStatus(camper, "Arriving")
	table.insert(camp.campers, camper)
	walkTo(camper, ARRIVE_AT, GREEN.id)
end

local function removeCamper(camp: Camp, camper: Camper)
	stopWalking(camper)
	camper.spot, camper.spotSite = nil, nil
	camper.model:Destroy()
	local index = table.find(camp.campers, camper)
	if index then
		table.remove(camp.campers, index)
	end
end

-- Picks the camper's next stop once it is free.
local function nextStop(camp: Camp, camper: Camper)
	local activityId = Needs.chooseActivity(
		camper.needs,
		Seasons.visitable(ownedActivities(camp.profile)),
		Economy.ACTIVITIES,
		camp.rng:NextNumber()
	)
	camper.activityId = activityId
	if activityId then
		local activity = Economy.activity(activityId)
		camper.state = "walking"
		setStatus(camper, `Going to {if activity then activity.name else activityId}`)
		local siteId = ACTIVITY_SITES[activityId].id
		local spot = activitySpot(camp, camper, siteId)
		setOff(camper, toSpot(siteId, spot), spot.facing)
		camper.spot, camper.spotSite = spot, siteId
	else
		camper.state = "idle"
		setStatus(camper, "Bored: nothing to do")
		setOff(camper, network(randomIdle(camp)))
	end
end

-- A straying camper called back before it got out: topped up, rescue grace, on to its next stop. No penalty, and
-- no notice beyond a rescue's.
local function callBack(camp: Camp, camper: Camper)
	clearMissing(camper)
	camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
	camper.graceLeft = MissingRules.RESCUE_GRACE
	nextStop(camp, camper)
	notify(camp, `{camper.name} is back at camp`)
end

-- Sets the camper walking out to a random hideout (MissingRules.walkOut), its status left as it was: nothing shows
-- until it is outside (tickCamp). The director can "Call back" a camper they catch on the way.
local function stray(camp: Camp, camper: Camper, reason: MissingRules.Reason)
	camper.state = "straying"
	camper.activityId = nil
	camper.reason = reason
	local hideouts = MissingRules.hideouts()
	local hideout = hideouts[camp.rng:NextInteger(1, #hideouts)]
	setOff(camper, function(from)
		return MissingRules.walkOut(from.x, from.z, hideout), nil, nil
	end)
	directorPrompt(camp, camper, "Call back", "straying", function()
		callBack(camp, camper)
	end)
end

-- Camp structures ----------------------------------------------------------------------------

local refreshStructures: (camp: Camp) -> ()

local function pad(
	camp: Camp,
	folder: Instance,
	at: Point,
	title: string,
	action: string,
	onBuy: () -> (),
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
	prompt.Triggered:Connect(function(by: Player)
		-- Server-authoritative: only the director buys.
		if by == camp.player and Plots.canBuy(roles, by.UserId) then
			onBuy()
		end
	end)
end

local NEED_COLORS: { [string]: Color3 } = {
	food = Color3.fromRGB(230, 126, 34),
	rest = Color3.fromRGB(52, 152, 219),
	fun = Color3.fromRGB(155, 89, 182),
}
local CABIN_COLOR = Color3.fromRGB(46, 204, 113)

-- What an owned walk-in building adds: a colour band with its name on the lintel over the door, outside the wall
-- and walked through, so the door and the room stay clear.
local function doorBand(folder: Instance, site: Site, shell: Scale.Building, color: Color3)
	local door = Scale.doorSize(shell.door or "single")
	local fx, fz = doorFacing(site)
	local face = shell.depth / 2 + Scale.WALL + BAND_DEPTH / 2
	local x, z = site.x + fx * face, site.z + fz * face
	-- The shell's floor is its site's flat pad; the band sits midway between the door's top and the ceiling.
	local y = CampBuilder.ground(site).Y + (door.height + shell.ceiling) / 2
	CampBuilder.part({
		size = Vector3.new(door.width + 2, BAND_HEIGHT, BAND_DEPTH),
		cframe = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x + fx, y, z + fz)),
		color = color,
		material = Enum.Material.Neon,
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
		size = Vector3.new(0.4, BANNER_POLE, 0.4),
		cframe = CFrame.new(foot + Vector3.new(0, BANNER_POLE / 2, 0)),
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

-- An owned cabin slot's lodge or cabin shell gets its band and name: "Lodge 1", "Cabin 3".
local function buildCabin(folder: Instance, site: Site)
	local shell = shellOf(site) :: Scale.Building
	doorBand(folder, site, shell, CABIN_COLOR)
end

-- What each purchasable site shows now: BUILT, LOCKED (nothing), or the text of the lot it shows.
local BUILT = "\0built"
local LOCKED = "\0locked"
local shownSites: { [string]: string } = {}

-- The one code path for every purchasable site (Lots.PURCHASABLE): owned by `profile` -> its shell, pavilion or
-- props, built the moment it changes hands; unowned in a tier the season has not opened -> nothing at all (no
-- outline, no sign); otherwise its lot, priced where it can be bought now. Load, purchase, New Season and a director
-- leaving (profile nil: a first season's camp) all come through here; an unchanged site is left alone.
local function showSites(profile: Profile?)
	local folder = campModel:FindFirstChild("Sites") :: Folder
	local rebirths = if profile then profile.rebirths else 0
	local owned: { [string]: boolean } = {}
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
		for slot = 1, math.min(profile.cabins, #CABIN_SITES) do
			owned[CABIN_SITES[slot].id] = true
		end
		local nextSlot = CABIN_SITES[profile.cabins + 1]
		if nextSlot and Economy.canAddCabin(config, profile.cabins, rebirths) then
			prices[nextSlot.id] = Economy.cabinCost(config, profile.cabins)
		end
	end
	for _, id in Lots.PURCHASABLE do
		local locked = not owned[id] and not Seasons.open(id, rebirths)
		local lot = if owned[id] or locked then nil else Lots.lot(id, prices[id])
		local want = if lot then lot.text elseif locked then LOCKED else BUILT
		if shownSites[id] ~= want then
			local old = folder:FindFirstChild(id)
			if old then
				old:Destroy()
			end
			if lot then
				CampBuilder.lot(lot, folder)
			elseif not locked then
				CampBuilder.site(id, folder)
			end
			shownSites[id] = want
		end
	end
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
	for slot = 1, math.min(profile.cabins, #CABIN_SITES) do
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
	return { model = model, root = root, lift = lift, moving = false, at = GREEN.id, step = 0, standLeft = 0 }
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

-- Tells the client the worn outfit and every owned one (free and season-earned included), in shop order.
local function showOutfits(camp: Camp)
	camp.player:SetAttribute("Outfit", wornOutfit(camp))
	camp.player:SetAttribute("Outfits", table.concat(Outfits.ownedIds(ownedOutfits(camp)), ","))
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

-- Each counselor that has stood its time at a stop walks the trails to the next stop of its beat.
local function patrol(camp: Camp, dt: number)
	local open = openSites(camp.profile)
	local total = #camp.counselors
	for index, counselor in camp.counselors do
		if not counselor.moving then
			counselor.standLeft -= dt
			if counselor.standLeft <= 0 then
				local beat = Patrol.beat(index, total, open)
				local nextId = beat[counselor.step % #beat + 1]
				counselor.step += 1
				counselor.standLeft = camp.rng:NextNumber(COUNSELOR_STAND[1], COUNSELOR_STAND[2])
				if nextId ~= counselor.at then
					counselor.at = nextId
					walkTo(counselor, Routes.stop(nextId), nextId)
				end
			end
		end
	end
end

local function buyCabin(camp: Camp)
	local profile = camp.profile
	if not Economy.canAddCabin(config, profile.cabins, profile.rebirths) then
		local nextSlot = Seasons.CABIN_SLOTS[profile.cabins + 1]
		if profile.cabins < config.maxCabins and nextSlot then
			notify(camp, `{Seasons.siteName(nextSlot)} opens in Season {Seasons.tierOf(nextSlot)}`)
		else
			notify(camp, "Your camp has every cabin it can fit")
		end
		return
	end
	if spend(camp, Economy.cabinCost(config, camp.profile.cabins)) then
		camp.profile.cabins += 1
		refreshStructures(camp)
	end
end

local function hireCounselor(camp: Camp)
	if not canHire(camp) then
		notify(camp, "Your counselors already watch every bed")
		return
	end
	if spend(camp, Economy.counselorCost(config, camp.profile.counselors, camp.profile.rebirths)) then
		camp.profile.counselors += 1
		refreshStructures(camp)
	end
end

local function buyActivity(camp: Camp, id: string)
	local activity = Economy.activity(id)
	if not activity then
		return
	end
	local ok, why = Economy.canBuyActivity(camp.profile, id)
	if not ok then
		if why == "locked" then
			notify(camp, `{activity.name} opens in Season {Seasons.tierOf(Sites.activitySite(id) :: string)}`)
		elseif why == "owned" then
			notify(camp, `You already have the {activity.name}`)
		elseif why == "cash" then
			notify(camp, `Not enough cash: need {Format.cash(activity.cost)}`)
		end
		return
	end
	if spend(camp, activity.cost) then
		table.insert(camp.profile.activities, id)
		notify(camp, `Built the {activity.name}`)
		refreshStructures(camp)
	end
end

-- A cash outfit (Shared.Outfits): bought, saved with the profile and worn at once. Season and Robux outfits are
-- never bought here (a Robux one is a game pass, see outfitBought).
local function buyOutfit(camp: Camp, id: string)
	local profile = camp.profile
	local ok, why = Outfits.canBuy(profile.cash, ownedOutfits(camp), id)
	local entry = Outfits.get(id)
	local how = entry and entry.how
	if not ok or not entry or not how or how.kind ~= "cash" then
		local refusal = Outfits.refusal(id, why)
		if refusal then
			notify(camp, refusal)
		end
		return
	end
	if spend(camp, how.price) then
		profile.outfits = Outfits.grant(profile.outfits, id)
		profile.outfit = id
		dressCounselors(camp)
		notify(camp, `Bought {entry.name}: your counselors wear it now`)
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
	notify(camp, `Your counselors now wear {entry.name}`)
end

local function rebirth(camp: Camp)
	local cost = Economy.rebirthCost(config, camp.profile.rebirths)
	if camp.profile.cash < cost then
		notify(camp, `A new season needs {Format.cash(cost)}`)
		return
	end
	if not Economy.canStartSeason(config, camp.profile) then
		notify(
			camp,
			`Buy the {Seasons.andList(
				Seasons.siteNames(Seasons.unbought(camp.profile.rebirths, camp.profile.cabins, camp.profile.activities))
			)} first`
		)
		return
	end
	-- The camp rebuilds from its starting buildings; the new season's tier appears with the rest (showSites).
	SaveData.applyRebirth(camp.profile, config.startingCabins, config.startingCash)
	for i = #camp.campers, 1, -1 do
		removeCamper(camp, camp.campers[i])
	end
	dismissCounselors(camp)
	camp.arrivalTimer = 0
	refreshStructures(camp)
	-- A season outfit may have just been earned.
	showOutfits(camp)
	local season = Seasons.season(camp.profile.rebirths)
	local opened = Seasons.TIERS[season]
	local news = if opened
		then `Now open: {Seasons.andList(Seasons.siteNames(opened.sites))}`
		else "Nothing new opens: every building is open"
	notify(camp, `Season {season} begins: income x{multiplier(camp)}. {news}`)
	if CampService.onRebirth then
		CampService.onRebirth(camp.player)
	end
end

local function guarded(camp: Camp, action: () -> ())
	local now = os.clock()
	if now - camp.lastAction < ACTION_COOLDOWN then
		return
	end
	camp.lastAction = now
	action()
end

refreshStructures = function(camp: Camp)
	showSites(camp.profile)
	local dynamic = camp.model:FindFirstChild("Dynamic") :: Folder
	dynamic:ClearAllChildren()

	for slot = 1, math.min(camp.profile.cabins, #CABIN_SITES) do
		buildCabin(dynamic, CABIN_SITES[slot])
	end

	local owned = ownedActivities(camp.profile)
	local rebirths = camp.profile.rebirths
	for _, activity in Economy.ACTIVITIES do
		if owned[activity.id] then
			buildActivity(dynamic, activity)
		elseif Seasons.open(ACTIVITY_SITES[activity.id].id, rebirths) then
			pad(
				camp,
				dynamic,
				activityPad(activity.id),
				`{activity.name} {Format.cash(activity.cost)}`,
				"Build",
				function()
					guarded(camp, function()
						buyActivity(camp, activity.id)
					end)
				end
			)
		end
	end

	syncCounselors(camp)

	-- The cabin pad stands at the next cabin slot's door while that slot is open this season; else no pad.
	if Economy.canAddCabin(config, camp.profile.cabins, rebirths) then
		local slot = CABIN_SITES[camp.profile.cabins + 1]
		pad(
			camp,
			dynamic,
			frontOf(slot, shellOf(slot) :: Scale.Building, PAD_STANDOFF, 0),
			`{slot.name} {Format.cash(Economy.cabinCost(config, camp.profile.cabins))}`,
			"Buy",
			function()
				guarded(camp, function()
					buyCabin(camp)
				end)
			end
		)
	end
	if canHire(camp) then
		pad(
			camp,
			dynamic,
			Sites.PADS.counselor,
			`Counselor {Format.cash(Economy.counselorCost(config, camp.profile.counselors, camp.profile.rebirths))}`,
			"Hire",
			function()
				guarded(camp, function()
					hireCounselor(camp)
				end)
			end
		)
	end
	-- The season pad and the HUD's shop (attribute SeasonPlan) say the same: this season, what of its tier is still
	-- unbought, and what the next one opens.
	local plan = Seasons.plan(camp.profile.rebirths, camp.profile.cabins, camp.profile.activities)
	camp.player:SetAttribute("SeasonPlan", plan)
	pad(
		camp,
		dynamic,
		Sites.PADS.rebirth,
		`New Season {Format.cash(Economy.rebirthCost(config, camp.profile.rebirths))}`,
		"Start (resets camp)",
		function()
			guarded(camp, function()
				rebirth(camp)
			end)
		end,
		2, -- a long hold, because a new season wipes the camp
		plan
	)

	setSign(`Camp {camp.player.DisplayName}`)
end

-- Simulation ---------------------------------------------------------------------------------

local function tickCamp(camp: Camp, dt: number)
	local profile = camp.profile
	local boost = multiplier(camp)
	local capacity = Economy.capacity(config, profile.cabins)

	-- The Head Counselor pass can arrive mid-game; a hire syncs straight away (refreshStructures).
	syncCounselors(camp)

	-- Arrivals pay their fee on the way in.
	camp.arrivalTimer += dt
	local interval = Rating.arrivalInterval(camp.stars)
	if #camp.campers < capacity and camp.arrivalTimer >= interval then
		camp.arrivalTimer = 0
		spawnCamper(camp)
		profile.cash += Economy.fee(config, camp.stars, boost)
	elseif camp.arrivalTimer > interval then
		camp.arrivalTimer = interval
	end

	-- Counselors watch the earliest arrivals who are still in camp and not slipping away.
	local order = {}
	for _, camper in camp.campers do
		if camper.state ~= "missing" and camper.state ~= "leaving" and camper.state ~= "straying" then
			table.insert(order, camper.id)
		end
	end
	local watched = MissingRules.supervised(order, MissingRules.slots(counselorCount(camp), config.counselorSupervises))

	local present, missing, happiness = 0, 0, 0
	for i = #camp.campers, 1, -1 do
		local camper = camp.campers[i]
		if camper.state == "missing" then
			missing += 1
		elseif camper.state == "leaving" then
			if not camper.moving then
				removeCamper(camp, camper)
			end
		elseif camper.state == "straying" then
			-- Still counted as in camp, with no penalty, until it is past the fence.
			local at = camper.root.Position
			if MissingRules.stage(at.X, at.Z) == "outside" then
				goMissing(camp, camper)
				missing += 1
			else
				present += 1
				happiness += Needs.happiness(camper.needs)
			end
		else
			local supervised = watched[camper.id] == true
			local activity = if camper.state == "activity" and camper.activityId
				then Economy.activity(camper.activityId)
				else nil
			camper.needs = Needs.drain(camper.needs, dt, if activity then activity.need else nil)
			if activity then
				camper.needs = Needs.fill(camper.needs, activity.need, Needs.FILL_RATE * dt)
			end
			if supervised and Needs.isDepleted(camper.needs) then
				camper.needs = Needs.restore(camper.needs, MissingRules.RETURN_FLOOR)
			end

			local returning = camper.state == "returning"
			if returning and not camper.moving then
				camper.state = "idle"
			end
			local reason = if returning
				then nil
				else MissingRules.check({
					depleted = Needs.isDepleted(camper.needs),
					x = camper.root.Position.X,
					z = camper.root.Position.Z,
					supervised = supervised,
				})
			if
				not reason
				and not returning
				and MissingRules.wanders(supervised, dt, camp.rng:NextNumber(), nil, camper.graceLeft)
			then
				reason = "wandered"
			end
			-- Studio only: a camper model's DebugWander = true sends it straying on the next tick.
			if not reason and camper.model:GetAttribute("DebugWander") == true and RunService:IsStudio() then
				camper.model:SetAttribute("DebugWander", nil)
				reason = "wandered"
			end
			-- The grace clock starts once the camper is back in camp.
			if not returning then
				camper.graceLeft = math.max(camper.graceLeft - dt, 0)
			end

			camper.stayLeft -= dt
			if reason then
				stray(camp, camper, reason)
				present += 1
				happiness += Needs.happiness(camper.needs)
			elseif camper.stayLeft <= 0 then
				camper.state = "leaving"
				setStatus(camper, "Going home")
				setOff(camper, network(LEAVE_TO))
			else
				present += 1
				happiness += Needs.happiness(camper.needs)
				if camper.state == "walking" and not camper.moving then
					camper.state = "activity"
					camper.activityLeft = ACTIVITY_SECONDS
					local here = if camper.activityId then Economy.activity(camper.activityId) else nil
					setStatus(camper, `At {if here then here.name else "camp"}`)
				elseif camper.state == "activity" then
					camper.activityLeft -= dt
					if camper.activityLeft <= 0 then
						nextStop(camp, camper)
					end
				elseif camper.state == "idle" and not camper.moving then
					nextStop(camp, camper)
				end
			end
		end
	end

	camp.stars = Rating.stars({
		happiness = if present > 0 then happiness / present else 1,
		present = present,
		missing = missing,
		activitiesOwned = #profile.activities,
		activitiesTotal = Seasons.activitiesTotal(profile.rebirths, ownedActivities(profile)),
	})
	profile.cash += Economy.tuitionPerSecond(config, present, camp.stars, boost) * dt

	local player = camp.player
	player:SetAttribute("Cash", math.floor(profile.cash))
	player:SetAttribute("IncomePerMinute", Economy.incomePerMinute(config, present, camp.stars, boost))
	player:SetAttribute("Stars", Rating.halfStars(camp.stars))
	player:SetAttribute("Campers", #camp.campers)
	player:SetAttribute("Missing", missing)
	player:SetAttribute("Capacity", capacity)
	player:SetAttribute("Cabins", profile.cabins)
	player:SetAttribute("Counselors", profile.counselors)
	player:SetAttribute("Rebirths", profile.rebirths)
	player:SetAttribute("Activities", table.concat(profile.activities, ","))
	showOutfits(camp)

	local leaderstats = player:FindFirstChild("leaderstats")
	local cash = leaderstats and leaderstats:FindFirstChild("Cash")
	if cash and cash:IsA("IntValue") then
		cash.Value = math.floor(profile.cash)
	end
	local stars = leaderstats and leaderstats:FindFirstChild("Stars")
	if stars and stars:IsA("NumberValue") then
		stars.Value = Rating.halfStars(camp.stars)
	end

	patrol(camp, dt)
end

-- Public API ---------------------------------------------------------------------------------

-- Roles and the camp's lifecycle ---------------------------------------------------------------

local function directorName(): string
	local id = Plots.director(roles)
	local director = if id then Players:GetPlayerByUserId(id) else nil
	return if director then director.DisplayName else ""
end

-- Tells every player their role and who directs the camp.
local function updateRoles()
	local name = directorName()
	for player in members do
		player:SetAttribute("Role", Plots.roleOf(roles, player.UserId))
		player:SetAttribute("Director", name)
	end
end

-- DebugFullCamp's camp: a copy of the profile owning every cabin, counselor and activity the game sells, with cash to
-- spare, so every purchasable site is built and campers fill to capacity. The saved profile is never touched.
local function fullCamp(profile: Profile): Profile
	local full = table.clone(profile)
	full.cash = math.max(profile.cash, 1e9)
	full.cabins = config.maxCabins
	full.counselors = Economy.maxCounselors(config, full.cabins)
	full.activities = {}
	for _, activity in Economy.ACTIVITIES do
		table.insert(full.activities, activity.id)
	end
	return full
end

-- DebugSeason's camp: a copy of the profile at season `season` owning only the starting buildings, as if it had just
-- begun that season. The saved profile is never touched.
local function seasonCamp(profile: Profile, season: number): Profile
	local copy = table.clone(profile)
	SaveData.applyRebirth(copy, config.startingCabins, config.startingCash)
	copy.rebirths = season - 1
	return copy
end

-- Opens the camp for its director: leaderstats, structures and the sign.
local function startCamp(player: Player, member: Member)
	if not player:FindFirstChild("leaderstats") then
		local leaderstats = Instance.new("Folder")
		leaderstats.Name = "leaderstats"
		local cash = Instance.new("IntValue")
		cash.Name = "Cash"
		cash.Parent = leaderstats
		local stars = Instance.new("NumberValue")
		stars.Name = "Stars"
		stars.Parent = leaderstats
		leaderstats.Parent = player
	end

	local profile = member.profile
	if debugSeason then
		profile = seasonCamp(profile, debugSeason)
	end
	if debugFullCamp then
		profile = fullCamp(profile)
	end
	local camp: Camp = {
		player = player,
		profile = profile,
		model = campModel,
		campers = {},
		nextOrder = 0,
		arrivalTimer = 0,
		stars = 3,
		rng = Random.new(),
		counselors = {},
		lastAction = 0,
	}
	running = camp
	refreshStructures(camp)
	showOutfits(camp)
end

-- Tears the director's camp down to a free camp.
local function stopCamp(camp: Camp)
	running = nil
	for i = #camp.campers, 1, -1 do
		removeCamper(camp, camp.campers[i])
	end
	dismissCounselors(camp)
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
			tell(heir, "The director left: you now run the camp")
			return
		end
		userId = Plots.leave(roles, userId)
	end
end

-- Every player spawns (and respawns) at the camp spawn, facing -Z up main street into the camp.
local function sendHome(character: Model)
	task.defer(function()
		local at = CampBuilder.ground(Sites.SPAWN, 4)
		character:PivotTo(CFrame.lookAt(at, at - Vector3.zAxis))
	end)
end

-- Public API ---------------------------------------------------------------------------------

function CampService.isReady(player: Player): boolean
	return members[player] ~= nil
end

function CampService.incomePerMinute(player: Player): number
	local value = player:GetAttribute("IncomePerMinute")
	return if type(value) == "number" then value else 0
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

-- Joins the player to the server's one camp: the first to join directs it, later joiners visit and
-- keep their profile for a later promotion.
function CampService.open(player: Player, profile: Profile, persistent: boolean)
	local member: Member = { profile = profile, persistent = persistent }
	members[player] = member
	player:SetAttribute("Saving", persistent)
	local role = Plots.join(roles, player.UserId)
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
	if role == "visitor" then
		tell(player, `Visiting {directorName()}'s camp`)
	end
	if not persistent then
		tell(player, "Progress can't be saved right now: this session won't be kept")
	end
end

-- A visitor just leaves; a leaving director's camp is torn down and handed to the earliest visitor.
function CampService.close(player: Player)
	if not members[player] then
		return
	end
	members[player] = nil
	local camp = running
	if camp and camp.player == player then
		stopCamp(camp)
	end
	promote(Plots.leave(roles, player.UserId))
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
	remotes.Parent = ReplicatedStorage

	campModel = CampBuilder.build()
	-- Counselors live outside Dynamic, so rebuilding the structures never respawns them.
	local counselorFolder = Instance.new("Folder")
	counselorFolder.Name = "Counselors"
	counselorFolder.Parent = campModel
	showSites(nil)
	buildOutfitPreviews()

	-- The client only asks; every argument is checked here, and spending is rate limited. Only the
	-- director buys.
	buy.OnServerEvent:Connect(function(player: Player, kind: unknown, arg: unknown)
		local camp = running
		if not camp or camp.player ~= player or not Plots.canBuy(roles, player.UserId) or type(kind) ~= "string" then
			return
		end
		guarded(camp, function()
			if kind == "cabin" then
				buyCabin(camp)
			elseif kind == "counselor" then
				hireCounselor(camp)
			elseif kind == "activity" and type(arg) == "string" and Economy.activity(arg) then
				buyActivity(camp, arg)
			elseif kind == "rebirth" then
				rebirth(camp)
			elseif kind == "outfit" and type(arg) == "string" and Outfits.get(arg) then
				buyOutfit(camp, arg)
			elseif kind == "wear" and type(arg) == "string" and Outfits.get(arg) then
				wearOutfit(camp, arg)
			end
		end)
	end)

	Players.PlayerRemoving:Connect(CampService.close)
	RunService.Heartbeat:Connect(stepWalks)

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
