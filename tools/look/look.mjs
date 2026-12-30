// Draws the camp without Roblox Studio (README, See the camp without Studio).
//   node tools/look/look.mjs all [season hour [full]]            every picture and the page
//   node tools/look/look.mjs page                                the page only, no browser needed
//   node tools/look/look.mjs at <from> <to> [season hour [full]] [--no-labels] [--boxes] [--unseen] [--bright]
import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { fileURLToPath, pathToFileURL } from "node:url";
import { page as pageOf } from "./build.mjs";

const HERE = fileURLToPath(new URL(".", import.meta.url));
const ROOT = fileURLToPath(new URL("../..", import.meta.url));
const OUT = `${ROOT}build/look/`;
const DATA = `${ROOT}build/look-data/`;
const SIZE = [1280, 720]; // a small window, in the pixels Roblox sizes labels in

const SCENES = [
	{ name: "opening", title: "Opening season, 10:00", season: 1, hour: 10, full: false },
	{ name: "season3", title: "Season 3, 14:00", season: 3, hour: 14, full: false },
	{ name: "full-day", title: "Full camp, noon", season: 3, hour: 12, full: true },
	{ name: "full-night", title: "Full camp, 21:30", season: 3, hour: 21.5, full: true },
	{ name: "outfits-day", title: "Counselor outfits, by day", season: 3, hour: 12, full: true, outfits: true },
	{ name: "outfits-night", title: "Counselor outfits, at night", season: 3, hour: 21.5, full: true, outfits: true },
	{ name: "lodges-day", title: "Lodge levels, noon", season: 5, hour: 12, full: true, lodges: "row" },
	{ name: "lodges-night", title: "Lodge levels, 21:30", season: 5, hour: 21.5, full: true, lodges: "row" },
	{ name: "lodge-camp-day", title: "Lodge 1 at level 4, noon", season: 4, hour: 12, full: true, lodges: "camp" },
	{ name: "lodge-camp-night", title: "Lodge 1 at level 4, 21:30", season: 4, hour: 21.5, full: true, lodges: "camp" },
];

function fail(message) {
	console.error(message);
	process.exit(1);
}

// "3 21.5 full" → its scene.
function chosen([season, hour, full, ...more]) {
	const [s, h] = [Number(season), Number(hour)];
	if (!Number.isInteger(s) || s < 1 || !(h >= 0 && h < 24)) fail(`not a season and an hour: ${season} ${hour}`);
	if (more.length > 0) fail(`too many words: ${more.join(" ")}`);
	if (full && full !== "full") fail(`the third word can only be "full", not ${full}`);
	const known = SCENES.find((c) => c.season === s && c.hour === h && c.full === !!full);
	const name = `season${s}-${h}${full ? "-full" : ""}`;
	const title = `Season ${s}, ${h} o'clock${full ? ", full camp" : ""}`;
	return known ?? { name, title, season: s, hour: h, full: !!full };
}

// When anything a scene is made from last changed.
function changed(paths) {
	return Math.max(
		...paths.map((path) => {
			const about = statSync(path);
			if (!about.isDirectory()) return about.mtimeMs;
			return Math.max(about.mtimeMs, changed(readdirSync(path).map((f) => `${path}/${f}`))); // its own: a file gone
		}),
	);
}

// Runs the server for a scene, unless it has been and nothing changed since.
function exported(scene) {
	const file = `${DATA}${scene.name}.json`;
	const from = ["src", "tests/roblox.luau"].map((f) => ROOT + f);
	const readers = readdirSync(HERE).filter((f) => f.endsWith(".luau") || f === "look.mjs").map((f) => HERE + f);
	const read = () => {
		const out = { ...scene, ...JSON.parse(readFileSync(file, "utf8")) };
		out.figures = Object.values(out.figures); // the server's JSON writes an empty list as {}
		return out;
	};
	if (existsSync(file) && statSync(file).mtimeMs > changed([...from, ...readers])) return Promise.resolve(read());
	const args = ["run", "tools/look/export", String(scene.season), String(scene.hour), String(scene.full), file];
	if (scene.outfits) args.push("outfits");
	if (scene.lodges) args.push(scene.lodges);
	return new Promise((done, broke) => {
		spawn("lune", args, { cwd: ROOT, stdio: "inherit" })
			.on("error", broke)
			.on("exit", (code) => (code === 0 ? done(read()) : broke(new Error(`the ${scene.name} scene wasn't exported`))));
	});
}

