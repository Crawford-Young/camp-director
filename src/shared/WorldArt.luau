--!strict
-- Art direction for the mountain's trees and rocks and the furniture meshes: one style prompt, the subjects to
-- generate, asset ids.

local WorldArt = {}

WorldArt.STYLE_PROMPT = "stylized low-poly, chunky shapes, warm hand-painted colors"

-- Published asset ids generate_mesh returned in Studio, in SUBJECTS order.
WorldArt.TREES = { 101410743514521, 97850050523292 } :: { number }
WorldArt.ROCKS = { 120716859829374 } :: { number }
-- Furniture meshes, each a Model holding one MeshPart (Shared.Furniture lays them out, CampBuilder's Furnishings
-- places them): the mess hall's picnic table and the lodges' and cabins' double bunk.
WorldArt.FURNITURE = table.freeze({ picnicTable = 101554328321403, bunk = 120296142314589 }) :: { [string]: number }
-- Bounding boxes as generated: the picnic table x along its benches, z across both; the bunk x along the bed.
WorldArt.GENERATED_SIZE = table.freeze({
	picnicTable = table.freeze({ x = 7.5, y = 3.5, z = 7.6 }),
	bunk = table.freeze({ x = 3.5, y = 3.0, z = 2.2 }),
}) :: { [string]: { x: number, y: number, z: number } }

WorldArt.SUBJECTS = {
	trees = {
		"Short bushy fir tree, wide at the base, bright green needles and a stubby brown trunk",
		"Tall mountain pine tree with layered dark green boughs and a brown trunk",
	},
	rocks = { "Large grey granite mountain boulder with a little moss on top" },
	furniture = {
		picnicTable = "Picnic-style wooden mess hall table with a bench attached along each long side",
		bunk = "Log double bunk bed with a ladder, two mattresses",
	},
}

function WorldArt.prompt(subject: string): string
	return `{subject}, {WorldArt.STYLE_PROMPT}`
end

return table.freeze(WorldArt)
