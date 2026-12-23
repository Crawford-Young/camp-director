// Puts the exported scenes, three.js, the labels' font (both with their licences) and page.js into one page that opens
// without a network.
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const here = (file) => fileURLToPath(new URL(file, import.meta.url));
const FIELDS = ["ground", "water", "materials"];

// What two scenes share is written once: a part goes in with a bit for each scene it is in, and a scene's ground holds
// only the columns that differ from the first's.
export function packed(scenes) {
	const parts = new Map();
	const { ground, water, materials, ...rest } = scenes[0].terrain;
	const first = { ...rest, ground, water, materials };
	delete first.cut;
	return {
		terrain: first,
		scenes: scenes.map(({ parts: own, terrain, ...scene }, i) => {
			for (const part of own) {
				const key = JSON.stringify(part, Object.keys(part).sort().concat("id", "stands"));
				const known = parts.get(key) ?? [];
				// Two alike in one scene stand in the same place; both are kept, so that every part is counted.
				const free = known.find((p) => !(p[1] & (1 << i)));
				if (free) free[1] |= 1 << i;
				else parts.set(key, [...known, [part, 1 << i]]);
			}
			const differs = (field) =>
				terrain[field].flatMap((value, at) => (value === first[field][at] ? [] : [[at, value]]));
			return { ...scene, terrain: Object.fromEntries(FIELDS.map((field) => [field, differs(field)])) };
		}),
		get parts() {
			return [...parts.values()].flat();
		},
	};
}

export function page(scenes) {
	const three = (file) => readFileSync(here(`node_modules/three/build/${file}`), "utf8");
	const url = (code) => `data:text/javascript;base64,${Buffer.from(code).toString("base64")}`;
	const main = three("three.module.js");
	if (!main.includes("'./three.core.js'")) throw new Error("three.module.js no longer imports ./three.core.js");
	const licence = (name) =>
		readFileSync(here(`node_modules/${name}/LICENSE`), "utf8").replaceAll("&", "&amp;").replaceAll("<", "&lt;");
	const fill = {
		FONT: readFileSync(
			here("node_modules/@fontsource/fredoka-one/files/fredoka-one-latin-400-normal.woff2"),
		).toString("base64"),
		IMPORTS: JSON.stringify({
			imports: {
				three: url(main.replaceAll("'./three.core.js'", "'three-core'")),
				"three-core": url(three("three.core.js")),
			},
		}),
		DATA: JSON.stringify(packed(scenes)).replaceAll("<", "\\u003c"),
		PAGE: readFileSync(here("page.js"), "utf8"),
		LICENCES: `three.js\n\n${licence("three")}\nFredoka One\n\n${licence("@fontsource/fredoka-one")}`,
	};
	const empty = readFileSync(here("page.html"), "utf8");
	return empty.replace(/%(FONT|IMPORTS|DATA|PAGE|LICENCES)%/g, (_, name) => fill[name]);
}
