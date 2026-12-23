// Holds what the page draws to numbers worked out here from the exported data alone, with none of three.js: the things
// in its scene (where their corners are, their colours, what shows) and what each looks like to a camera.

const FOV = 70;
const PLACE = 0.05; // studs a corner may be off: the export rounds to 0.00001
const PIXEL = 1; // window pixels a label's edge may be off
const SHARP = 2; // canvas pixels a window pixel: look.mjs asks for a picture twice as fine as its window
const EDGE = 4; // window pixels looked at round a label
const SAME = 0.7; // how much of a label's ink must lie where it should: turned round or half size, under 0.5 does

const sub = (a, b) => a.map((v, i) => v - b[i]);
const plus = (a, b, by = 1) => a.map((v, i) => v + b[i] * by);
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const unit = (a) => a.map((v) => v / Math.hypot(...a));
const show = (numbers) => numbers.map((v) => Math.round(v * 100) / 100).join(",");
// How far in front of the camera a point is.
const depth = (point, view) => dot(sub(point, view.from), unit(sub(view.to, view.from)));
// The pixels a stud covers, so far from the camera.
const perStud = (far, height) => height / 2 / Math.tan((FOV / 2) * (Math.PI / 180)) / far;

// The pixel a point lands on, `offset` studs along the camera's own axes from it, seen from `from` towards `to`.
function pixel(point, { from, to }, [width, height], offset = [0, 0, 0]) {
	const back = unit(sub(from, to));
	const right = unit(cross([0, 1, 0], back));
	const away = sub(point, from);
	const [x, y, z] = [right, cross(back, right), back].map((axis, i) => dot(away, axis) + offset[i]);
	const scale = perStud(-z, height);
	return [width / 2 + x * scale, height / 2 - y * scale];
}

// The columns of a CFrame's turn: where its own X, Y and Z point.
const axes = (c) => [3, 4, 5].map((i) => [c[i], c[i + 3], c[i + 6]]);
const place = (c, local) => axes(c).reduce((at, axis, k) => plus(at, axis, local[k]), c.slice(0, 3));

// How far a part reaches along each world axis: [low, high] for each.
function box({ shape, size, cframe }) {
	const own = axes(cframe);
	return [0, 1, 2].map((i) => {
		const on = own.map((axis) => axis[i]);
		if (shape === "Ball") {
			const r = Math.min(...size) / 2;
			return [cframe[i] - r, cframe[i] + r];
		}
		if (shape === "Cylinder") {
			const r = Math.min(size[1], size[2]) / 2;
			const reach = (Math.abs(on[0]) * size[0]) / 2 + r * Math.sqrt(Math.max(0, 1 - on[0] ** 2));
			return [cframe[i] - reach, cframe[i] + reach];
		}
		if (shape === "Wedge") {
			// Its corners: all four below, only the back two (+Z) on top.
			const corners = [[-1, -1, -1], [1, -1, -1], [-1, -1, 1], [1, -1, 1], [-1, 1, 1], [1, 1, 1]];
			const at = corners.map((c) => place(cframe, c.map((s, k) => (s * size[k]) / 2))[i]);
			return [Math.min(...at), Math.max(...at)];
		}
		const reach = on.reduce((sum, a, k) => sum + (Math.abs(a) * size[k]) / 2, 0);
		return [cframe[i] - reach, cframe[i] + reach];
	});
}

const turned = (part) => axes(part.cframe).every((a) => a.every((v) => Math.abs(v) < 0.999));
const isLump = (part) => part.mesh && part.mesh.stands !== "box";

// Round shapes are drawn with flat sides, so their boxes may fall a little short, never over.
const slack = (part) =>
	isLump(part)
		? Math.max(...part.size) * 0.3
		: part.shape === "Ball" || part.shape === "Cylinder"
			? Math.min(part.size[1], part.size[2]) * 0.01
			: 0;

// A camper as the export tells it: the body where the rig's is, the head over it, legs down to the feet.
function figure({ path, cframe, scale: s, feet, shirt, skin }) {
	const [x, y, z, ...turn] = cframe;
	const legs = y - s - feet;
	const piece = { path, transparency: 0, figure: true };
	return [
		{ ...piece, shape: "Block", size: [1.8 * s, legs, 0.9 * s], cframe: [x, feet + legs / 2, z, ...turn] },
		{ ...piece, shape: "Block", size: [2 * s, 2 * s, s], cframe, color: shirt },
		{
			...piece,
			shape: "Ball",
			size: [1.2 * s, 1.2 * s, 1.2 * s],
			cframe: [...place(cframe, [0, 1.6 * s, 0]), ...turn],
			color: skin,
		},
	];
}