async function build(scenes, file) {
	const lock = `${HERE}node_modules/.package-lock.json`;
	if (!existsSync(lock) || statSync(lock).mtimeMs < statSync(`${HERE}package-lock.json`).mtimeMs) {
		execFileSync("npm", ["ci", "--ignore-scripts", "--no-audit", "--no-fund"], {
			cwd: HERE,
			stdio: "inherit",
			shell: process.platform === "win32",
		});
	}
	mkdirSync(DATA, { recursive: true });
	mkdirSync(OUT, { recursive: true });
	const data = await Promise.all(scenes.map(exported));
	const html = pageOf(data);
	writeFileSync(file, html);
	console.log(`${file} (${(html.length / 1e6).toFixed(1)} MB)`);
	for (const { what, count } of data[data.length - 1].leftOut) console.log(`  not drawn: ${what} (${count})`);
	return data;
}

async function browse(file, run) {
	let playwright;
	try {
		playwright = createRequire(import.meta.url)("playwright");
	} catch {
		fail("the pictures need Playwright and its Chromium: npm install -g playwright, then NODE_PATH=$(npm root -g)");
	}
	const browser = await playwright.chromium.launch({
		args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
	});
	try {
		const page = await browser.newPage({ viewport: { width: SIZE[0], height: SIZE[1] }, deviceScaleFactor: 2 });
		page.setDefaultTimeout(120_000);
		const errors = [];
		page.on("pageerror", (e) => errors.push(e.message));
		page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
		await page.goto(pathToFileURL(file).href);
		await page.waitForFunction(() => window.look?.ready).catch((e) => errors.push(e.message));
		if (errors.length === 0) await run(page);
		if (errors.length > 0) fail(`the page broke: ${errors.join("; ")}`);
	} finally {
		await browser.close();
	}
}

async function shoot(page, file) {
	await page.screenshot({ path: file });
	console.log(file);
}

async function all(words) {
	const scenes = words.length > 0 ? [chosen(words)] : SCENES;
	rmSync(OUT, { recursive: true, force: true });
	const file = `${OUT}index.html`;
	const data = await build(scenes, file);
	const wrong = [];
	await browse(file, async (page) => {
		for (const [id, scene] of data.entries()) {
			for (const view of scene.views) {
				const camera = await page.evaluate(([i, name]) => look.shoot(i, name), [id, view.name]);
				const far = Math.hypot(...view.to.map((v, i) => v - view.from[i]));
				const off = view.to.map((v, i) => camera.from[i] + camera.along[i] * far - v);
				const moved = view.from.map((v, i) => camera.from[i] - v);
				if (Math.hypot(...off, ...moved) > 0.01) wrong.push(`${scene.name}: ${view.name} is taken from elsewhere`);
				await shoot(page, `${OUT}${scene.name}-${view.name}.png`);
			}
		}
	});
	if (wrong.length > 0) fail(wrong.join("\n"));
}

const FLAGS = {
	"--no-labels": ["labels", false],
	"--boxes": ["outlines", true],
	"--unseen": ["unseen", true],
	"--bright": ["bright", true],
};

async function at(words) {
	const flags = words.filter((w) => w.startsWith("--"));
	const [from, to, ...scene] = words.filter((w) => !w.startsWith("--"));
	for (const flag of flags) if (!FLAGS[flag]) fail(`no such option: ${flag} (${Object.keys(FLAGS).join(" ")})`);
	const point = (word) => {
		const numbers = (word ?? "").split(",").map(Number);
		if (![2, 3].includes(numbers.length) || numbers.some(Number.isNaN) || !word) fail(`not x,y,z or x,z: ${word}`);
		return numbers;
	};
	const [a, b] = [point(from), point(to)];
	const which = scene.length > 0 ? chosen(scene) : SCENES[2];
	const file = `${DATA}at.html`;
	await build([which], file);
	await browse(file, async (page) => {
		for (const flag of flags) await page.evaluate(([id, on]) => look.set(id, on), FLAGS[flag]);
		await page.evaluate(
			([p, q]) => {
				look.shoot(0, look.scenes[0].views[0].name);
				// "x,z" is a player's eye over the ground there.
				const full = (v) => (v.length === 3 ? v : [v[0], look.groundAt(v[0], v[1]) + look.scenes[0].eye, v[1]]);
				look.shoot(0, full(p), full(q), `from ${full(p).map((n) => n.toFixed(1))} to ${full(q).map((n) => n.toFixed(1))}`);
			},
			[a, b],
		);
		await shoot(page, `${OUT}${which.name}-at-${from}-to-${to}${flags.join("")}.png`);
	});
}

const [command, ...words] = process.argv.slice(2);
if (command === "all") await all(words);
else if (command === "page") await build(SCENES, `${OUT}index.html`);
else if (command === "at") await at(words);
else fail("usage: look.mjs all [season hour [full]] | page | at <from> <to> [season hour [full]]");
