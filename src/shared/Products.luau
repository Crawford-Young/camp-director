--!strict
-- Game pass and developer product IDs from the Creator Dashboard. An ID of 0 means not created yet.

local Products = {}

Products.gamePasses = table.freeze({ cash2x = 2117004326, headCounselor = 2117682319 })
-- The outfit products (Shared.Outfits) stay 0 until the director creates them through Open Cloud; the user sets their
-- Robux prices.
Products.developerProducts = table.freeze({ cashPack = 3742200735, outfitCampChef = 0, outfitHeadGold = 0 })

-- True for a real ID: a whole number above 0.
function Products.isEnabled(id: any): boolean
	return type(id) == "number" and id > 0 and id < math.huge and id == math.floor(id)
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
