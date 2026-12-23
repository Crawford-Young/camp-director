--!strict
local Harness = require("./harness")
local Economy = require("../src/shared/Economy")
local Outfits = require("../src/shared/Outfits")
local SaveData = require("../src/shared/SaveData")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local CASH, CABINS = 30, 1

local function migrate(raw: any, cash: number?, cabins: number?)
	return SaveData.migrate(raw, cash or CASH, cabins or CABINS)
end

-- Migrates and asserts a profile came back.
local function ok(raw: any, cash: number?, cabins: number?): SaveData.Profile
	local profile, err = migrate(raw, cash, cabins)
	assert(profile ~= nil, `migrate failed: {err}`)
	return profile
end

describe("SaveData constants", function()
	it("exposes VERSION and LOCK_TIMEOUT", function()
		expect(SaveData.VERSION).toBe(5)
		expect(SaveData.LOCK_TIMEOUT).toBe(180)
	end)
end)

describe("SaveData.default", function()
	it("is a fresh v5 profile in Classic Green, owning no bought outfits", function()
		local p = SaveData.default(30, 1)
		expect(p.version).toBe(5)
		expect(#p.outfits).toBe(0)
		expect(p.outfit).toBe("classicGreen")
		expect(p.cash).toBe(30)
		expect(p.rebirths).toBe(0)
		expect(p.cabinLevels).toEqual({ 1 })
		expect(p.counselors).toBe(0)
		expect(#p.activities).toBe(0)
		expect(#p.receipts).toBe(0)
		expect(p.lock).toBe(nil)
	end)
	it("returns a new table each call, with cabin levels of its own", function()
		local a, b = SaveData.default(30, 1), SaveData.default(30, 1)
		expect(a == b).toBe(false)
		expect(a.cabinLevels == b.cabinLevels).toBe(false)
	end)
end)

describe("SaveData.migrate: missing and invalid input", function()
	it("turns nil into a default profile", function()
		local p = ok(nil, 45, 2)
		expect(p.version).toBe(5)
		expect(p.cash).toBe(45)
		expect(p.cabinLevels).toEqual({ 1, 1 })
		expect(p.rebirths).toBe(0)
	end)
	it("reports non-tables as corrupt", function()
		for _, raw in { "text", 5, true } do
			local p, err = migrate(raw)
			expect(p).toBe(nil)
			expect(err).toBe("corrupt")
		end
	end)
	it("treats a non-number version as corrupt", function()
		local p, err = migrate({ version = "1", cash = 10 })
		expect(p).toBe(nil)
		expect(err).toBe("corrupt")
	end)
	it("refuses data from a newer build", function()
		local p, err = migrate({ version = SaveData.VERSION + 1, cash = 999 })
		expect(p).toBe(nil)
		expect(err).toBe("newer")
	end)
end)

describe("SaveData.migrate: v0", function()
	it("reads the scaffold-era { Cash = n }", function()
		local p = ok({ Cash = 50 })
		expect(p.version).toBe(5)
		expect(#p.outfits).toBe(0)
		expect(p.outfit).toBe("classicGreen")
		expect(p.cash).toBe(50)
		expect(p.rebirths).toBe(0)
		expect(p.cabinLevels).toEqual({ 1 })
		expect(p.counselors).toBe(0)
		expect(#p.activities).toBe(0)
		expect(#p.receipts).toBe(0)
		expect(p.lock).toBe(nil)
	end)
	it("reads { cash = n, rebirths = n }", function()
		local p = ok({ cash = 7, rebirths = 2 })
		expect(p.version).toBe(5)
		expect(p.cash).toBe(7)
		expect(p.rebirths).toBe(2)
	end)
	it("prefers cash over Cash", function()
		expect(ok({ cash = 5, Cash = 9 }).cash).toBe(5)
	end)
	it("sanitizes bad v0 values to defaults", function()
		local p = ok({ cash = "lots", rebirths = -3 })
		expect(p.cash).toBe(CASH)
		expect(p.rebirths).toBe(0)
		local q = ok({ Cash = -1, rebirths = 1.5 })
		expect(q.cash).toBe(CASH)
		expect(q.rebirths).toBe(0)
	end)
	it("defaults an empty v0 table", function()
		local p = ok({})
		expect(p.cash).toBe(CASH)
		expect(p.cabinLevels).toEqual({ 1 })
	end)
end)

describe("SaveData.migrate: v1", function()
	local function full(): { [string]: any }
		return {
			version = 1,
			cash = 123.5,
			rebirths = 2,
			cabins = 5,
			counselors = 3,
			activities = { "messHall", "campfire" },
			receipts = { "r1", "r2" },
			lock = { jobId = "job", time = 99 },
		}
	end

	it("keeps a valid profile intact", function()
		local p = ok(full())
		expect(p.version).toBe(5)
		expect(p.cash).toBe(123.5)
		expect(p.rebirths).toBe(2)
		expect(p.cabinLevels).toEqual({ 2, 1, 1, 1, 1 })
		expect(p.counselors).toBe(3)
		expect(p.activities).toEqual({ "messHall", "campfire" })
		expect(p.receipts).toEqual({ "r1", "r2" })
		assert(p.lock ~= nil, "lock dropped")
		expect(p.lock.jobId).toBe("job")
		expect(p.lock.time).toBe(99)
	end)
	it("fills missing fields with defaults", function()
		local p = ok({ version = 1 }, 40, 2)
		expect(p.cash).toBe(40)
		expect(p.cabinLevels).toEqual({ 1, 1 })
		expect(p.rebirths).toBe(0)
		expect(p.counselors).toBe(0)
		expect(#p.activities).toBe(0)
		expect(#p.receipts).toBe(0)
		expect(p.lock).toBe(nil)
	end)
	it("replaces bad cash with startingCash", function()
		for _, bad in { "5", -1, 0 / 0, math.huge, -math.huge } do
			local raw = full()
			raw.cash = bad
			expect(ok(raw).cash).toBe(CASH)
		end
	end)
	it("keeps zero cash", function()
		local raw = full()
		raw.cash = 0
		expect(ok(raw).cash).toBe(0)
	end)
	it("replaces bad rebirths and counselors with 0", function()
		for _, bad in { "1", -1, 1.5, 0 / 0, math.huge } do
			local raw = full()
			raw.rebirths = bad
			raw.counselors = bad
			local p = ok(raw)
			expect(p.rebirths).toBe(0)
			expect(p.counselors).toBe(0)
		end
	end)
	it("replaces bad cabins with startingCabins, including below the minimum", function()
		for _, bad in { "3", 1, 2.5, 0 / 0, math.huge } do
			local raw = full()
			raw.cabins = bad
			expect(ok(raw, 30, 2).cabinLevels).toEqual({ 1, 1 })
		end
		local raw = full()
		raw.cabins = 2
		expect(ok(raw, 30, 2).cabinLevels).toEqual({ 1, 1 })
	end)
	it("drops non-string and duplicate array entries, keeping order", function()
		local raw = full()
		raw.activities = { "a", "a", 5, "b", true, "a" }
		raw.receipts = { "x", {}, "y", "x" }
		local p = ok(raw)
		expect(p.activities).toEqual({ "a", "b" })
		expect(p.receipts).toEqual({ "x", "y" })
	end)
	it("replaces non-table arrays with empty ones", function()
		local raw = full()
		raw.activities = "messHall"
		raw.receipts = 5
		local p = ok(raw)
		expect(#p.activities).toBe(0)
		expect(#p.receipts).toBe(0)
	end)
	it("drops a malformed lock", function()
		local bad: { any } =
			{ "job", { jobId = 1, time = 5 }, { jobId = "j" }, { time = 5 }, { jobId = "j", time = "5" } }
		for _, lock in bad do
			local raw = full()
			raw.lock = lock
			expect(ok(raw).lock).toBe(nil)
		end
	end)
	it("returns a copy, not the input table", function()
		local raw = full()
		local p = ok(raw)
		expect((p :: any) == raw).toBe(false)
		expect((p.activities :: any) == raw.activities).toBe(false)
		expect((p.receipts :: any) == raw.receipts).toBe(false)
		assert(p.lock ~= nil, "lock dropped")
		expect((p.lock :: any) == raw.lock).toBe(false)
		table.insert(p.activities, "mutated")
		expect(#raw.activities).toBe(2)
	end)
	it("returns a copy for v0 and nil input too", function()
		local raw = { Cash = 5 }
		expect((ok(raw) :: any) == raw).toBe(false)
	end)
end)

describe("SaveData.migrate: cabin levels", function()
	it("gives a v1 or v2 save, whose cabins slept 4 each, lodge levels for as many beds, and the fewest", function()
		local config = Economy.DEFAULT
		for version = 1, 2 do
			for cabins = 1, 12 do
				local levels = ok({ version = version, cabins = cabins }).cabinLevels
				expect(#levels).toBe(cabins)
				local beds = Economy.capacity(config, levels)
				expect(beds >= cabins * 4).toBe(true)
				-- One level of any raised lodge fewer would fall short.
				for slot, level in levels do
					if level > 1 then
						local fewer = Economy.beds(config, slot, level) - Economy.beds(config, slot, level - 1)
						expect(beds - fewer < cabins * 4).toBe(true)
					end
				end
			end
		end
	end)
	it("raises lodge 1 first", function()
		-- Four lodges at level 1 sleep the old 16. The fifth to eighth cabins bring 3 each, not 4: short by 1 to 4,
		-- one level; the twelfth is short by 8, two.
		expect(ok({ version = 2, cabins = 4 }).cabinLevels).toEqual({ 1, 1, 1, 1 })
		expect(ok({ version = 2, cabins = 8 }).cabinLevels).toEqual({ 2, 1, 1, 1, 1, 1, 1, 1 })
		expect(ok({ version = 2, cabins = 12 }).cabinLevels).toEqual({ 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 })
	end)
	it("counts no cabin past the slots there are", function()
		expect(ok({ version = 2, cabins = 40 }).cabinLevels).toEqual(ok({ version = 2, cabins = 12 }).cabinLevels)
	end)
	it("keeps a v3 save's levels, above its season's too", function()
		local levels = { 4, 3, 2, 1, 1 }
		expect(ok({ version = 3, rebirths = 0, cabinLevels = levels }).cabinLevels).toEqual(levels)
	end)
	it("puts a bad level back to 1: not a whole number, out of range, or a cabin's above 1", function()
		for _, bad in { "2", 0, -1, 1.5, 5, 0 / 0, math.huge, true } :: { any } do
			expect(ok({ version = 3, cabinLevels = { 2, bad, 3 } }).cabinLevels).toEqual({ 2, 1, 3 })
		end
		expect(ok({ version = 3, cabinLevels = { 1, 1, 1, 1, 2 } }).cabinLevels).toEqual({ 1, 1, 1, 1, 1 })
	end)
	it("drops levels past the last slot", function()
		local levels = Economy.fullLevels(Economy.DEFAULT)
		table.insert(levels, 1)
		expect(ok({ version = 3, cabinLevels = levels }).cabinLevels).toEqual(Economy.fullLevels(Economy.DEFAULT))
	end)
	it("never owns fewer than the starting cabins", function()
		for _, bad in { {}, "2", 5 } :: { any } do
			expect(ok({ version = 3, cabinLevels = bad }).cabinLevels).toEqual({ 1 })
		end
		expect(ok({ version = 3, cabinLevels = { 2 } }, 30, 2).cabinLevels).toEqual({ 2, 1 })
	end)
	it("returns a copy of the levels", function()
		local raw = { version = 3, cabinLevels = { 2, 1 } }
		expect((ok(raw).cabinLevels :: any) == raw.cabinLevels).toBe(false)
	end)
	it("leaves everything else as it was", function()
		local raw = {
			version = 2,
			cash = 77,
			rebirths = 4,
			cabins = 12,
			counselors = 16,
			activities = { "messHall" },
			receipts = { "r1" },
			outfits = { "lifeguard" },
			outfit = "lifeguard",
			lock = { jobId = "job", time = 99 },
		}
		local p = ok(raw)
		expect(`{p.cash} {p.rebirths} {p.counselors} {p.outfit}`).toBe("77 4 16 lifeguard")
		expect(p.activities).toEqual({ "messHall" })
		expect(p.receipts).toEqual({ "r1" })
		expect(p.outfits).toEqual({ "lifeguard" })
		expect(p.lock).toEqual({ jobId = "job", time = 99 })
	end)
end)

describe("SaveData.migrate: Trail Shoes", function()
	it("gives a new player and every older save none", function()
		expect(SaveData.default(25, 1).trailShoes).toBe(false)
		for version = 1, 3 do
			expect(ok({ version = version, cash = 10 }).trailShoes).toBe(false)
		end
		expect(ok({ cash = 10 }).trailShoes).toBe(false)
	end)
	it("keeps a bought pair", function()
		expect(ok({ version = 4, trailShoes = true }).trailShoes).toBe(true)
	end)
	it("takes anything but true as none", function()
		for _, bad in { "true", 1, {} } :: { any } do
			expect(ok({ version = 4, trailShoes = bad }).trailShoes).toBe(false)
		end
	end)
	it("keeps everything else a v3 save owns", function()
		local p = ok({
			version = 3,
			cash = 1234,
			rebirths = 2,
			cabinLevels = { 3, 2 },
			counselors = 4,
			activities = { "messHall" },
			receipts = { "r1" },
			outfits = { "lifeguard" },
			outfit = "lifeguard",
		})
		expect(p.cash).toBe(1234)
		expect(p.rebirths).toBe(2)
		expect(p.cabinLevels).toEqual({ 3, 2 })
		expect(p.counselors).toBe(4)
		expect(p.activities).toEqual({ "messHall" })
		expect(p.receipts).toEqual({ "r1" })
		expect(p.outfits).toEqual({ "lifeguard" })
		expect(p.outfit).toBe("lifeguard")
	end)
end)

describe("SaveData.migrate: outfits", function()
	it("gives a v1 save no bought outfits and Classic Green", function()
		local p = ok({ version = 1, cash = 10, activities = { "messHall" } })
		expect(p.version).toBe(5)
		expect(#p.outfits).toBe(0)
		expect(p.outfit).toBe("classicGreen")
		expect(p.activities).toEqual({ "messHall" })
	end)
	it("keeps a v2 save's owned outfits and worn pick", function()
		local p = ok({ version = 2, cash = 10, outfits = { "lifeguard", "campChef" }, outfit = "campChef" })
		expect(p.outfits).toEqual({ "lifeguard", "campChef" })
		expect(p.outfit).toBe("campChef")
	end)
	it("drops non-string and duplicate outfit ids on load", function()
		local p = ok({ version = 2, outfits = { "lifeguard", 5, "lifeguard", "headGold" } })
		expect(p.outfits).toEqual({ "lifeguard", "headGold" })
	end)
	it(
		"keeps an outfit bought on a newer server, worn pick included, and dresses in Classic Green meanwhile",
		function()
			local p = ok({ version = 2, outfits = { "fromNextUpdate" }, outfit = "fromNextUpdate" })
			expect(p.outfits).toEqual({ "fromNextUpdate" })
			expect(p.outfit).toBe("fromNextUpdate")
			expect(Outfits.wearing(
				Outfits.owned(p.outfits, p.rebirths, function()
					return false
				end),
				p.outfit
			)).toBe("classicGreen")
		end
	)
	it("puts a malformed worn pick back to Classic Green", function()
		for _, bad in { 5, true, {} } do
			expect(ok({ version = 2, outfit = bad }).outfit).toBe("classicGreen")
		end
	end)
	it("returns a copy of the outfit list", function()
		local raw = { version = 2, outfits = { "lifeguard" } }
		local p = ok(raw)
		expect((p.outfits :: any) == raw.outfits).toBe(false)
	end)
end)

describe("SaveData and seasons", function()
	it("loads a save from before seasons with everything it owns, above its season's tier and hire limit", function()
		-- One in its first season, one after a rebirth; both own later tiers' sites, the second more counselors (10) than
		-- its one lodge's four beds need (2).
		for _, raw in
			{
				{
					version = 1,
					cash = 50,
					rebirths = 0,
					cabins = 12,
					counselors = 3,
					activities = { "messHall", "stargazing", "snackShack" },
					receipts = {},
				},
				{
					version = 1,
					cash = 900,
					rebirths = 1,
					cabins = 1,
					counselors = 10,
					activities = { "messHall", "waterslide", "stargazing" },
					receipts = {},
				},
			}
		do
			local p = assert((SaveData.migrate(raw, 200, 1)))
			expect(p.cash).toBe(raw.cash)
			expect(p.rebirths).toBe(raw.rebirths)
			expect(#p.cabinLevels).toBe(raw.cabins)
			expect(p.counselors).toBe(raw.counselors)
			expect(p.activities).toEqual(raw.activities)
		end
	end)
end)

describe("SaveData.applyRebirth", function()
	it("resets progress to the starting cash, keeps receipts and lock, and counts the rebirth", function()
		local p = SaveData.default(30, 1)
		p.cash = 9000
		p.cabinLevels = { 2, 1, 1, 1, 1, 1 }
		p.counselors = 4
		p.rebirths = 1
		p.activities = { "messHall" }
		p.receipts = { "r1" }
		p.lock = { jobId = "job", time = 5 }
		SaveData.applyRebirth(p, 1, 200)
		expect(p.rebirths).toBe(2)
		expect(p.cash).toBe(200)
		expect(p.cabinLevels).toEqual({ 1 })
		expect(p.counselors).toBe(0)
		expect(#p.activities).toBe(0)
		expect(p.receipts).toEqual({ "r1" })
		assert(p.lock ~= nil, "lock dropped")
		expect(p.lock.jobId).toBe("job")
		expect(p.version).toBe(SaveData.VERSION)
	end)
	it("keeps the Trail Shoes through a new season, and gives none", function()
		local p = SaveData.default(25, 1)
		SaveData.applyRebirth(p, 1, 25)
		expect(p.trailShoes).toBe(false)
		p.trailShoes = true
		SaveData.applyRebirth(p, 1, 25)
		expect(p.trailShoes).toBe(true)
	end)
	it("keeps the owned outfits and the worn pick through a new season", function()
		local p = SaveData.default(30, 1)
		p.outfits = { "lifeguard", "headGold" }
		p.outfit = "headGold"
		SaveData.applyRebirth(p, 1, 200)
		expect(p.outfits).toEqual({ "lifeguard", "headGold" })
		expect(p.outfit).toBe("headGold")
	end)
	it("resets cabins to the given startingCabins", function()
		local p = SaveData.default(30, 1)
		p.cabinLevels = { 1, 1, 1 }
		SaveData.applyRebirth(p, 2, 200)
		expect(p.cabinLevels).toEqual({ 1, 1 })
	end)
	it("leaves the levels of a profile it was shallowly copied from alone", function()
		local p = SaveData.default(30, 1)
		p.cabinLevels = { 3, 2 }
		local copy = table.clone(p)
		SaveData.applyRebirth(copy, 1, 200)
		expect(p.cabinLevels).toEqual({ 3, 2 })
		expect(copy.cabinLevels).toEqual({ 1 })
	end)
end)

describe("SaveData: the season's times", function()
	it("starts a new player and every older save with none", function()
		expect(SaveData.default(25, 1).seasonSeconds).toBe(0)
		expect(next(SaveData.default(25, 1).staffSeconds)).toBe(nil)
		for version = 1, 4 do
			local p = ok({ version = version, cash = 10 })
			expect(p.seasonSeconds).toBe(0)
			expect(next(p.staffSeconds)).toBe(nil)
		end
	end)
	it("keeps everything else a v4 save owns", function()
		local p = ok({
			version = 4,
			cash = 5000,
			rebirths = 3,
			cabinLevels = { 3, 2, 1, 1, 1 },
			counselors = 6,
			activities = { "mess", "archery" },
			receipts = { "r1" },
			outfits = { "lifeguard" },
			outfit = "lifeguard",
			trailShoes = true,
		})
		expect(p.cash).toBe(5000)
		expect(p.rebirths).toBe(3)
		expect(p.cabinLevels).toEqual({ 3, 2, 1, 1, 1 })
		expect(p.counselors).toBe(6)
		expect(p.activities).toEqual({ "mess", "archery" })
		expect(p.receipts).toEqual({ "r1" })
		expect(p.outfits).toEqual({ "lifeguard" })
		expect(p.outfit).toBe("lifeguard")
		expect(p.trailShoes).toBe(true)
	end)
	it("brings back the times it wrote, by user id", function()
		local p = SaveData.default(25, 1)
		SaveData.setSeasonTimes(p, 100.4, { [12] = 60.6, [9007199254] = 3, [-2] = 5 })
		expect(p.seasonSeconds).toBe(100)
		expect(p.staffSeconds).toEqual({ ["12"] = 61, ["9007199254"] = 3, ["-2"] = 5 })
		local back = ok(p)
		expect(back.seasonSeconds).toBe(100)
		expect(SaveData.staffTimes(back)).toEqual({ [12] = 61, [9007199254] = 3, [-2] = 5 })
	end)
	it("drops times that are not whole seconds under a user id", function()
		local p = ok({
			version = 5,
			seasonSeconds = -4,
			staffSeconds = {
				["5"] = 10,
				["6"] = -1,
				["7"] = "9",
				["8"] = 0 / 0,
				bob = 4,
				["1.5"] = 4,
				["-3.5"] = 4,
				[4] = 4,
			},
		} :: any)
		expect(p.seasonSeconds).toBe(0)
		expect(p.staffSeconds).toEqual({ ["5"] = 10 })
		expect(next(ok({ version = 5, staffSeconds = "none" }).staffSeconds)).toBe(nil)
	end)
	it("clears them for a new season, leaving a profile it was copied from alone", function()
		local p = SaveData.default(25, 1)
		SaveData.setSeasonTimes(p, 100, { [12] = 60 })
		local copy = table.clone(p)
		SaveData.applyRebirth(copy, 1, 200)
		expect(copy.seasonSeconds).toBe(0)
		expect(next(copy.staffSeconds)).toBe(nil)
		expect(p.staffSeconds).toEqual({ ["12"] = 60 })
	end)
end)

describe("SaveData.earnSeason", function()
	it("counts the season and keeps the whole camp", function()
		local p = SaveData.default(30, 1)
		p.cash, p.cabinLevels, p.counselors = 900, { 2, 1 }, 3
		p.activities, p.trailShoes = { "mess" }, true
		SaveData.setSeasonTimes(p, 50, { [3] = 20 })
		SaveData.earnSeason(p)
		expect(p.rebirths).toBe(1)
		expect(p.cash).toBe(900)
		expect(p.cabinLevels).toEqual({ 2, 1 })
		expect(p.counselors).toBe(3)
		expect(p.activities).toEqual({ "mess" })
		expect(p.trailShoes).toBe(true)
		expect(p.seasonSeconds).toBe(50)
		expect(p.staffSeconds).toEqual({ ["3"] = 20 })
	end)
end)

describe("SaveData locks", function()
	it("can be acquired when there is no lock", function()
		expect(SaveData.canAcquireLock(SaveData.default(30, 1), "me", 1000)).toBe(true)
	end)
	it("can be acquired by the same job", function()
		local p = SaveData.default(30, 1)
		SaveData.setLock(p, "me", 1000)
		expect(SaveData.canAcquireLock(p, "me", 1001)).toBe(true)
	end)
	it("is refused for another job while fresh", function()
		local p = SaveData.default(30, 1)
		SaveData.setLock(p, "other", 1000)
		expect(SaveData.canAcquireLock(p, "me", 1179)).toBe(false)
	end)
	it("can be taken over once the default timeout has passed", function()
		local p = SaveData.default(30, 1)
		SaveData.setLock(p, "other", 1000)
		-- 1180 - 1000 = 180 = LOCK_TIMEOUT
		expect(SaveData.canAcquireLock(p, "me", 1180)).toBe(true)
	end)
	it("honours a custom timeout", function()
		local p = SaveData.default(30, 1)
		SaveData.setLock(p, "other", 1000)
		expect(SaveData.canAcquireLock(p, "me", 1009, 10)).toBe(false)
		expect(SaveData.canAcquireLock(p, "me", 1010, 10)).toBe(true)
	end)
	it("setLock records the job and time, clearLock removes it", function()
		local p = SaveData.default(30, 1)
		SaveData.setLock(p, "job", 42)
		assert(p.lock ~= nil, "lock not set")
		expect(p.lock.jobId).toBe("job")
		expect(p.lock.time).toBe(42)
		SaveData.clearLock(p)
		expect(p.lock).toBe(nil)
	end)
end)
