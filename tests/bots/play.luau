--!nocheck
-- Plays one camp, alone, through the real server code on the stand-ins of tests/roblox.luau, and counts what it took.
-- The player acts only as a client can: the remote the HUD's shop sends, and prompts it has walked to. It decides from
-- what the HUD and the world show. Counting (the books, the exact stars behind the income) never feeds a decision.
-- Where the stand-ins force an exception:
--   * `press` puts the character on the prompt and fires it. The player walks into reach first, holds it as long as it
--     asks, and is put back where it stood.
--   * nothing here moves a character, so it is moved along Legs.route at its own WalkSpeed: straight where the ground
--     is open, else by the campers' trails. No tree, door, jump or other camper slows it, and falling is not a thing.
--   * the server is asked for no refusal text: a purchase the shop still offers a second later counts as refused.
-- Not --!strict: the stand-ins take any property.

local Book = require("./book")
local Economy = require("../../src/shared/Economy")
local Legs = require("./legs")
local Players = require("./players")
local Rating = require("../../src/shared/Rating")
local Roblox = require("../roblox")
local Seasons = require("../../src/shared/Seasons")
local Speed = require("../../src/shared/Speed")
local lune = require("@lune/roblox")

local config = Economy.DEFAULT
local FRAME = 1 / 4 -- seconds a step; TICK is a whole number of them
local TICK = 0.5 -- the server's tick, and how often the player looks
local PAD_REACH = 9 -- a prompt's own reach is 10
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

