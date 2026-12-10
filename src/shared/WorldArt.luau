--!strict
-- Art direction for the mountain's trees and rocks: one style prompt, the subjects to generate, asset ids.

local WorldArt = {}

WorldArt.STYLE_PROMPT = "stylized low-poly, chunky shapes, warm hand-painted colors"

-- Published asset ids generate_mesh returned in Studio, in SUBJECTS order.
WorldArt.TREES = { 101410743514521, 97850050523292 } :: { number }
WorldArt.ROCKS = { 120716859829374 } :: { number }

WorldArt.SUBJECTS = {
	trees = {
		"Short bushy fir tree, wide at the base, bright green needles and a stubby brown trunk",
		"Tall mountain pine tree with layered dark green boughs and a brown trunk",
	},
	rocks = { "Large grey granite mountain boulder with a little moss on top" },
}

function WorldArt.prompt(subject: string): string
	return `{subject}, {WorldArt.STYLE_PROMPT}`
end

return table.freeze(WorldArt)
