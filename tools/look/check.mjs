// Holds what the page draws to numbers worked out here from the exported data alone, with none of three.js: where a
// point lands on the picture, how big a label is on it, and the box each part fills.

const FOV = 70;
const PLACE = 0.05; // studs a corner may be off: the export rounds to 0.00001
const PIXEL = 1;

const sub = (a, b) => a.map((v, i) => v - b[i]);
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const unit = (a) => a.map((v) => v / Math.hypot(...a));
// How far in front of the camera a point is.
const depth = (point, view) => dot(sub(point, view.from), unit(sub(view.to, view.from)));

// The pixel a point lands on, `offset` studs along the camera's own axes from it, seen from `from` towards `to`.
export function pixel(point, { from, to }, [width, height], offset = [0, 0, 0]) {
	const back = unit(sub(from, to));
	const right = unit(cross([0, 1, 0], back));
	const up = cross(back, right);
	const away = sub(point, from);
	const [x, y, z] = [right, up, back].map((axis, i) => dot(away, axis) + offset[i]);
	const scale = height / 2 / Math.tan((FOV / 2) * (Math.PI / 180)) / -z;
	return [width / 2 + x * scale, height / 2 - y * scale];
}

// The columns of a CFrame's turn: where its own X, Y and Z point.
const axes = (c) => [3, 4, 5].map((i) => [c[i], c[i + 3], c[i + 6]]);
const place = (c, local) => [0, 1, 2].map((i) => c[i] + axes(c).reduce((sum, axis, k) => sum + axis[i] * local[k], 0));

// How far a part reaches from its middle along each world axis: [low, high] for each.
export function box({ shape, size, cframe }) {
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

// Round shapes are drawn with flat sides, so their boxes may fall a little short, never over.
const slack = (part) =>
	part.mesh && part.mesh.stands !== "box"
		? Math.max(...part.size) * 0.3
		: part.shape === "Ball" || part.shape === "Cylinder"
			? Math.min(part.size[1], part.size[2]) * 0.01
			: 0;

const turned = (part) => axes(part.cframe).every((a) => a.every((v) => Math.abs(v) < 0.999));

// Checks the scene that is up. `browser` is Playwright's page, showing scene `id` from `view`.
export async function check(browser, id, view, size) {
	const wrong = [];
	const say = [];
	const ask = (run, arg) => browser.evaluate(run, arg);
	const parts = await ask(() => look.parts());

	// Points: the middles of the nearest parts in front of the camera, a small ball drawn at each.
	const ahead = parts
		.map((p) => ({ p, at: pixel(p.cframe, view, size), far: depth(p.cframe, view) }))
		.filter(({ at, far }) => far > 10 && at[0] > 40 && at[1] > 40 && at[0] < size[0] - 40 && at[1] < size[1] - 40)
		.sort((a, b) => a.far - b.far);
	const points = [0, 0.25, 0.5, 0.75, 0.99].map((f) => ahead[Math.floor(f * ahead.length)]);
	let worst = 0;
	for (const { p, at, far } of points) {
		const seen = await ask(([c, r]) => look.probe(c, r), [p.cframe.slice(0, 3), far * 0.004]);
		const off = seen ? Math.hypot((seen[0] + seen[2]) / 2 - at[0], (seen[1] + seen[3]) / 2 - at[1]) : Infinity;
		worst = Math.max(worst, off);
		if (off > PIXEL) wrong.push(`${p.path}'s middle is drawn ${off.toFixed(2)} px from where a camera puts it`);
	}
	say.push(`${points.length} points within ${worst.toFixed(2)} px of a hand-made camera`);

	// Labels: as many pixels as they say, near and far, about the point they hang on.
	const labels = await ask(() => look.labels());
	const flat = labels
		.map((l, i) => ({ l, i, at: pixel(l.at, view, size, l.offset), far: depth(l.at, view) }))
		.filter(({ l, at, far }) => {
			const [w, h] = [l.size[1] / 2, l.size[3] / 2];
			return !l.size[0] && far > 1 && at[0] > w && at[1] > h && at[0] < size[0] - w && at[1] < size[1] - h;
		})
		.sort((a, b) => a.far - b.far);
	if (flat.length < 2) wrong.push("fewer than two labels are in view, so their size isn't checked");
	for (const { l, i, at, far } of [flat[0], flat[flat.length - 1]].filter(Boolean)) {
		const seen = await ask((n) => look.labelPixels(n), i);
		const want = [at[0] - l.size[1] / 2, at[1] - l.size[3] / 2, at[0] + l.size[1] / 2, at[1] + l.size[3] / 2];
		const off = seen ? Math.max(...seen.map((v, k) => Math.abs(v - want[k]))) : Infinity;
		const name = JSON.stringify(l.text);
		if (off > PIXEL) wrong.push(`the label ${name} fills ${seen}, not ${want.map((v) => v.toFixed(1))}`);
		else say.push(`label ${name} is ${l.size[1]}x${l.size[3]} px at ${far.toFixed(0)} studs`);
	}
	const shown = (await ask(() => look.shownLabels())).filter((i) => i < labels.length);
	const inRange = labels.flatMap((l, i) => (Math.hypot(...sub(l.at, view.from)) <= l.range ? [i] : []));
	if (String(shown) !== String(inRange)) wrong.push(`labels ${shown} show, but ${inRange} are in range`);
	else say.push(`${shown.length} of ${labels.length} labels are in range, and they are the ones shown`);

	// Parts: the box each fills.
	const drawn = await ask(() => look.bounds());
	const count = {};
	parts.forEach((part, i) => {
		const want = box(part);
		const short = slack(part) + PLACE;
		const fits = want.every(
			([low, high], a) =>
				drawn[i][a][0] > low - PLACE &&
				drawn[i][a][0] < low + short &&
				drawn[i][a][1] < high + PLACE &&
				drawn[i][a][1] > high - short,
		);
		const kind = `${turned(part) ? "turned " : ""}${part.shape}`;
		count[kind] = (count[kind] ?? 0) + 1;
		if (!fits) wrong.push(`${part.path} (${kind}) fills ${JSON.stringify(drawn[i])}, not ${JSON.stringify(want)}`);
	});
	say.push(`boxes right: ${Object.entries(count).map(([kind, n]) => `${n} ${kind}`).join(", ")}`);

	// A box alone can't tell a wedge back to front, or inside out.
	for (const part of parts.filter((p) => p.shape === "Wedge")) {
		const corners = await ask((i) => look.corners(i), parts.indexOf(part));
		const has = (local) =>
			corners.some((c) => Math.hypot(...sub(c, place(part.cframe, local.map((s, k) => (s * part.size[k]) / 2)))) < PLACE);
		let volume = 0;
		for (let n = 0; n < corners.length; n += 3) {
			const [a, b, c] = corners.slice(n, n + 3).map((v) => sub(v, part.cframe));
			volume += dot(a, cross(b, c)) / 6;
		}
		const half = (part.size[0] * part.size[1] * part.size[2]) / 2;
		if (!has([1, 1, 1]) || !has([-1, 1, 1]) || has([1, 1, -1]) || has([-1, 1, -1]))
			wrong.push(`${part.path} isn't highest at its back`);
		if (Math.abs(volume - half) > half * 0.01) wrong.push(`${part.path} is inside out: ${volume}, not ${half}`);
	}
	return { wrong, say };
}