-- options: knobs, order, seed; hours (give up there, GIVE_UP_HOURS if not said) or minutes (a short look, for the spec);
-- walk ("trails" or "banks", see Legs.route) or instant (walks take no time: a check, not a player); save (the camp it
-- starts from, in its first season); swaps (Roblox.new's: the server gets them, the player's own reads stay the real modules, and none
-- of those is ever swapped) and forced (Switches.swaps).
function Play.run(options)
	local knobs = options.knobs
	local number = dice(options.seed)
	local world = Roblox.new(options.seed, { [`player_{USER}`] = options.save }, options.swaps)
	local problems = {}
	local function problem(text)
		if #problems < 10 then
			table.insert(problems, `{world.now} s: {text}`)
		end
	end

	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") and #world.errors == 0 and world.now < 60 do
		world.step(FRAME)
	end
	local state = world.ReplicatedStorage.CampState
	local camp = world.workspace.Camp
	local me = world.join("Player", USER)
	while state:GetAttribute("Activities") == nil and #world.errors == 0 and world.now < 90 do
		world.step(FRAME)
	end
	local start = me.Character.PrimaryPart.Position
	local legs = Legs.new(start.X, start.Z, knobs.detour)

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
	local before: { [string]: boolean } = {} -- the sites owned as the last season ended
	local book = Book.new(Seasons.season(0), world.now, before)

	-- The books: what the prices say the camp has, against what the server shows, at every tick.
	local books =
		{ cash = if options.save then options.save.cash else config.startingCash, stars = 3, off = 0, checked = 0 }
	local known = {}
	world.onSet(state, "Activities", function()
		local present, missing = 0, 0
		for _, model in camp.Campers:GetChildren() do
			local multiplier = state:GetAttribute("Multiplier")
			if not known[model] then
				known[model] = true
				books.cash += Economy.fee(config, books.stars, multiplier)
				book.count.arrivals += 1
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
		book:tick(world.now, {
			cash = shown,
			stars = state:GetAttribute("Stars"),
			present = present,
			missing = missing,
			beds = state:GetAttribute("Capacity"),
		})
	end)

	local heard = 0
	local forced = options.forced or { count = 0 }
	local function listen()
		local told = world.told[me] or {}
		for i = heard + 1, #told do
			local line = told[i]
			if string.find(line, " wandered off!", 1, true) or string.find(line, " ran off!", 1, true) then
				book.count.lost += 1
			elseif string.find(line, " are fighting!", 1, true) then
				book.count.fights += 1
			elseif string.find(line, "^A counselor broke up") then
				if forced.count > 0 then
					forced.count -= 1 -- the switch's doing, not a counselor's
				else
					book.count.counselorBrokeUp += 1
				end
			elseif string.find(line, " stormed off after a fight!", 1, true) then
				book.count.stormedOff += 1
			end
		end
		heard = #told
	end

	-- The player -----------------------------------------------------------------------------------

	local refused, fastest = 0, 0
	local job -- what the player is doing: one thing at a time
	local canSince -- when it will have noticed it can afford that
	local shopping = false -- just bought something, so its eye is on the cash
	local quietUntil = 0
	local restDue = Players.restDue(world.now, number)
	local minds = {} -- what it made of each trouble (Players.goes)

	local function headFor(at)
		if options.instant then
			legs.x, legs.z = at.X, at.Z
			return
		end
		legs:go(Legs.route(legs.x, legs.z, at.X, at.Z, options.walk))
		job.to = at
	end
	local function press(prompt)
		local stood = me.Character.PrimaryPart.CFrame
		world.press(me, prompt)
		me.Character:PivotTo(stood)
	end

	-- Each trouble the player can know of.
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
				local near = legs:off(part.Position) <= prompt.MaxActivationDistance
				if Players.knows("stray", minds[prompt] ~= nil, near) then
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
			if Players.goes(minds, trouble.key, trouble.kind, world.now, knobs, number) then
				local at = trouble.part.Position
				local far = FIRST[trouble.kind] * 1e6 + ((at.X - legs.x) ^ 2 + (at.Z - legs.z) ^ 2) ^ 0.5
				if not best or far < best then
					pick, best = trouble, far
				end
			end
		end
		return pick
	end

	local function record(offer, seen)
		local now = world.now
		book:buy(now, offer, if offer.key == "cabin" then `cabin {#seen.levels + 1}` else offer.key)
		books.cash -= offer.price
		if offer.key == "season" then
			table.insert(seasons, book:close(now, true))
			before = Seasons.ownedSites(#seen.levels, seen.activities)
			book = Book.new(Seasons.season(seen.rebirths + 1), now, before)
			books.cash = config.startingCash
			known = {}
			minds = {}
		end
		job = nil
		canSince = nil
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
			if now >= job.ends then
				job = nil
				restDue = Players.restDue(now, number)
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
			local what = Players.hold(job, now, prompt.HoldDuration, legs:off(at), job.reach)
			if what == "done" then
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
						book.count.brokeUp += 1
					elseif done.kind == "missing" then
						book.count.broughtBack += 1
					else
						book.count.calledBack += 1
					end
				end
			elseif what == "hold" then
				legs:stop()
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
				book.count[key] += TICK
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
			return {
				kind = "tap",
				ends = now + Players.around(knobs.tap, number),
				offer = { kind = "shoes", price = shoes },
			}
		end
		local target = Players.choose(options.order, seen, Players.offers(seen))
		if not target or seen.cash < target.price then
			canSince, shopping = nil, false
			return nil
		end
		canSince = canSince or now + (if shopping then 0 else Players.around(knobs.noticeCash, number))
		if now < canSince then
			return nil
		end
		if number(0, 1) < knobs.shopPanel then
			return { kind = "tap", ends = now + Players.around(knobs.tap, number), offer = target }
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
		else
			local ends = Players.rest(knobs, now, restDue, number)
			job = if ends then { kind = "idle", ends = ends } else nil
		end
		if job and job.part then
			headFor(job.part.Position)
		end
	end

	-- The run ----------------------------------------------------------------------------------------

	local ends = world.now + (if options.minutes then options.minutes * 60 else (options.hours or GIVE_UP_HOURS) * 3600)
	local finished = false
	while world.now < ends and #world.errors + #world.warnings == 0 do
		world.step(FRAME)
		if legs.walking then
			local walked = legs.walked
			legs:step(me.Character.Humanoid.WalkSpeed * FRAME)
			fastest = math.max(fastest, (legs.walked - walked) / FRAME)
		end
		if world.now % TICK == 0 then
			me.Character:PivotTo(lune.CFrame.new(legs.x, legs:height(), legs.z))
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
			book:owned(world.now, seen.rebirths + 1, Seasons.ownedSites(#seen.levels, seen.activities))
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
	table.insert(seasons, book:close(world.now, finished))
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