// three.js keeps colours as light, a screen's are steps for the eye: the sRGB curve, there and back, 0 to 255.
const toScreen = (v) => 255 * (v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055);
const toLight = (v) => (v / 255 <= 0.04045 ? v / 255 / 12.92 : ((v / 255 + 0.055) / 1.055) ** 2.4);
const alike = (a, b, by) => a.every((v, i) => Math.abs(v - b[i]) <= by);

// A thing's corners, each put through a matrix written column after column.
function corners(positions, ...matrices) {
	const out = [];
	for (let n = 0; n < positions.length; n += 3) {
		let p = positions.slice(n, n + 3);
		for (const m of matrices) p = [0, 1, 2].map((i) => m[i] * p[0] + m[4 + i] * p[1] + m[8 + i] * p[2] + m[12 + i]);
		out.push(p);
	}
	return out;
}
function extent(points) {
	const reach = [[Infinity, -Infinity], [Infinity, -Infinity], [Infinity, -Infinity]];
	for (const p of points) {
		reach.forEach((on, a) => {
			if (p[a] < on[0]) on[0] = p[a];
			if (p[a] > on[1]) on[1] = p[a];
		});
	}
	return reach;
}

// The label's own words, drawn here: white on nothing, as large as fits up to 100 pixels, in the middle of a picture
// `width` by `height`, where the label's box is `box` and each of its pixels is SHARP across. Runs in the page.
function written({ label, box: [left, top, w, h], width, height, SHARP }) {
	const c = Object.assign(document.createElement("canvas"), { width, height }).getContext("2d");
	const font = (size) => (c.font = `${size}px "Fredoka One"`);
	font(1000);
	const { fontBoundingBoxAscent: up, fontBoundingBoxDescent: down } = c.measureText("");
	const [inWidth, inHeight] = [w * (1 - 2 * label.padding[0]), h * (1 - 2 * label.padding[1])];
	let size = 101;
	let lines;
	do {
		size--;
		font((size * 1000) / (up + down));
		lines = label.text.split("\n").flatMap((given) => {
			const out = [[]];
			for (const word of given.split(" ")) {
				const last = out[out.length - 1];
				if (label.wrapped && last.length > 0 && c.measureText([...last, word].join(" ")).width > inWidth) out.push([word]);
				else last.push(word);
			}
			return out.map((words) => words.join(" "));
		});
	} while (size > 1 && (lines.length * size > inHeight || lines.some((l) => c.measureText(l).width > inWidth)));
	c.setTransform(SHARP, 0, 0, SHARP, left, top);
	c.fillStyle = "white";
	lines.forEach((line, i) => {
		const baseline = h / 2 + (i - lines.length / 2) * size + (size * up) / (up + down);
		c.fillText(line, (w - c.measureText(line).width) / 2, baseline);
	});
	const { data } = c.getImageData(0, 0, width, height);
	return btoa(Array.from(data, (b) => String.fromCharCode(b)).join(""));
}

const each = (base64, run) => {
	const b = Buffer.from(base64, "base64");
	return Array.from({ length: b.length / 4 }, (_, n) => run(b[n * 4], b[n * 4 + 1], b[n * 4 + 2], b[n * 4 + 3]));
};
// The edges of the inked pixels, in window pixels; and how much of the ink of two pictures is in both.
function inkBox(ink, width) {
	const at = [];
	ink.forEach((on, n) => on && at.push([n % width, Math.floor(n / width), 0]));
	const [x, y] = extent(at);
	return [x[0], y[0], x[1] + 1, y[1] + 1].map((v) => v / SHARP);
}
const shared = (a, b) => a.filter((on, n) => on && b[n]).length / Math.max(1, a.filter((on, n) => on || b[n]).length);

