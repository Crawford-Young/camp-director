--!strict
-- Art direction for the mountain's trees and rocks, the furniture and the camp prop meshes: one style prompt, the
-- subjects to generate, asset ids.

local WorldArt = {}

WorldArt.STYLE_PROMPT = "stylized low-poly, chunky shapes, warm hand-painted colors"

-- Published asset ids generate_mesh returned in Studio, in SUBJECTS order: what stands in for NATURE's meshes when
-- one fails to load.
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

export type MeshArt = {
	meshId: number,
	textureId: number,
	size: { x: number, y: number, z: number },
	scale: number,
}
local function mesh(meshId: number, textureId: number, x: number, y: number, z: number, scale: number): MeshArt
	return table.freeze({
		meshId = meshId,
		textureId = textureId,
		size = table.freeze({ x = x, y = y, z = z }),
		scale = scale,
	})
end
-- Generated single-MeshPart assets loaded with InsertService:CreateMeshPartAsync (Art.mesh): mesh + texture ids,
-- as-generated bounding box (car front faces -Z; waterBlob long axis lies along X, turned 90 degrees onto Z).
WorldArt.VEHICLES = table.freeze({
	arrivalCar = mesh(137809406706963, 90275684853871, 5.09, 6.0, 9.96, 1.6), -- ~8.1 x 9.6 x 15.9
}) :: { [string]: MeshArt }
WorldArt.WATERFRONT = table.freeze({
	waterBlob = mesh(78715907969321, 80407092233296, 11.65, 5.0, 8.71, 1.0),
}) :: { [string]: MeshArt }
-- The weathered granite boulder on the river's banks: Shared.Scatter sizes and places each one.
WorldArt.RIVER_BOULDER = mesh(100502202418284, 138740782731265, 4.39, 4.0, 4.31, 1.0)

-- The scattered evergreens and boulders (Shared.Scatter sizes and places them, Scenery stands them); the boulder is
-- the river's.
local boulder = WorldArt.RIVER_BOULDER
WorldArt.NATURE = table.freeze({
	trees = table.freeze({
		mesh(128566849381780, 77884404002020, 14.0, 23.96, 13.88, 1.15), -- Douglas fir, 27.6 tall
		mesh(71887350054898, 88087318742740, 11.58, 13.91, 12.0, 1.5), -- mountain spruce, 20.9 tall
	}),
	rocks = table.freeze({
		mesh(boulder.meshId, boulder.textureId, boulder.size.x, boulder.size.y, boulder.size.z, 1.4),
	}),
}) :: { trees: { MeshArt }, rocks: { MeshArt } }

-- The only solid part of a tree: a post up its middle, its radius a share of the tree's width and its height of the
-- tree's height, too tall to jump onto.
WorldArt.TRUNK = table.freeze({ radius = 0.06, height = 0.6 })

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
	vehicles = {
		arrivalCar = "Chunky stylized low-poly warm-blue family camp station wagon SUV with wood side trim panels and roof rack carrying colorful duffel bags",
	},
	waterfront = {
		waterBlob = "Chunky rounded low-poly red and golden-yellow inflatable lake launch pillow air cushion with welded seams and corner D-rings, isolated dry prop",
	},
}

function WorldArt.prompt(subject: string): string
	return `{subject}, {WorldArt.STYLE_PROMPT}`
end

return table.freeze(WorldArt)
