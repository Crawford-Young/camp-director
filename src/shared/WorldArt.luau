--!strict
-- Art direction for the mountain's trees and rocks, the furniture and the camp prop meshes: one style prompt, the
-- subjects to generate, asset ids.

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

-- Camp prop meshes (Shared.Decor places them, CampBuilder stands them through Art): each id, its bounding box as
-- generated (x across its front, y up, z front to back) and the scale it stands at.
export type PropArt = { id: number, size: { x: number, y: number, z: number }, scale: number }
local function prop(id: number, x: number, y: number, z: number, scale: number): PropArt
	return table.freeze({ id = id, size = table.freeze({ x = x, y = y, z = z }), scale = scale })
end
WorldArt.PROPS = table.freeze({
	bellPost = prop(87516563143967, 5, 8.2, 3.9, 1.4),
	lampPost = prop(81815525506293, 0.84, 4.0, 2, 3), -- 12 tall
	trailMap = prop(97439826806195, 7.3, 7.1, 3, 1.2),
	forSale = prop(122847182865576, 3.6, 4.1, 1.5, 1.7),
	campfire = prop(96026876603370, 7.9, 6, 7.8, 1.1),
}) :: { [string]: PropArt }

-- Wide low rounded mossy granite river boulder (loaded with Art.mesh / CreateMeshPartAsync).
WorldArt.RIVER_BOULDER = table.freeze({
	meshId = 74733493956700,
	textureId = 86821705009310,
	size = table.freeze({ x = 4.36, y = 4.0, z = 4.3 }),
})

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
