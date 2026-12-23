--!nocheck
-- Plays the real server code (src/server, on the stand-ins in tests/roblox.luau) with the Head Counselor game pass: the
-- extra counselor the director's camp gets for it, and nothing for the camp when only staff own it. The tracker beam to
-- a missing camper is the client's, which isn't run here: all it reads is the player's attribute.

local lune = require("@lune/roblox")
local Economy = require("../src/shared/Economy")
local Harness = require("./harness")
local Looks = require("../src/shared/Looks")
local Outfits = require("../src/shared/Outfits")
local Products = require("../src/shared/Products")
local Roblox = require("./roblox")
local SaveData = require("../src/shared/SaveData")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local config = Economy.DEFAULT
local FRAME = 1 / 4
local ANN, BEN = 11, 22
local PASS = Products.gamePasses.headCounselor
local PURSE = 1e7
-- The starting camp: one lodge, more beds than one counselor watches and no more than two do.
local BEDS = Economy.capacity(config, { 1 })
local SLOTS = config.counselorSupervises
assert(BEDS > SLOTS and Economy.maxCounselors(config, BEDS) == 2, "these tests are written for a two counselor camp")

-- A server with Ann directing and Ben on her staff. `owners` own the pass before they join; `with` replaces fields of
-- Ann's save.
local function open(owners: { number }, with: { [string]: any }?): any
	local profile = SaveData.default(PURSE, 1)
	for field, value in with or {} do
		profile[field] = value
	end
	local world = Roblox.new(1, { [`player_{ANN}`] = profile })
	for _, id in owners do
		world.passes[id] = { [PASS] = true }
	end
	world.start()
	while not world.ReplicatedStorage:FindFirstChild("OutfitPreviews") do
		assert(#world.errors == 0 and world.now < 60, `the server didn't start: {world.errors[1]}`)
		world.step(FRAME)
	end
	local ann = world.join("Ann", ANN)
	for _ = 1, 8 do
		world.step(FRAME) -- the first whose save has loaded directs
	end
	local ben = world.join("Ben", BEN)
	local here = { world = world, ann = ann, ben = ben, state = world.ReplicatedStorage.CampState }
	function here.run(seconds: number)
		local ends = world.now + seconds
		while world.now < ends do
			world.step(FRAME)
		end
	end
	function here.figures(): { any }
		local list = world.workspace.Camp.Counselors:GetChildren()
		table.sort(list, function(a, b)
			return a.Name < b.Name
		end)
		return list
	end
	-- The names of the figures, the ones labelled Head Counselor marked.
	function here.roster(): string
		local list = {}
		for _, figure in here.figures() do
			local label = figure.PrimaryPart:FindFirstChild("HeadLabel")
			local head = label and label:FindFirstChildOfClass("TextLabel").Text == "Head Counselor"
			table.insert(list, if head then `{figure.Name} (head)` else figure.Name)
		end
		return table.concat(list, ", ")
	end
	-- Asks the HUD's way for the next counselor, and says how many are hired afterwards.
	function here.hire(): number
		here.run(1)
		world.ask(ann, "counselor", here.state:GetAttribute("Counselors") + 1)
		here.run(1)
		return here.state:GetAttribute("Counselors")
	end
	function here.hirePad(): boolean
		for _, found in world.workspace.Camp:GetDescendants() do
			if found.ClassName == "ProximityPrompt" and found.ActionText == "Hire" then
				return true
			end
		end
		return false
	end
	here.run(2)
	return here
end

local function shirt(figure: any): string
	return tostring(figure.UpperTorso.Color)
end
local function colour(isHead: boolean): string
	local c = Looks.counselor(1, isHead, Outfits.CATALOG[1].id).shirt -- the free one a new camp wears
	return tostring(lune.Color3.fromRGB(c[1], c[2], c[3]))
end

-- Lets the camp run with nothing to do and says, by order of arrival, which campers slipped away. Over before anyone
-- is due home.
local function strayers(at: any): { [number]: boolean }
	local came: { any } = {}
	local order: { [any]: number } = {}
	local strayed: { [number]: boolean } = {}
	local ends = at.world.now + 500
	while at.world.now < ends do
		at.world.step(FRAME)
		for _, camper in at.world.workspace.Camp.Campers:GetChildren() do
			if not order[camper] then
				table.insert(came, camper)
				order[camper] = #came
			end
			if camper:GetAttribute("Missing") then
				strayed[order[camper]] = true
			end
		end
	end
	assert(#came == BEDS, `the lodge didn't fill: {#came} came`)
	assert(at.world.errors[1] == nil, at.world.errors[1])
	return strayed
end
local function among(strayed: { [number]: boolean }, first: number, last: number): number
	local count = 0
	for n = first, last do
		count += if strayed[n] then 1 else 0
	end
	return count
end

describe("a director with the Head Counselor pass", function()
	local at = open({ ANN })

	it("has a counselor nobody hired, labelled and in the darker shirt", function()
		expect(at.roster()).toBe("Counselor 1 (head)")
		expect(at.state:GetAttribute("Counselors")).toBe(0)
		expect(shirt(at.figures()[1])).toBe(colour(true))
		expect(colour(true) ~= colour(false)).toBe(true)
	end)

	it("has it walk the camp like any counselor", function()
		local figure = at.figures()[1]
		local from = figure.PrimaryPart.Position
		at.run(60)
		expect((figure.PrimaryPart.Position - from).Magnitude > 1).toBe(true)
	end)

	it("can hire one counselor fewer: it takes a place against the beds", function()
		expect(at.state:GetAttribute("CanHire")).toBe(true)
		expect(at.hire()).toBe(1)
		expect(at.state:GetAttribute("CanHire")).toBe(false)
		expect(at.hirePad()).toBe(false)
		expect(at.hire()).toBe(1)
		expect(at.roster()).toBe("Counselor 1 (head), Counselor 2")
		expect(shirt(at.figures()[2])).toBe(colour(false))
	end)

	it("keeps it through a new season, which sends the hired ones home", function()
		expect(at.state:GetAttribute("Counselors")).toBe(1)
		at.world.ask(at.ann, "activity", "messHall")
		at.run(1)
		at.world.ask(at.ann, "activity", "campfire")
		at.run(1)
		at.world.ask(at.ann, "activity", "hammocks")
		at.run(1)
		at.world.ask(at.ann, "rebirth")
		at.run(1)
		expect(at.state:GetAttribute("Rebirths")).toBe(1)
		expect(at.roster()).toBe("Counselor 1 (head)")
	end)

	it("takes it along on leaving: the staff member who takes over has none", function()
		at.world.leave(at.ann)
		at.run(2)
		expect(at.roster()).toBe("")
		at.world.ask(at.ben, "activity", "messHall")
		at.run(1)
		expect(at.state:GetAttribute("Activities")).toBe("messHall") -- Ben's camp is open, and has no counselor
		expect(at.world.errors).toEqual({})
	end)
end)

describe("campers under the Head Counselor pass's counselor", function()
	it("are watched: the first to arrive, as many as one counselor can, never slip away", function()
		local strayed = strayers(open({ ANN }))
		expect(among(strayed, 1, SLOTS)).toBe(0)
		expect(among(strayed, SLOTS + 1, BEDS) > 0).toBe(true) -- it is no more than one counselor
	end)

	it("would slip away without it", function()
		expect(among(strayers(open({})), 1, SLOTS) > 0).toBe(true)
	end)
end)

describe("a director buying the Head Counselor pass mid-run", function()
	local function buy(at: any)
		at.world.passes[ANN] = { [PASS] = true }
		at.world.passPrompt(at.ann, PASS, true)
		at.run(2)
	end

	it("gets the counselor at once", function()
		local at = open({})
		expect(at.roster()).toBe("")
		buy(at)
		expect(at.roster()).toBe("Counselor 1 (head)")
		expect(at.state:GetAttribute("Counselors")).toBe(0)
	end)

	it("has the one already hired made head, and no more to hire", function()
		local at = open({})
		expect(at.hire()).toBe(1)
		local first = at.figures()[1]
		expect(shirt(first)).toBe(colour(false))
		expect(at.hirePad()).toBe(true)
		buy(at)
		expect(at.roster()).toBe("Counselor 1 (head), Counselor 2")
		expect(at.figures()[1]).toBe(first) -- the same figure, not a new one
		expect(shirt(first)).toBe(colour(true))
		expect(at.state:GetAttribute("CanHire")).toBe(false)
		expect(at.hirePad()).toBe(false)
	end)

	it("keeps both of two hired, one more than the beds need", function()
		local at = open({}, { counselors = 2 })
		buy(at)
		expect(at.roster()).toBe("Counselor 1 (head), Counselor 2, Counselor 3")
		expect(at.state:GetAttribute("Counselors")).toBe(2)
		expect(at.world.errors).toEqual({})
	end)
end)

describe("staff with the Head Counselor pass, under a director without it", function()
	local at = open({ BEN })

	it("have the pass, which the tracker beam reads", function()
		expect(at.ben:GetAttribute("HeadCounselor")).toBe(true)
		expect(at.ann:GetAttribute("HeadCounselor")).toBe(false)
	end)

	it("bring the camp no counselor when they join", function()
		expect(at.roster()).toBe("")
	end)

	it("bring it none when they buy the pass mid-run", function()
		local later = open({})
		expect(later.ben:GetAttribute("HeadCounselor")).toBe(false)
		later.world.passes[BEN] = { [PASS] = true }
		later.world.passPrompt(later.ben, PASS, true)
		later.run(2)
		expect(later.ben:GetAttribute("HeadCounselor")).toBe(true)
		expect(later.roster()).toBe("")
		expect(later.state:GetAttribute("Counselors")).toBe(0)
	end)

	it("don't change how many the camp can hire", function()
		expect(at.hire()).toBe(1)
		expect(at.hire()).toBe(2)
		expect(at.roster()).toBe("Counselor 1, Counselor 2")
	end)

	it("bring the counselor with them when they come to direct", function()
		at.world.leave(at.ann)
		at.run(2)
		expect(at.roster()).toBe("Counselor 1 (head)")
		expect(at.world.errors).toEqual({})
	end)

	it("leave the campers as unwatched as in a camp where nobody owns it", function()
		local strayed = strayers(open({ BEN }))
		expect(among(strayed, 1, SLOTS) > 0).toBe(true)
		expect(strayed).toEqual(strayers(open({}))) -- the same seed, so the same campers
	end)
end)
