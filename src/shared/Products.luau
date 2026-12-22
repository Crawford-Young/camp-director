--!strict
-- Game pass and developer product IDs from the Creator Dashboard. An ID of 0 means not created yet.

local Products = {}

-- The outfits are passes, not products, because a player keeps one for good: Roblox holds who owns a pass, while a
-- product can be bought again and again. They and Trail Runner (Shared.Speed) stay 0 until the user creates
-- them and sets their Robux prices.
Products.gamePasses = table.freeze({
	cash2x = 2117004326,
	headCounselor = 2117682319,
	outfitCampChef = 0,
	outfitHeadGold = 0,
	trailRunner = 0,
})
-- The player attribute that says whether the pass is owned: nil until Roblox answers.
Products.passAttributes = table.freeze({
	cash2x = "Cash2x",
	headCounselor = "HeadCounselor",
	outfitCampChef = "OutfitCampChef",
	outfitHeadGold = "OutfitHeadGold",
	trailRunner = "TrailRunner",
})
Products.developerProducts = table.freeze({ cashPack = 3742200735 })

-- True for a real ID: a whole number above 0.
function Products.isEnabled(id: any): boolean
	return type(id) == "number" and id > 0 and id < math.huge and id == math.floor(id)
end

-- Whether to offer the pass `id` for sale: it exists, and `owned` (its attribute) says Roblox answered "not owned".
function Products.canOffer(id: any, owned: any): boolean
	return Products.isEnabled(id) and owned == false
end

-- Reverse lookup of an ID in `map`; nil for an unset (0) or unknown ID.
function Products.keyOf(map: { [string]: number }, id: number): string?
	if not Products.isEnabled(id) then
		return nil
	end
	for key, value in map do
		if value == id then
			return key
		end
	end
	return nil
end

function Products.passKey(id: number): string?
	return Products.keyOf(Products.gamePasses, id)
end

function Products.productKey(id: number): string?
	return Products.keyOf(Products.developerProducts, id)
end

return table.freeze(Products)