// Checks the scene that is up. `browser` is Playwright's page, `scene` what was exported and `view` one of its views.
export async function check(browser, scene, view, size) {
	const wrong = [];
	const say = [];
	const ask = (run, arg) => browser.evaluate(run, arg);
	const aim = ({ from, to }) => ask(([a, b]) => look.aim(a, b), [from, to]);
	const visible = await aim(view);
	const things = JSON.parse(await ask(() => look.things())).map((thing, n) => ({ ...thing, n, visible: visible[n] }));

	partsRight();
	await looksRight();
	const lit = groundRight();
	if (lit) await groundLooksRight(lit);
	await labelsRight();
	return { wrong, say };

	// The colour most of the pixels in an area have, black aside, and all of them, when all there is to see is thing `n`.
	async function seen(n, instance, area, light = 1) {
		const all = each(await ask((a) => look.alone(...a), [n, instance, area, light]), (...rgb) => rgb.slice(0, 3));
		const tally = new Map();
		for (const rgb of all) if (rgb.some((v) => v > 0)) tally.set(`${rgb}`, (tally.get(`${rgb}`) ?? 0) + 1);
		const [most] = [...tally].sort((a, b) => b[1] - a[1])[0] ?? ["0,0,0"];
		return { most: most.split(",").map(Number), all };
	}

	// Every part and camper once, no more and no fewer: its box, colour, see-through share and whether it shows.
	function partsRight() {
		const drawn = new Map();
		for (const thing of things.filter((t) => t.instances)) {
			thing.paths.slice(0, thing.instances.length / 16).forEach((path, instance) => {
				const matrix = thing.instances.slice(instance * 16, instance * 16 + 16);
				const points = corners(thing.positions, matrix, thing.matrix);
				const tint = thing.tints?.slice(instance * 3, instance * 3 + 3) ?? [1, 1, 1];
				const color = thing.color.map((v, i) => toScreen(v * tint[i]));
				drawn.set(path, [...(drawn.get(path) ?? []), { thing, instance, points, box: extent(points), color }]);
			});
		}
		const count = {};
		for (const part of [...scene.parts, ...scene.figures.flatMap(figure)]) {
			const want = box(part);
			const short = slack(part) + PLACE;
			const hidden = part.transparency >= 1;
			const fits = (d) =>
				want.every(
					([low, high], a) =>
						d.box[a][0] > low - PLACE &&
						d.box[a][0] < low + short &&
						d.box[a][1] < high + PLACE &&
						d.box[a][1] > high - short,
				) &&
				d.thing.visible === !hidden &&
				(hidden || Math.abs(d.thing.opacity - 1 + part.transparency) < 0.001) &&
				(hidden || isLump(part) || !part.color || alike(d.color, part.color, 1));
			const there = drawn.get(part.path) ?? [];
			const found = there.findIndex(fits);
			const kind = part.figure ? "of campers" : `${turned(part) ? "turned " : ""}${part.shape}`;
			count[kind] = (count[kind] ?? 0) + 1;
			if (found < 0) {
				const is = there.map((d) => `${show(d.box.flat())} rgb ${show(d.color)} opacity ${d.thing.opacity}`);
				const should = `${show(want.flat())} rgb ${show(part.color ?? [])} opacity ${1 - part.transparency}`;
				wrong.push(`no ${part.path} (${kind}) is drawn at ${should}; nearest by name: ${is[0] ?? "none"}`);
				continue;
			}
			const [mine] = there.splice(found, 1);
			mine.thing.sample ??= { part, instance: mine.instance };
			if (part.shape !== "Ball" && !isLump(part)) turnRight(part, mine.points);
		}
		const extra = [...drawn.values()].flat().length;
		const known = ["the ground", "water", "a waterfall"];
		for (const thing of things.filter((t) => !t.instances && !t.label && !known.includes(t.what)))
			wrong.push(`something is drawn that the server never made: ${thing.what ?? "it has no name"}`);
		if (extra > 0) wrong.push(`${extra} parts are drawn that the server never made, or not as it made them`);
		say.push(`parts right: ${Object.entries(count).map(([kind, n]) => `${n} ${kind}`).join(", ")}`);
	}

	// A box round it can't tell a part turned the wrong way, or a wedge back to front or inside out: its corners can.
	function turnRight(part, points) {
		const has = (...local) => {
			const at = place(part.cframe, local.map((v, k) => (v * part.size[k]) / 2));
			return points.some((p) => Math.abs(p[0] - at[0]) + Math.abs(p[1] - at[1]) + Math.abs(p[2] - at[2]) < PLACE);
		};
		const corner = (y, z) => has(1, y, z) && has(-1, y, z);
		const [ends, sides] = [has(1, 0, 0) && has(-1, 0, 0), corner(-1, -1) && corner(-1, 1) && corner(1, 1)];
		if (part.shape === "Cylinder" ? !ends : !sides)
			wrong.push(`${part.path} (${part.shape}) isn't turned as the server turned it`);
		if (part.shape !== "Wedge") return;
		let volume = 0;
		for (let n = 0; n < points.length; n += 3) {
			const [a, b, c] = points.slice(n, n + 3).map((v) => sub(v, part.cframe));
			volume += dot(a, cross(b, c)) / 6;
		}
		const half = (part.size[0] * part.size[1] * part.size[2]) / 2;
		if (corner(1, -1)) wrong.push(`${part.path} isn't highest at its back`);
		if (Math.abs(volume - half) > half * 0.01) wrong.push(`${part.path} is inside out: ${volume}, not ${half}`);
	}

	// One of each kind of thing that shows, on the canvas: its colour, seen through as far as it should be, and lines
	// over it if it stands for something else.
	async function looksRight() {
		const kinds = things.filter((t) => t.sample && t.visible);
		for (const { n, sample } of kinds) {
			const { part, instance } = sample;
			// From along its thinnest side, near enough for its middle to fill a square of the window.
			const across = [0, 1, 2].sort((a, b) => part.size[a] - part.size[b]);
			const off = part.size[across[0]] / 2 + part.size[across[1]] * perStud(1, size[1]) / 40;
			await aim({ from: plus(part.cframe.slice(0, 3), axes(part.cframe)[across[0]], off), to: part.cframe.slice(0, 3) });
			const square = [size[0] - 40, size[1] - 40, 80, 80];
			const { most: is, all } = await seen(n, instance, square);
			const lines = all.filter((p) => alike(p, is.map((v) => v * 0.55), 2)).length / all.length;
			if (part.color && !isLump(part) && !alike(is, part.color.map((v) => v * (1 - part.transparency)), 2))
				wrong.push(`${part.path} looks ${is}, not ${part.color} seen through ${part.transparency}`);
			if (lines > 0.1 !== !!(part.mesh || part.figure))
				wrong.push(`${part.path} has lines over ${(lines * 100).toFixed(0)}% of it: only stand-ins have, over a fifth`);
		}
		say.push(`one of each of ${kinds.length} kinds of thing has its colour, and only stand-ins are hatched`);
	}

	// The ground's corners over the columns the server wrote, in their colours, with no gap; the water over the wet ones.
	function groundRight() {
		const { x0, z0, nx, nz, voxel, ...t } = scene.terrain;
		const before = wrong.length;
		const named = (what) => {
			const found = things.filter((thing) => thing.what === what && thing.visible);
			if (found.length !== 1) wrong.push(`${found.length} things are drawn as ${what}, not 1`);
			return found[0];
		};
		const [land, water] = [named("the ground"), named("water")];
		if (!land || !water) return;
		const triangles = (thing) => {
			const points = corners(thing.positions, thing.matrix);
			const order = thing.index ?? points.map((_, n) => n);
			return Array.from({ length: order.length / 3 }, (_, n) => order.slice(n * 3, n * 3 + 3).map((at) => points[at]));
		};
		const faces = (three) => cross(sub(three[1], three[0]), sub(three[2], three[0]))[1] / 2; // its area, if it faces up

		const points = corners(land.positions, land.matrix);
		const seen = new Set();
		points.forEach((p, n) => {
			const [i, k] = [(p[0] - x0) / voxel - 0.5, (p[2] - z0) / voxel - 0.5];
			const c = Math.round(i) * nz + Math.round(k);
			const color = land.color.map((v, a) => toScreen(v * land.colors[n * 3 + a]));
			const between = Math.hypot(i - Math.round(i), k - Math.round(k)) * voxel > PLACE;
			const there = !between && k > -0.5 && k < nz - 0.5 && Math.abs(p[1] - t.ground[c]) < PLACE;
			if (!there || !alike(color, t.colours[t.materials[c]], 1))
				wrong.push(`the ground at ${show(p)} rgb ${show(color)} should be at ${t.ground[c]}, ${t.materials[c]}`);
			seen.add(c);
		});
		if (seen.size !== nx * nz) wrong.push(`the ground is drawn over ${seen.size} columns of ${nx * nz}`);
		const up = triangles(land).map(faces);
		const [area, all] = [up.reduce((a, b) => a + b, 0), (nx - 1) * (nz - 1) * voxel ** 2];
		if (Math.min(...up.slice(0, 1e5)) <= 0 || Math.abs(area - all) > 1)
			wrong.push(`the ground has gaps or faces down: ${area} square studs of ${all} face up`);

		const wet = new Map();
		for (const three of triangles(water)) {
			const middle = three.reduce((sum, p) => plus(sum, p, 1 / 3), [0, 0, 0]);
			const c = Math.floor((middle[0] - x0) / voxel) * nz + Math.floor((middle[2] - z0) / voxel);
			if (!three.every((p) => Math.abs(p[1] - t.water[c]) < PLACE) || t.water[c] === false)
				wrong.push(`there is water at ${show(middle)}, where it should be ${t.water[c]}`);
			wet.set(c, (wet.get(c) ?? 0) + faces(three));
		}
		const should = t.water.flatMap((y, c) => (y === false ? [] : [c]));
		const bare = should.filter((c) => Math.abs((wet.get(c) ?? 0) - voxel ** 2) > 0.01).length;
		if (bare > 0) wrong.push(`${bare} of ${should.length} wet columns aren't covered by water`);
		if (!alike(water.color.map(toScreen), t.waterColor, 1) || Math.abs(water.opacity - 1 + t.waterTransparency) > 0.001)
			wrong.push(`the water is rgb ${show(water.color.map(toScreen))}, opacity ${water.opacity}`);
		if (wrong.length === before) say.push(`ground right over ${nx * nz} columns, water over ${should.length}`);
		return { land, water };
	}

	// The ground and water on the canvas, from over a column of each kind that has only its own kind round it.
	async function groundLooksRight({ land, water }) {
		const { x0, z0, nx, nz, voxel, ...t } = scene.terrain;
		const middle = [size[0] - 4, size[1] - 4, 8, 8];
		const kinds = new Map();
		const inside = (c, same) =>
			c >= nz && c < (nx - 1) * nz && c % nz > 0 && c % nz < nz - 1 &&
			[-1, 0, 1].every((i) => [-1, 0, 1].every((k) => same(c + i * nz + k)));
		t.materials.forEach((name, c) => {
			if (!kinds.has(name) && inside(c, (o) => t.materials[o] === name))
				kinds.set(name, [land, c, t.ground[c], t.colours[name]]);
		});
		const clear = t.waterColor.map((v) => v * (1 - t.waterTransparency));
		const wet = t.water.findIndex((y, c) => y !== false && inside(c, (o) => t.water[o] === y));
		if (wet >= 0) kinds.set("water", [water, wet, t.water[wet], clear]);
		for (const [name, [thing, c, y, want]] of kinds) {
			const to = [x0 + (Math.floor(c / nz) + 0.5) * voxel, y, z0 + ((c % nz) + 0.5) * voxel];
			await aim({ from: plus(to, [0, 40, 0.1]), to });
			const { most } = await seen(thing.n, null, middle);
			if (!alike(most, want, 3)) wrong.push(`${name} at ${show(to)} looks ${most}, not ${show(want)}`);
		}
		say.push(`and from above it looks right: ${[...kinds.keys()].join(", ")}`);
	}

	// How a label's words look against the same words drawn here. `middle` is the pixel its box is about.
	async function wordsRight(name, n, label, middle, w, h) {
		const start = [middle[0] - w / 2, middle[1] - h / 2].map((v) => Math.floor(v - EDGE));
		const [width, height] = [w, h].map((v) => Math.ceil(v + 2 * EDGE + 1) * SHARP);
		const area = [...start.map((v) => v * SHARP), width, height];
		const at = [(middle[0] - w / 2 - start[0]) * SHARP, (middle[1] - h / 2 - start[1]) * SHARP, w, h];
		const should = each(await ask(written, { label, box: at, width, height, SHARP }), (r, g, b, a) => a > 160);
		const [cr, cg, cb] = label.color;
		const inked = async (light, wall) =>
			each(
				await ask((a) => look.alone(...a), [n, null, area, light, wall]),
				(r, g, b) => Math.abs(r - cr) <= 90 && Math.abs(g - cg) <= 90 && Math.abs(b - cb) <= 90,
			);
		const is = await inked(1, false);
		const [a, b] = [inkBox(is, width), inkBox(should, width)];
		if (!is.includes(true)) wrong.push(`${name} isn't there`);
		else if (!alike(a, b, PIXEL)) wrong.push(`the words of ${name} fill ${show(a)} of its box, not ${show(b)}`);
		else if (shared(is, should) < SAME)
			wrong.push(`${name} doesn't read right: ${(shared(is, should) * 100).toFixed(0)}% of its ink is in place`);
		return inked;
	}

	async function labelsRight() {
		const { billboards, surfaces } = scene;
		const labels = things.filter((t) => t.label);
		const all = [...billboards, ...surfaces];
		if (labels.length !== all.length) {
			wrong.push(`${labels.length} labels are drawn, not ${all.length}`);
			return;
		}
		// Those in range of a camera show, and no others.
		const shownFrom = (from, shown) => {
			const inRange = all.map((l) => Math.hypot(...sub(l.at ?? l.cframe.slice(0, 3), from)) <= l.range);
			all.forEach((l, i) => {
				if (shown[labels[i].n] !== inRange[i])
					wrong.push(`the label ${JSON.stringify(l.text)} ${inRange[i] ? "doesn't show" : "shows"} from ${show(from)}`);
			});
			return inRange.filter(Boolean).length;
		};
		const shown = shownFrom(view.from, visible);

		// Billboards, wherever they are: from the view if it has them whole, or from 30 studs off.
		let near = 0;
		for (const [i, l] of billboards.entries()) {
			const seenFrom = (camera) => {
				const far = depth(l.at, camera) - l.offset[2];
				const [w, h] = [0, 2].map((s) => l.size[s] * perStud(far, size[1]) + l.size[s + 1]);
				return { camera, far, w, h, at: pixel(l.at, camera, size, l.offset) };
			};
			let from = seenFrom(view);
			const whole = ({ far, w, h, at: [x, y] }) =>
				far > 1 && Math.min(x - w / 2, size[0] - x - w / 2, y - h / 2, size[1] - y - h / 2) > EDGE + 1;
			if (whole(from)) near++;
			else from = seenFrom({ from: plus(l.at, [0, l.offset[1], 30]), to: plus(l.at, [0, l.offset[1], 0]) });
			await aim(from.camera);
			const name = `the label ${JSON.stringify(l.text)}`;
			const inked = await wordsRight(name, labels[i].n, l, from.at, from.w, from.h);
			if ((await inked(1, true)).includes(true) !== l.onTop)
				wrong.push(`${name} ${l.onTop ? "is hidden by" : "shows through"} what is in front of it`);
		}

		// Signs on a part's face: its corners on the right face, and the words from where a stud is as wide as they say.
		for (const [i, s] of surfaces.entries()) {
			const name = `the sign ${JSON.stringify(s.text)} on ${s.path}`;
			const drawn = labels[billboards.length + i];
			// Outwards from the face, and along it from left to right for whoever looks at it, in the part's own axes.
			const out = { Front: [0, 0, -1], Back: [0, 0, 1], Left: [-1, 0, 0], Right: [1, 0, 0] }[s.face];
			const right = cross([0, 1, 0], out);
			const [w, h] = [Math.abs(dot(right, s.size)), s.size[1]];
			const on = (x, y) =>
				place(s.cframe, out.map((v, k) => (v * s.size[k]) / 2 + right[k] * x * w / 2 + (k === 1 ? (y * h) / 2 : 0)));
			const [middle, away] = [on(0, 0), sub(place(s.cframe, out), s.cframe.slice(0, 3))];
			const points = corners(drawn.positions, drawn.matrix);
			for (const [x, y] of [[-1, 1], [1, 1], [1, -1], [-1, -1]]) {
				if (!points.some((p) => Math.hypot(...sub(p, on(x, y))) < PLACE && dot(sub(p, middle), away) > 0))
					wrong.push(`${name} has no corner at ${show(on(x, y))}`);
			}
			const camera = { from: plus(middle, away, perStud(1, size[1]) / s.pixelsPerStud), to: middle };
			shownFrom(camera.from, await aim(camera));
			const [wide, high] = [w * s.pixelsPerStud, h * s.pixelsPerStud];
			const inked = await wordsRight(name, drawn.n, s, [size[0] / 2, size[1] / 2], wide, high);
			const dark = s.color.map((v) => toScreen(toLight(v) * (1 - s.lightInfluence)));
			const { most } = await seen(drawn.n, null, [0, 0, size[0] * SHARP, size[1] * SHARP], 0);
			if (!alike(most, dark, 3)) wrong.push(`${name} is rgb ${most} in the dark, not ${show(dark)}`);
			if ((await inked(1, true)).includes(true)) wrong.push(`${name} shows through what is in front of it`);
		}
		say.push(`${shown} of ${all.length} labels are in range of the view, and they are the ones shown`);
		say.push(`${billboards.length} floating labels (${near} from the view) and ${surfaces.length} signs read right`);
	}
}
