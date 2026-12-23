--!nocheck
-- Plays one camp, alone, through the real server code on the stand-ins of tests/roblox.luau, and counts what it took.
-- The player acts only as a client can: the remote the HUD's shop sends, and prompts it has walked to. It decides from
-- what the HUD and the world show. Counting (the books, the exact stars behind the income) never feeds a decision.
-- Where the stand-ins force an exception:
--   * `press` puts the character on the prompt and fires it. The player walks into reach first, holds it as long as it
--     asks, and is put back where it stood.
--   * nothing here moves a character, so the walk is Routes.path's (the trails, as campers walk them) at the
--     character's own WalkSpeed. No tree, slope, door, jump or other camper slows it, and falling is not a thing.
--   * the server is asked for no refusal text: a purchase the shop still offers a second later counts as refused.
-- Not --!strict: the stand-ins take any property.

local Economy = require("../../src/shared/Economy")
local Legs = require("./legs")
local Players = require("./players")
local Rating = require("../../src/shared/Rating")
local Report = require("./report")
local Roblox = require("../roblox")
local Routes = require("../../src/shared/Routes")
local Seasons = require("../../src/shared/Seasons")
local Speed = require("../../src/shared/Speed")
local lune = require("@lune/roblox")

local config = Economy.DEFAULT
local FRAME = 1 / 4 -- seconds a step
local TICK = 0.5 -- the server's tick, and how often the player looks
local PAD_REACH = 9 -- a prompt's own reach is 10
local IDLE_EVERY = { 150, 450 } -- seconds from the end of one break to the next
local ASK_AGAIN = 60 -- seconds until a missing camper left alone is thought of again
local USER = 11
local GIVE_UP_HOURS = 60

local Play = {}

-- Seeded draws of the player's own, apart from the server's.
local function dice(seed: number)
	local state = seed * 7919 % 2147483646 + 1
	local function number(low: number, high: number): number
		state = state * 16807 % 2147483647
		return low + (high - low) * (state - 1) / 2147483646
	end
	number(0, 1)
	return number
end

