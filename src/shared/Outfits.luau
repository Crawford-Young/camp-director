--!strict
-- Counselor outfits: the shop catalog and who owns what. One outfit, picked by the director, dresses every counselor;
-- it changes looks only (Looks.counselor), never supervision, patrols or income. Each is got one direct way: free, a
-- cash price, reaching a season, or a Robux developer product (a key in Products.developerProducts). The profile saves
-- the outfits bought or granted (`outfits`) and the worn pick (`outfit`); season outfits are owned from the rebirths
-- count. Pure.

export type Rgb = { number }
export type How =
	{ kind: "free" }
	| { kind: "cash", price: number }
	| { kind: "season", season: number }
	| { kind: "robux", product: string }
-- `accent` is a third colour (hat or whistle band) a rig may use; `head` overrides the head counselor's shirt, which
-- is otherwise Looks.headShade(shirt).
export type Outfit = { id: string, name: string, shirt: Rgb, shorts: Rgb, accent: Rgb?, head: Rgb?, how: How }
export type Owned = { [string]: boolean }
-- What `wearing` reads of a save profile (SaveData.Profile has these and more).
export type Wearer = { outfit: string?, outfits: { string }, rebirths: number }

local Outfits = {}

Outfits.DEFAULT = "classicGreen"

local function rgb(r: number, g: number, b: number): Rgb
	return table.freeze({ r, g, b })
end

local function outfit(entry: Outfit): Outfit
	table.freeze(entry.how)
	return table.freeze(entry)
end

-- In shop order.
Outfits.CATALOG = table.freeze({
	outfit({
		id = "classicGreen",
		name = "Classic Green",
		shirt = rgb(39, 174, 96),
		shorts = rgb(195, 176, 145), -- Looks.KHAKI
		head = rgb(24, 110, 60), -- the head counselor's darker green, as before outfits
		how = { kind = "free" },
	}),
	outfit({
		id = "lifeguard",
		name = "Lifeguard",
		shirt = rgb(192, 24, 32),
		shorts = rgb(30, 40, 90),
		accent = rgb(250, 250, 250), -- whistle band
		how = { kind = "cash", price = 6_000 },
	}),
	outfit({
		id = "trailGuide",
		name = "Trail Guide",
		shirt = rgb(189, 154, 98),
		shorts = rgb(34, 85, 51),
		accent = rgb(110, 70, 40), -- hat band
		how = { kind = "cash", price = 45_000 },
	}),
	outfit({
		id = "storyteller",
		name = "Campfire Storyteller",
		shirt = rgb(128, 30, 40),
		shorts = rgb(54, 54, 58),
		accent = rgb(230, 170, 70), -- ember
		how = { kind = "season", season = 3 },
	}),
	outfit({
		id = "campChef",
		name = "Camp Chef",
		shirt = rgb(232, 236, 244),
		shorts = rgb(150, 150, 156),
		accent = rgb(210, 60, 60), -- neckerchief
		how = { kind = "robux", product = "outfitCampChef" },
	}),
	outfit({
		id = "headGold",
		name = "Head Counselor Gold",
		shirt = rgb(204, 160, 40),
		shorts = rgb(25, 25, 28),
		accent = rgb(255, 255, 255),
		how = { kind = "robux", product = "outfitHeadGold" },
	}),
}) :: { Outfit }

local byId: { [string]: Outfit } = {}
local byProduct: { [string]: string } = {}
for _, entry in Outfits.CATALOG do
	byId[entry.id] = entry
	local how = entry.how
	if how.kind == "robux" then
		byProduct[how.product] = entry.id
	end
end

-- The outfit with `id`; nil for anything else.
function Outfits.get(id: any): Outfit?
	return if type(id) == "string" then byId[id] else nil
end

-- The outfit a Robux developer product (its Products.developerProducts key) grants; nil for other products.
function Outfits.forProduct(productKey: string): string?
	return byProduct[productKey]
end

-- A new list of the known outfit ids in `saved`, in order, without duplicates; anything else is dropped.
function Outfits.clean(saved: any): { string }
	local out: { string } = {}
	if type(saved) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for _, id in saved do
		if Outfits.get(id) and not seen[id] then
			seen[id] = true
			table.insert(out, id)
		end
	end
	return out
end

-- The outfits owned: the free one always, a season's once that season has come (season = rebirths + 1), and the
-- known ids of the saved list (bought with cash or granted by a receipt).
function Outfits.owned(saved: { string }, rebirths: number): Owned
	local owned: Owned = {}
	for _, entry in Outfits.CATALOG do
		local how = entry.how
		if how.kind == "free" or (how.kind == "season" and rebirths + 1 >= how.season) then
			owned[entry.id] = true
		end
	end
	for _, id in Outfits.clean(saved) do
		owned[id] = true
	end
	return owned
end

-- Whether `id` may be bought with `cash` now; when not, why: "unknown", "owned", "robux" (bought with Robux, not cash),
-- "season" (earned by reaching its season, never bought) or "cash".
function Outfits.canBuy(cash: number, owned: Owned, id: string): (boolean, string?)
	local entry = Outfits.get(id)
	if not entry then
		return false, "unknown"
	end
	if owned[id] then
		return false, "owned"
	end
	local how = entry.how
	if how.kind == "robux" then
		return false, "robux"
	elseif how.kind == "cash" then
		if cash < how.price then
			return false, "cash"
		end
		return true, nil
	end
	-- Not owned and not sold: a season outfit before its season (the free one is always owned).
	return false, "season"
end

function Outfits.canWear(owned: Owned, id: string): boolean
	return Outfits.get(id) ~= nil and owned[id] == true
end

-- The outfit the counselors wear: the saved pick while it is known and owned, else Classic Green.
function Outfits.wearing(profile: Wearer): string
	local pick = profile.outfit
	if pick and Outfits.canWear(Outfits.owned(profile.outfits, profile.rebirths), pick) then
		return pick
	end
	return Outfits.DEFAULT
end

-- A new saved list with a known `id` added once (a cash buy or a receipt grant); an unknown id changes nothing.
function Outfits.grant(saved: { string }, id: string): { string }
	local out = Outfits.clean(saved)
	if Outfits.get(id) and not table.find(out, id) then
		table.insert(out, id)
	end
	return out
end

return table.freeze(Outfits)