-- options: knobs, seed; hours (give up there, GIVE_UP_HOURS if not said) or minutes (a short look, for the spec);
-- frame; swaps (Roblox.new's: the server gets them, the player's own reads stay the real modules, and none of those is
-- ever swapped); instant (walks take no time: a check, not a player).
function Play.run(options)
	local knobs = options.knobs
	local frame = options.frame or FRAME
	local number = dice(options.seed)
	local function integer(low, high)
		return math.min(low + math.floor(number(0, 1) * (high - low + 1)), high)
	end
	local world = Roblox.new(options.seed, nil, options.swaps)
	local problems = {}
	local function problem(text)
		if #problems < 10 then
			table.insert(problems, `{world.now} s: {text}`)
		end
	end

	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
		world.step(frame)
	end
	local state = world.ReplicatedStorage.CampState
	local camp = world.workspace.Camp
	local me = world.join("Player", USER)
	while state:GetAttribute("Activities") == nil and #world.errors == 0 and world.now < 90 do
		world.step(frame)
	end
	local start = me.Character.PrimaryPart.Position
	local legs = Legs.new(start.X, start.Z)

	-- What the HUD shows ---------------------------------------------------------------------------

	local function list(name)
		local text = state:GetAttribute(name)
		return if text == "" then {} else string.split(text, ",")
	end
	local function look(): Players.Seen
		local levels = {}
		for slot, level in list("CabinLevels") do
			levels[slot] = tonumber(level)
		end
		return {
			cash = state:GetAttribute("Cash"),
			income = state:GetAttribute("IncomePerMinute"),
			multiplier = state:GetAttribute("Multiplier"),
			stars = state:GetAttribute("Stars"),
			campers = state:GetAttribute("Campers"),
			levels = levels,
			counselors = state:GetAttribute("Counselors"),
			canHire = state:GetAttribute("CanHire"),
			rebirths = state:GetAttribute("Rebirths"),
			activities = list("Activities"),
		}
	end

	-- Counting -------------------------------------------------------------------------------------

	local seasons = {}
	local season
	local boughtAt, cashSince -- the last purchase, and the cash at every tick since
	local before: { [string]: boolean } = {} -- the sites owned as the last season ended
	local function openSeason(rebirths)
		season = {
			season = Seasons.season(rebirths),
			started = world.now,
			purchases = 0,
			hired = 0,
			bought = {},
			lost = 0,
			broughtBack = 0,
			calledBack = 0,
			fights = 0,
			brokeUp = 0,
			counselorBrokeUp = 0,
			stormedOff = 0,
			arrivals = 0,
			ticks = 0,
			starTicks = {},
			lowest = 5,
			starSum = 0,
			moodSum = 0,
			moodTicks = 0,
			missingSum = 0,
			paidBeds = 0,
			beds = 0,
			walkPads = 0,
			walkTroubles = 0,
			idle = 0,
			rebuy = 0,
			rebuildMinutes = if next(before) then nil else 0,
		}
		boughtAt, cashSince = world.now, {}
		table.insert(seasons, season)
	end
	local function closeSeason(done)
		local s = season
		local minutes = (world.now - s.started) / 60
		s.done = done
		s.minutes = minutes
		s.longestWait, s.longestWaitFor, s.moneyWait, s.moneyWaitFor, s.late = 0, "", 0, "", 0
		for _, purchase in s.bought do
			if purchase.wait > s.longestWait then
				s.longestWait, s.longestWaitFor = purchase.wait, purchase.key
			end
			if purchase.money > s.moneyWait then
				s.moneyWait, s.moneyWaitFor = purchase.money, purchase.key
			end
			s.late += purchase.wait - purchase.money
		end
		-- Two meanings, never mixed: the share of the season spent waiting for sites owned before, and the share during
		-- which any of them was still missing (Pacing's rebuildMinutes; all of it when one never came back).
		s.rebuyShare = s.rebuy / math.max(minutes, 1e-9)
		s.missingShare = (s.rebuildMinutes or minutes) / math.max(minutes, 1e-9)
		local half, seen = -0.5, 0 -- the median of the half stars shown
		while seen * 2 < s.ticks do
			half += 0.5
			seen += s.starTicks[half] or 0
		end
		s.stars = half
		s.meanStars = s.starSum / math.max(s.ticks, 1)
		s.mood = s.moodSum / math.max(s.moodTicks, 1)
		s.missing = s.missingSum / math.max(s.ticks, 1)
		s.bedsPaid = s.paidBeds / math.max(s.beds, 1)
		s.bedCount = s.beds / math.max(s.ticks, 1)
		for _, drop in { "starTicks", "starSum", "moodSum", "moodTicks", "missingSum", "paidBeds", "beds", "started" } do
			s[drop] = nil
		end
		s.ticks = nil
	end
	openSeason(0)

	-- The books: what the prices say the camp has, against what the server shows, at every tick.
	local books = { cash = config.startingCash, stars = 3, off = 0, checked = 0 }
	local known = {}
	world.onSet(state, "Activities", function()
		local present, missing = 0, 0
		for _, model in camp.Campers:GetChildren() do
			local multiplier = state:GetAttribute("Multiplier")
			if not known[model] then
				known[model] = true
				books.cash += Economy.fee(config, books.stars, multiplier)
				season.arrivals += 1
			end
			local status = model:GetAttribute("Status")
			if model:GetAttribute("Missing") then
				missing += 1
			elseif status ~= "Going home" and status ~= "Waiting for a ride" then
				present += 1
			end
		end
		local perMinute, multiplier = state:GetAttribute("IncomePerMinute"), state:GetAttribute("Multiplier")
		local activities = list("Activities")
		local have = {}
		for _, id in activities do
			have[id] = true
		end
		local rating = {
			happiness = 1,
			present = present,
			missing = missing,
			activitiesOwned = #activities,
			activitiesTotal = Seasons.activitiesTotal(state:GetAttribute("Rebirths"), have),
		}
		if perMinute > 0 then
			local perCamper = perMinute / Economy.incomePerMinute(config, present, 0, multiplier)
			books.stars = math.clamp((perCamper - 1) / config.tuitionPerStar, 0, 5)
			-- The happiness that would give these stars with nobody missing and no fight.
			season.moodSum += math.clamp((books.stars - rating.activitiesOwned / rating.activitiesTotal * 2) / 3, 0, 1)
			season.moodTicks += 1
		else
			books.stars = Rating.stars(rating)
		end
		books.cash += perMinute / 60 * TICK
		books.checked += 1
		local shown = state:GetAttribute("Cash")
		if math.abs(shown + 0.5 - books.cash) > 0.5 + 1e-3 then
			books.off += 1
			problem(`${shown} shown, ${books.cash} by the prices`)
			books.cash = shown
		end
		season.ticks += 1
		season.starSum += books.stars
		local half = state:GetAttribute("Stars")
		season.starTicks[half] = (season.starTicks[half] or 0) + 1
		season.lowest = math.min(season.lowest, half)
		season.missingSum += missing
		season.paidBeds += present
		season.beds += state:GetAttribute("Capacity")
		table.insert(cashSince, { at = world.now, cash = shown })
	end)

	local heard = 0
	local function listen()
		local told = world.told[me] or {}
		for i = heard + 1, #told do
			local line = told[i]
			if string.find(line, " wandered off!", 1, true) or string.find(line, " ran off!", 1, true) then
				season.lost += 1
			elseif string.find(line, " are fighting!", 1, true) then
				season.fights += 1
			elseif string.find(line, "^A counselor broke up") then
				season.counselorBrokeUp += 1
			elseif string.find(line, " stormed off after a fight!", 1, true) then
				season.stormedOff += 1
			end
		end
		heard = #told
	end

	-- The player -----------------------------------------------------------------------------------

	local refused, fastest = 0, 0
	local job -- what the player is doing: one thing at a time
	local target -- the offer it is saving for
	local canSince -- when it will have noticed it can afford that
	local shopping = false -- just bought something, so its eye is on the cash
	local quietUntil = 0
	local nextIdle = world.now + number(IDLE_EVERY[1], IDLE_EVERY[2])
	local minds: { [any]: any } = {} -- what it knows of each trouble

	local function around(seconds)
		return seconds * number(0.5, 1.5)
	end
	local function height()
		return Legs.floor(legs.x, legs.z) + 3
	end
	local function near(at, reach)
		return ((at.X - legs.x) ^ 2 + (at.Y - height()) ^ 2 + (at.Z - legs.z) ^ 2) ^ 0.5 <= reach
	end
	local function headFor(at)
		if options.instant then
			legs.x, legs.z = at.X, at.Z
			return
		end
		legs:go(Routes.path(legs.x, legs.z, at.X, at.Z))
		job.to = at
	end
	local function press(prompt)
		local stood = me.Character.PrimaryPart.CFrame
		world.press(me, prompt)
		me.Character:PivotTo(stood)
	end

	-- Each trouble the player could know of: a fight or missing camper from the camper list, and a camper slipping away
	-- only by the prompt that shows within its reach.
	local function troubles()
		local found = {}
		for _, anchor in camp.Fights:GetChildren() do
			local prompt = anchor:FindFirstChildWhichIsA("ProximityPrompt")
			if prompt then
				table.insert(found, { key = anchor, kind = "fight", part = anchor, prompt = prompt })
			end
		end
		for _, model in camp.Campers:GetChildren() do
			local part = model.PrimaryPart
			local prompt = part:FindFirstChildWhichIsA("ProximityPrompt")
			if prompt and prompt.ActionText == "Bring back" then
				table.insert(found, { key = prompt, kind = "missing", part = part, prompt = prompt })
			elseif prompt and prompt.ActionText == "Call back" then
				local mind = minds[prompt]
				if (mind and mind.at) or near(part.Position, prompt.MaxActivationDistance) then
					table.insert(found, { key = prompt, kind = "stray", part = part, prompt = prompt })
				end
			end
		end
		return found
	end
	local FIRST = { stray = 1, missing = 2, fight = 3 }
	local function worst()
		local pick, best
		for _, trouble in troubles() do
			local mind = minds[trouble.key]
			if not mind then
				mind = { at = world.now + around(knobs.noticeTrouble) }
				minds[trouble.key] = mind
			end
			if world.now >= mind.at then
				if mind.goes == nil or (trouble.kind == "missing" and not mind.goes and world.now >= mind.again) then
					mind.goes = number(0, 1) < knobs.goes
					mind.again = world.now + ASK_AGAIN
				end
				local at = trouble.part.Position
				local far = FIRST[trouble.kind] * 1e6 + ((at.X - legs.x) ^ 2 + (at.Z - legs.z) ^ 2) ^ 0.5
				if mind.goes and (not best or far < best) then
					pick, best = trouble, far
				end
			end
		end
		return pick
	end

	local function record(offer, seen)
		local now = world.now
		local wait = (now - boughtAt) / 60
		local money = Report.moneyWait(cashSince, boughtAt, offer.price) / 60
		table.insert(season.bought, {
			key = if offer.key == "cabin" then `cabin {#seen.levels + 1}` else offer.key,
			at = (now - season.started) / 60,
			price = offer.price,
			wait = wait,
			money = math.min(money, wait),
		})
		season.purchases += 1
		season.hired += if offer.key == "counselor" then 1 else 0
		if offer.site and before[offer.site] then
			season.rebuy += wait
		end
		boughtAt, cashSince = now, {}
		books.cash -= offer.price
		if offer.key == "season" then
			local owned = Seasons.ownedSites(#seen.levels, seen.activities)
			closeSeason(true)
			before = owned
			books.cash = config.startingCash
			known = {}
			minds = {}
			openSeason(seen.rebirths + 1)
		end
		job = nil
		target, canSince = nil, nil
		shopping = true
		quietUntil = now + 2 * TICK -- until the HUD shows it
	end

	local function padFor(offer)
		for _, part in camp.Dynamic:GetChildren() do
			local prompt = part:FindFirstChildWhichIsA("ProximityPrompt")
			if
				prompt
				and prompt.ActionText == offer.action
				and string.sub(prompt.ObjectText, 1, #offer.title) == offer.title
			then
				return part, prompt
			end
		end
		return nil
	end

	local asked -- the last purchase, checked once the HUD has caught up
	local function buy(offer, seen, send)
		asked = { key = offer.key, price = offer.price, rebirths = seen.rebirths, by = world.now + 2 * TICK }
		send()
		record(offer, seen)
	end

	-- What the player does while it has a job.
	local function carryOn(seen)
		local now = world.now
		if job.kind == "idle" then
			season.idle += TICK
			if now >= job.ends then
				job = nil
				nextIdle = now + number(IDLE_EVERY[1], IDLE_EVERY[2])
			end
		elseif job.kind == "tap" then
			if now >= job.ends then
				local offer = job.offer
				if offer.kind == "shoes" then
					world.ask(me, "shoes")
					books.cash -= offer.price
					job, quietUntil = nil, now + 2 * TICK
				else
					buy(offer, seen, function()
						world.ask(me, offer.kind, table.unpack(offer.args))
					end)
				end
			end
		else
			local prompt = job.prompt
			if prompt.Parent == nil then
				job = nil -- it ended without us
				legs:stop()
				return
			end
			local at = job.part.Position
			if job.holdEnds then
				if now >= job.holdEnds and near(at, job.reach) then
					local done = job
					job = nil
					if done.kind == "pad" then
						buy(done.offer, seen, function()
							press(prompt)
						end)
					else
						press(prompt)
						if prompt.Parent ~= nil then
							problem(`a "{prompt.ActionText}" did nothing`)
						elseif done.kind == "fight" then
							season.brokeUp += 1
						elseif done.kind == "missing" then
							season.broughtBack += 1
						else
							season.calledBack += 1
						end
					end
				elseif not near(at, job.reach) then
					job.holdEnds = nil -- it walked off
				end
			elseif near(at, job.reach - 1) then
				legs:stop()
				job.holdEnds = now + prompt.HoldDuration
			elseif not legs.walking or (at - job.to).Magnitude > 4 then
				job.tries = (job.tries or 0) + (if legs.walking then 0 else 1)
				if job.tries > 20 then
					problem(`couldn't reach "{prompt.ActionText}" at {at} from {legs.x}, {legs.z}`)
					job = nil
					return
				end
				headFor(at)
			end
			if job and legs.walking then
				local key = if job.kind == "pad" then "walkPads" else "walkTroubles"
				season[key] += TICK
			end
		end
	end

	-- The purchase it has noticed it can afford, as a job; nil when there is none.
	local function shop(seen)
		local now = world.now
		if now < quietUntil then
			return nil
		end
		local shoes = Speed.DEFAULT.shoesCost
		if
			seen.cash >= shoes
			and shoes <= knobs.shoesMinutes * seen.income
			and me:GetAttribute("TrailShoes") ~= true
		then
			return { kind = "tap", ends = now + around(knobs.tap), offer = { kind = "shoes", price = shoes } }
		end
		local offers = Players.offers(seen)
		local chosen = Players.choose(knobs.order, seen, offers, integer)
		if knobs.order == "whim" and target and not (chosen and chosen.key == "season") then
			for _, offer in offers do
				if offer.key == target.key then
					chosen = offer -- the mind is made up
				end
			end
		end
		target = chosen
		if not target or seen.cash < target.price then
			canSince, shopping = nil, false
			return nil
		end
		canSince = canSince or now + (if shopping then 0 else around(knobs.noticeCash))
		if now < canSince then
			return nil
		end
		if number(0, 1) < knobs.shopPanel then
			return { kind = "tap", ends = now + around(knobs.tap), offer = target }
		end
		local part, prompt = padFor(target)
		if not part then
			problem(`no pad for {target.key}`)
			return nil
		end
		return { kind = "pad", part = part, prompt = prompt, offer = target, reach = PAD_REACH }
	end

	-- What a free player starts on: a trouble it knows of or a purchase (its `first` knob says which goes before), or a
	-- break that is due.
	local function setOut(seen)
		local now = world.now
		local trouble, sale = worst(), shop(seen)
		local what = Players.next(knobs.first, trouble ~= nil, sale ~= nil)
		if what == "shop" then
			job = sale
		elseif what == "trouble" then
			job = { kind = trouble.kind, part = trouble.part, prompt = trouble.prompt }
			job.reach = trouble.prompt.MaxActivationDistance
		elseif now >= nextIdle and knobs.idleShare > 0 then
			local length = (IDLE_EVERY[1] + IDLE_EVERY[2]) / 2 * knobs.idleShare / (1 - knobs.idleShare)
			job = { kind = "idle", ends = now + around(length) }
		end
		if job and job.part then
			headFor(job.part.Position)
		end
	end

	-- The run ----------------------------------------------------------------------------------------

	local ends = world.now + (if options.minutes then options.minutes * 60 else (options.hours or GIVE_UP_HOURS) * 3600)
	local finished = false
	while world.now < ends and #world.errors + #world.warnings == 0 do
		world.step(frame)
		if legs.walking then
			local speed = me.Character.Humanoid.WalkSpeed / knobs.detour
			local walked = legs.walked
			legs:step(speed * frame)
			fastest = math.max(fastest, (legs.walked - walked) / frame)
		end
		if world.now % TICK == 0 then
			me.Character:PivotTo(lune.CFrame.new(legs.x, height(), legs.z))
			listen()
			local seen = look()
			if asked and world.now >= asked.by then
				if asked.key == "season" and seen.rebirths == asked.rebirths then
					refused += 1
				elseif asked.key ~= "season" then
					for _, offer in Players.offers(seen) do
						refused += if offer.key == asked.key and offer.price == asked.price then 1 else 0
					end
				end
				asked = nil
			end
			if season.rebuildMinutes == nil then
				local owned = Seasons.ownedSites(#seen.levels, seen.activities)
				local all = seen.rebirths + 1 == season.season
				for id in before do
					all = all and owned[id] == true
				end
				season.rebuildMinutes = if all then (world.now - season.started) / 60 else nil
			end
			if Players.finished(seen) then
				finished = true
				break
			end
			if job then
				carryOn(seen)
			else
				setOut(seen)
			end
		end
	end
	closeSeason(finished)
	for _, text in world.errors do
		problem(text)
	end
	for _, text in world.warnings do
		problem(`warning: {text}`)
	end
	return {
		seed = options.seed,
		seasons = seasons,
		problems = problems,
		refused = refused,
		fastest = fastest,
		booksOff = books.off,
		booksChecked = books.checked,
		finished = finished,
	}
end

return table.freeze(Play)
