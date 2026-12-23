// The page tools/look builds: draws the scenes scene.luau read out of the real server. Roblox and three.js share their
// axes, so positions and turns go in as they are.
import * as THREE from "three";

const data = JSON.parse(document.getElementById("data").textContent);
const $ = (id) => document.getElementById(id);

const LABEL_SHARPNESS = 2; // canvas pixels per label pixel
const MAX_TEXT = 100; // Roblox's TextScaled never goes over this
const NEAREST_LAMPS = 16;
const SHADOW_REACH = 130; // studs round the view that cast shadows

const renderer = new THREE.WebGLRenderer({ canvas: $("view"), antialias: true, preserveDrawingBuffer: true });
renderer.shadowMap.enabled = true;
const camera = new THREE.PerspectiveCamera(70, 1, 0.2, 3000); // Roblox's own field of view, up and down
camera.rotation.order = "YXZ";

const color = ([r, g, b]) => new THREE.Color().setRGB(r / 255, g / 255, b / 255, THREE.SRGBColorSpace);
const matrixOf = (c, [x, y, z] = [1, 1, 1]) =>
	new THREE.Matrix4()
		.set(c[3], c[4], c[5], c[0], c[6], c[7], c[8], c[1], c[9], c[10], c[11], c[2], 0, 0, 0, 1)
		.scale(new THREE.Vector3(x, y, z));

// Shapes, each filling a box 1 stud a side ------------------------------------------------------

function geometryOf(positions) {
	const g = new THREE.BufferGeometry();
	g.setAttribute("position", new THREE.Float32BufferAttribute(positions, 3));
	g.computeVertexNormals();
	return g;
}
const triangles = (g) => [...(g.index ? g.toNonIndexed() : g).getAttribute("position").array];

// Upright at the back (+Z), sloping down to the front (-Z).
function wedge() {
	const [a, b, c, d] = [[-0.5, -0.5, -0.5], [0.5, -0.5, -0.5], [0.5, -0.5, 0.5], [-0.5, -0.5, 0.5]];
	const [e, f] = [[-0.5, 0.5, 0.5], [0.5, 0.5, 0.5]];
	return geometryOf([a, b, c, a, c, d, d, c, f, d, f, e, a, e, f, a, f, b, a, d, e, b, f, c].flat());
}

// Posts at the corners with a rung every 2 studs, as a climbable frame looks. Its size is needed to space the rungs.
function truss([x, y, z]) {
	const boxes = [];
	const bar = (sx, sy, sz, px, py, pz) =>
		boxes.push(new THREE.BoxGeometry(sx / x, sy / y, sz / z).translate(px / x, py / y, pz / z));
	const thick = 0.25;
	const [hx, hy, hz] = [(x - thick) / 2, (y - thick) / 2, (z - thick) / 2];
	for (const sx of [-1, 1]) for (const sz of [-1, 1]) bar(thick, y, thick, sx * hx, 0, sz * hz);
	for (let at = -hy; at <= hy + 0.01; at += 2) {
		for (const s of [-1, 1]) {
			bar(x, thick, thick, 0, at, s * hz);
			bar(thick, thick, z, s * hx, at, 0);
		}
	}
	return geometryOf(boxes.flatMap(triangles));
}

function painted(g, [r, gr, b]) {
	const n = g.getAttribute("position").count;
	const c = color([r, gr, b]);
	g.setAttribute("color", new THREE.Float32BufferAttribute(Array(n).fill([c.r, c.g, c.b]).flat(), 3));
	return g;
}
function joined(...parts) {
	const g = geometryOf(parts.flatMap(triangles));
	const colors = parts.flatMap((p) => [...p.toNonIndexed().getAttribute("color").array]);
	g.setAttribute("color", new THREE.Float32BufferAttribute(colors, 3));
	return g;
}
const tree = () =>
	joined(
		painted(new THREE.CylinderGeometry(0.08, 0.08, 0.3, 8).translate(0, -0.35, 0), [110, 78, 48]),
		painted(new THREE.ConeGeometry(0.5, 0.75, 12).translate(0, 0.125, 0), [78, 122, 62]),
	);
function rock() {
	const g = new THREE.IcosahedronGeometry(0.5, 1);
	g.computeBoundingBox();
	const s = g.boundingBox.getSize(new THREE.Vector3());
	return painted(g.scale(1 / s.x, 1 / s.y, 1 / s.z), [140, 138, 132]);
}

const SHAPES = {
	Block: new THREE.BoxGeometry(),
	Ball: new THREE.SphereGeometry(0.5, 24, 16),
	Cylinder: new THREE.CylinderGeometry(0.5, 0.5, 1, 32).rotateZ(Math.PI / 2),
	Wedge: wedge(),
	tree: tree(),
	rock: rock(),
};

// The size a part is really drawn at: a ball and a cylinder stay round, as wide as their narrowest side.
function drawnSize({ shape, size: [x, y, z] }) {
	if (shape === "Ball") return Array(3).fill(Math.min(x, y, z));
	if (shape === "Cylinder") return [x, Math.min(y, z), Math.min(y, z)];
	return [x, y, z];
}

// Materials ---------------------------------------------------------------------------------------

// Dark slanted lines over whatever stands in for something that can't be drawn.
function hatched(material) {
	material.onBeforeCompile = (shader) => {
		shader.fragmentShader = shader.fragmentShader.replace(
			"#include <dithering_fragment>",
			"#include <dithering_fragment>\nif (mod(gl_FragCoord.x + gl_FragCoord.y, 14.0) < 3.0) gl_FragColor.rgb *= 0.55;",
		);
	};
	return material;
}
const made = new Map();
function material(kind, transparency) {
	const key = `${kind} ${transparency}`;
	if (!made.has(key)) {
		const see = transparency > 0 ? { transparent: true, opacity: 1 - transparency, depthWrite: false } : {};
		made.set(
			key,
			{
				solid: () => new THREE.MeshLambertMaterial(see),
				neon: () => new THREE.MeshBasicMaterial({ ...see, fog: false }),
				lump: () => hatched(new THREE.MeshLambertMaterial({ vertexColors: true })),
				stand: () => hatched(new THREE.MeshLambertMaterial()),
				unseen: () => new THREE.MeshBasicMaterial({ color: 0xff00ff, wireframe: true, transparent: true, opacity: 0.5 }),
			}[kind](),
		);
	}
	return made.get(key);
}

// Labels --------------------------------------------------------------------------------------------

const measure = document.createElement("canvas").getContext("2d");
const FACE = '"Fredoka One"';
let emOfLine = 1; // a line's height, which is what TextSize gives, is more than the font's own size

function linesAt(text, wrapped, size, width) {
	measure.font = `${size * emOfLine}px ${FACE}`;
	const wide = (s) => measure.measureText(s).width;
	const lines = [];
	for (const given of text.split("\n")) {
		if (!wrapped) {
			lines.push(given);
			continue;
		}
		let line = "";
		for (const word of given.split(" ")) {
			const longer = line ? `${line} ${word}` : word;
			if (line && wide(longer) > width) {
				lines.push(line);
				line = word;
			} else line = longer;
		}
		lines.push(line);
	}
	return { lines, width: Math.max(...lines.map(wide)) };
}

// The largest text that fits, as TextScaled picks it.
function fitted(label, width, height) {
	for (let size = MAX_TEXT; size > 1; size--) {
		const { lines, width: wide } = linesAt(label.text, label.wrapped, size, width);
		if (wide <= width && lines.length * size <= height) return { size, lines };
	}
	return { size: 1, lines: [label.text] };
}

function drawLabel(label, width, height) {
	const canvas = document.createElement("canvas");
	canvas.width = Math.ceil(width * LABEL_SHARPNESS);
	canvas.height = Math.ceil(height * LABEL_SHARPNESS);
	const c = canvas.getContext("2d");
	c.scale(LABEL_SHARPNESS, LABEL_SHARPNESS);
	const css = ([r, g, b], transparency) => `rgb(${r} ${g} ${b} / ${1 - transparency})`;
	c.fillStyle = css(label.background, label.backgroundTransparency);
	c.beginPath();
	c.roundRect(0, 0, width, height, label.corner[0] * Math.min(width, height) + label.corner[1]);
	c.fill();
	const { size, lines } = fitted(label, width * (1 - 2 * label.padding[0]), height * (1 - 2 * label.padding[1]));
	c.font = `${size * emOfLine}px ${FACE}`;
	c.textAlign = "center";
	c.textBaseline = "middle";
	c.lineJoin = "round";
	c.lineWidth = 2;
	const box = c.measureText("x");
	const drop = (box.fontBoundingBoxAscent - box.fontBoundingBoxDescent) / 2; // the middle of a line to "middle"
	lines.forEach((line, i) => {
		const y = height / 2 + (i - (lines.length - 1) / 2) * size + drop;
		c.strokeStyle = css(label.stroke, label.strokeTransparency);
		c.strokeText(line, width / 2, y);
		c.fillStyle = css(label.color, 0);
		c.fillText(line, width / 2, y);
	});
	const texture = new THREE.CanvasTexture(canvas);
	texture.generateMipmaps = false;
	texture.minFilter = THREE.LinearFilter;
	texture.colorSpace = THREE.SRGBColorSpace;
	return texture;
}

const viewport = { value: new THREE.Vector2() }; // in the pixels labels are sized in
const boxes = { value: 0 }; // 1 draws the labels' boxes
const FLAT = new THREE.PlaneGeometry(1, 1);

// A BillboardGui: `offset` along the camera's axes, then as many pixels as it says however far off it is.
function billboard(label) {
	const [sx, ox, sy, oy] = label.size;
	const mesh = new THREE.Mesh(
		FLAT,
		new THREE.ShaderMaterial({
			transparent: true,
			depthWrite: false,
			depthTest: !label.onTop,
			uniforms: {
				map: { value: drawLabel(label, ox + sx, oy + sy) },
				at: { value: new THREE.Vector3(...label.at) },
				offset: { value: new THREE.Vector3(...label.offset) },
				studs: { value: new THREE.Vector2(sx, sy) },
				pixels: { value: new THREE.Vector2(ox, oy) },
				viewport,
				boxes,
			},
			vertexShader: `
				uniform vec3 at, offset;
				uniform vec2 studs, pixels, viewport;
				varying vec2 where;
				void main() {
					vec4 seen = viewMatrix * vec4(at, 1.0);
					seen.xyz += offset + vec3(position.xy * studs, 0.0);
					gl_Position = projectionMatrix * seen;
					gl_Position.xy += position.xy * pixels * 2.0 / viewport * gl_Position.w;
					where = uv;
				}`,
			fragmentShader: `
				uniform sampler2D map;
				uniform float boxes;
				varying vec2 where;
				void main() {
					gl_FragColor = texture2D(map, where);
					vec2 edge = min(where, 1.0 - where) / fwidth(where);
					if (boxes > 0.5 && min(edge.x, edge.y) < 2.0) gl_FragColor = vec4(1.0, 0.1, 0.8, 0.8);
					#include <colorspace_fragment>
				}`,
		}),
	);
	mesh.frustumCulled = false;
	mesh.renderOrder = label.onTop ? 3 : 2;
	mesh.userData = { label };
	// One sized in studs gets its words again for as many pixels as those studs are now, as TextScaled does.
	let drawnFor = 1;
	if (sx || sy) mesh.userData.fit = () => {
		const far = -near.set(...label.at).applyMatrix4(camera.matrixWorldInverse).z - label.offset[2];
		const across = (camera.projectionMatrix.elements[5] * viewport.value.y) / 2 / Math.max(1, far);
		const scale = Math.round(Math.min(100, across));
		if (scale === drawnFor) return;
		drawnFor = scale;
		mesh.material.uniforms.map.value.dispose();
		mesh.material.uniforms.map.value = drawLabel(label, ox + sx * scale, oy + sy * scale);
	};
	return mesh;
}

const FACES = { Front: [0, 2, -1], Back: [0, 2, 1], Left: [2, 0, -1], Right: [2, 0, 1] };

// A SurfaceGui: flat on its face, `pixelsPerStud` to the stud. The light falls on `lightInfluence` of it; the rest
// shows as it is, however dark.
function surface(gui) {
	if (!FACES[gui.face]) throw new Error(`nothing draws a SurfaceGui on the ${gui.face} face (${gui.path})`);
	const [across, out, side] = FACES[gui.face];
	const [w, h] = [gui.size[across], gui.size[1]];
	const texture = drawLabel(gui, w * gui.pixelsPerStud, h * gui.pixelsPerStud);
	const mesh = new THREE.Mesh(
		FLAT,
		new THREE.MeshLambertMaterial({
			map: texture,
			color: new THREE.Color().setScalar(gui.lightInfluence),
			emissiveMap: texture,
			emissive: new THREE.Color().setScalar(1 - gui.lightInfluence),
			transparent: true,
			depthWrite: false,
			polygonOffset: true,
			polygonOffsetFactor: -2,
		}),
	);
	const at = [0, 0, 0];
	at[out] = side * (gui.size[out] / 2 + 0.01);
	const turn = { Front: Math.PI, Back: 0, Left: -Math.PI / 2, Right: Math.PI / 2 }[gui.face];
	mesh.matrixAutoUpdate = false;
	mesh.matrix = matrixOf(gui.cframe)
		.multiply(new THREE.Matrix4().makeTranslation(...at))
		.multiply(new THREE.Matrix4().makeRotationY(turn))
		.scale(new THREE.Vector3(w, h, 1));
	mesh.renderOrder = 1;
	mesh.userData = { label: { ...gui, at: gui.cframe.slice(0, 3) } };
	return mesh;
}

// The ground -----------------------------------------------------------------------------------------

function terrain(t) {
	const group = new THREE.Group();
	const { nx, nz, voxel } = t;
	const x = (i) => t.x0 + (i + 0.5) * voxel;
	const z = (k) => t.z0 + (k + 0.5) * voxel;
	const palette = Object.fromEntries(Object.entries(t.colours).map(([name, c]) => [name, color(c)]));
	const positions = [];
	const colors = [];
	const index = [];
	const wet = [];
	for (let i = 0; i < nx; i++) {
		for (let k = 0; k < nz; k++) {
			const at = i * nz + k;
			positions.push(x(i), t.ground[at], z(k));
			const c = palette[t.materials[at]];
			if (!c) throw new Error(`no colour for ${t.materials[at]} ground`);
			colors.push(c.r, c.g, c.b);
			if (i + 1 < nx && k + 1 < nz) index.push(at, at + 1, at + nz, at + 1, at + nz + 1, at + nz);
			const y = t.water[at];
			if (y !== false) {
				const [a, b, c0, d] = [x(i) - voxel / 2, x(i) + voxel / 2, z(k) - voxel / 2, z(k) + voxel / 2];
				wet.push(a, y, c0, a, y, d, b, y, d, a, y, c0, b, y, d, b, y, c0);
			}
		}
	}
	const land = new THREE.BufferGeometry();
	land.setAttribute("position", new THREE.Float32BufferAttribute(positions, 3));
	land.setAttribute("color", new THREE.Float32BufferAttribute(colors, 3));
	land.setIndex(index);
	land.computeVertexNormals();
	const ground = new THREE.Mesh(land, new THREE.MeshLambertMaterial({ vertexColors: true }));
	ground.receiveShadow = ground.castShadow = true;
	ground.userData.what = "the ground";
	const water = new THREE.Mesh(
		geometryOf(wet),
		new THREE.MeshLambertMaterial({
			color: color(t.waterColor),
			transparent: true,
			opacity: 1 - t.waterTransparency,
			depthWrite: false,
		}),
	);
	water.userData.what = "water";
	group.add(ground, water);
	return group;
}

// The ground's height at (x, z), straight between the columns as it is drawn.
function groundAt(t, x, z) {
	const u = THREE.MathUtils.clamp((x - t.x0) / t.voxel - 0.5, 0, t.nx - 1.001);
	const v = THREE.MathUtils.clamp((z - t.z0) / t.voxel - 0.5, 0, t.nz - 1.001);
	const [i, k] = [Math.floor(u), Math.floor(v)];
	const h = (a, b) => t.ground[(i + a) * t.nz + k + b];
	const [f, g] = [u - i, v - k];
	return f + g <= 1
		? h(0, 0) + f * (h(1, 0) - h(0, 0)) + g * (h(0, 1) - h(0, 0))
		: h(1, 1) + (1 - f) * (h(0, 1) - h(1, 1)) + (1 - g) * (h(1, 0) - h(1, 1));
}

// A fall: a ribbon along the curve the two attachments' X axes pull, as wide along their Y axes as it says.
function beam(b) {
	const axis = (c, n) => new THREE.Vector3(c[3 + n], c[6 + n], c[9 + n]);
	const [p0, p3] = [new THREE.Vector3(...b.from), new THREE.Vector3(...b.to)];
	const curve = new THREE.CubicBezierCurve3(
		p0,
		p0.clone().addScaledVector(axis(b.from, 0), b.curve[0]),
		p3.clone().addScaledVector(axis(b.to, 0), -b.curve[1]),
		p3,
	);
	const positions = [];
	const colors = [];
	const [c0, c1] = b.colors.map(color);
	const STEPS = 20;
	const row = (n) => {
		const t = n / STEPS;
		const side = axis(b.from, 1).lerp(axis(b.to, 1), t).normalize();
		const half = THREE.MathUtils.lerp(b.width[0], b.width[1], t) / 2;
		const p = curve.getPoint(t);
		return [p.clone().addScaledVector(side, -half), p.clone().addScaledVector(side, half), c0.clone().lerp(c1, t)];
	};
	for (let n = 0; n < STEPS; n++) {
		const [a, z, ca] = row(n);
		const [d, e, cb] = row(n + 1);
		for (const [p, c] of [[a, ca], [d, cb], [z, ca], [z, ca], [d, cb], [e, cb]]) {
			positions.push(...p.toArray());
			colors.push(c.r, c.g, c.b);
		}
	}
	const g = geometryOf(positions);
	g.setAttribute("color", new THREE.Float32BufferAttribute(colors, 3));
	const see = { transparent: true, opacity: 1 - b.transparency, depthWrite: false, side: THREE.DoubleSide };
	const mesh = new THREE.Mesh(g, new THREE.MeshLambertMaterial({ vertexColors: true, ...see }));
	mesh.userData.what = "a waterfall";
	return mesh;
}

// A scene ----------------------------------------------------------------------------------------------

// What stands for a camper: legs, body, head, in the real colours and at the real height.
function figureParts(f) {
	const s = f.scale;
	const [x, y, z] = f.cframe;
	const at = (dx, dy, dz) => {
		const p = new THREE.Vector3(dx, dy, dz).applyMatrix4(matrixOf(f.cframe));
		return [p.x, p.y, p.z, ...f.cframe.slice(3)];
	};
	const legs = f.lift - s;
	const all = { path: f.path, transparency: 0, figure: true };
	const piece = (shape, size, cframe, color) => ({ ...all, shape, size, cframe, color });
	return [
		piece("Block", [1.8 * s, legs, 0.9 * s], [x, y - s - legs / 2, z, ...f.cframe.slice(3)], [70, 74, 90]),
		piece("Block", [2 * s, 2 * s, s], at(0, 0, 0), f.shirt),
		piece("Ball", [1.2 * s, 1.2 * s, 1.2 * s], at(0, 1.6 * s, 0), f.skin),
	];
}

function build(id) {
	const s = data.scenes[id];
	const scene = new THREE.Scene();
	const parts = data.parts.filter((p) => p[1] & (1 << id)).map((p) => p[0]);
	const groups = new Map();
	for (const part of [...parts, ...s.figures.flatMap(figureParts)]) {
		let [shape, kind, see] = [part.shape, "solid", part.transparency];
		if (see >= 1) kind = "unseen";
		else if (part.figure) kind = "stand";
		else if (part.mesh) {
			kind = part.mesh.stands === "box" ? "stand" : "lump";
			if (kind === "lump") shape = part.mesh.stands;
			see = 0;
		} else if (part.material === "Neon") kind = "neon";
		if (kind === "unseen" || kind === "lump") see = 0;
		const key = `${shape === "Truss" ? `Truss ${part.size}` : shape} ${kind} ${see}`;
		if (!groups.has(key)) {
			const geometry = shape === "Truss" ? truss(part.size) : SHAPES[shape];
			if (!geometry) throw new Error(`nothing draws the shape ${shape} (${part.path})`);
			groups.set(key, { geometry, kind, see, parts: [] });
		}
		groups.get(key).parts.push(part);
	}
	const meshes = { stand: [], unseen: [] };
	for (const { geometry, kind, see, parts: list } of groups.values()) {
		const mesh = new THREE.InstancedMesh(geometry, material(kind, see), list.length);
		list.forEach((part, i) => {
			mesh.setMatrixAt(i, matrixOf(part.cframe, drawnSize(part)));
			if (kind !== "lump" && kind !== "unseen") mesh.setColorAt(i, color(part.color));
		});
		mesh.userData.parts = list;
		mesh.castShadow = kind !== "unseen" && kind !== "neon" && see < 0.5;
		mesh.receiveShadow = kind !== "unseen";
		if (kind === "stand" || kind === "lump") meshes.stand.push(mesh);
		if (kind === "unseen") meshes.unseen.push(mesh);
		scene.add(mesh);
	}

	const ground = { ...data.terrain, ...s.terrain };
	for (const field of ["ground", "water", "materials"]) {
		ground[field] = [...data.terrain[field]];
		for (const [at, value] of s.terrain[field]) ground[field][at] = value;
	}
	scene.add(terrain(ground), ...s.beams.map(beam));
	const labels = [...s.billboards.map(billboard), ...s.surfaces.map(surface)];
	const signs = new THREE.Group().add(...labels);
	scene.add(signs);

	// The light: the sun's or moon's way over from the hour, the rest from what Sky.luau sets.
	const L = s.lighting;
	const turn = ((L.clock - 6) / 12) * Math.PI;
	const tilt = THREE.MathUtils.degToRad(L.latitude);
	const way = new THREE.Vector3(Math.cos(turn), Math.sin(turn) * Math.cos(tilt), Math.sin(turn) * Math.sin(tilt));
	const day = way.y > 0;
	if (!day) way.negate();
	const sky = color(L.air).multiplyScalar(day ? 1 : 0.12);
	scene.background = sky;
	scene.fog = new THREE.Fog(sky, 400, 2200);
	const ambient = new THREE.AmbientLight(color(L.outdoor), 1.7);
	const sun = new THREE.DirectionalLight(color(L.shift), L.brightness * (day ? 0.85 : 0.18));
	sun.castShadow = true;
	sun.shadow.mapSize.set(4096, 4096);
	sun.shadow.bias = -0.0006;
	sun.shadow.normalBias = 0.06;
	const reach = sun.shadow.camera;
	[reach.left, reach.right, reach.bottom, reach.top] = [-SHADOW_REACH, SHADOW_REACH, -SHADOW_REACH, SHADOW_REACH];
	[reach.near, reach.far] = [1, 900];
	const lamps = Array.from({ length: NEAREST_LAMPS }, () => new THREE.PointLight(0xffffff, 0, 1, 1));
	scene.add(ambient, sun, sun.target, ...lamps);
	return { s, scene, meshes, ground, labels, signs, way, sun, ambient, lamps };
}

// Showing one ------------------------------------------------------------------------------------------

const built = [];
let now, view;

function resize() {
	renderer.setPixelRatio(devicePixelRatio);
	renderer.setSize(innerWidth, innerHeight, false);
	viewport.value.set(innerWidth, innerHeight);
	camera.aspect = innerWidth / innerHeight;
	camera.updateProjectionMatrix();
}

const near = new THREE.Vector3();
// What shows from where the camera is.
function settle() {
	camera.updateMatrixWorld();
	const eye = camera.position;
	for (const label of now.labels) {
		const { at, range } = label.userData.label;
		label.visible = near.set(...at).distanceTo(eye) <= range;
		label.userData.fit?.();
	}
	for (const mesh of now.meshes.stand) mesh.visible = $("stands").checked;
	for (const mesh of now.meshes.unseen) mesh.visible = $("unseen").checked;
	now.signs.visible = $("labels").checked;
}
// Gives where the camera was and which way it looked, as drawn.
function draw() {
	settle();
	const eye = camera.position;
	boxes.value = $("outlines").checked ? 1 : 0;
	now.ambient.intensity = $("bright").checked ? 5 : 1.7;
	// Shadows fall in a square ahead of the camera.
	const ahead = camera.getWorldDirection(near).multiplyScalar(SHADOW_REACH * 0.6).add(eye);
	now.sun.target.position.set(ahead.x, groundAt(now.ground, ahead.x, ahead.z), ahead.z);
	now.sun.position.copy(now.sun.target.position).addScaledVector(now.way, 450);
	const lit = now.s.lights
		.filter((l) => l.enabled)
		.map((l) => [near.set(...l.at).distanceTo(eye), l])
		.sort((a, b) => a[0] - b[0]);
	now.lamps.forEach((lamp, i) => {
		const l = lit[i]?.[1];
		lamp.intensity = l ? l.brightness * 7 : 0;
		if (!l) return;
		lamp.position.set(...l.at);
		lamp.distance = l.range;
		lamp.color.copy(color(l.color));
	});
	renderer.render(now.scene, camera);
	return { from: camera.position.toArray(), along: camera.getWorldDirection(near).toArray() };
}

const round = (v) => v.map((n) => Math.round(n * 10) / 10).join(",");
const hours = (h) => `${Math.floor(h)}:${String(Math.round((h % 1) * 60)).padStart(2, "0")}`;
function stamp() {
	const s = now.s;
	const camp = `season ${s.season}${s.full ? ", full camp" : ""}, ${hours(s.hour)}`;
	$("stamp").innerHTML =
		"Drawn outside Roblox: not Roblox's own lighting; <i></i> hatched shapes stand in for meshes and campers. ";
	$("stamp").append(`${camp}. ${view}`);
	const eye = camera.position;
	const to = camera.getWorldDirection(new THREE.Vector3()).multiplyScalar(20).add(eye);
	$("here").textContent =
		`just look-at "${round(eye.toArray())}" "${round(to.toArray())}" ${s.season} ${s.hour}${s.full ? " full" : ""}`;
}

function show(id) {
	built[id] ??= build(id);
	now = built[id];
	$("scene").value = id;
	$("viewpoint").replaceChildren(...now.s.views.map((v) => new Option(v.title, v.name)));
	$("left").textContent = now.s.leftOut.map((l) => `${l.what} (${l.count})`).join("; ");
}
function look(from, to, title) {
	camera.position.set(...from);
	camera.lookAt(...to);
	view = title;
}
function go(name) {
	const v = now.s.views.find((each) => each.name === name);
	if (!v) throw new Error(`no viewpoint is called ${name}`);
	$("viewpoint").value = name;
	look(v.from, v.to, v.title);
}

// Moving about -----------------------------------------------------------------------------------------

const held = new Set();
const fingers = new Map();
let moved = 0;
addEventListener("keydown", (e) => e.target.tagName !== "SELECT" && held.add(e.code));
addEventListener("keyup", (e) => held.delete(e.code));
addEventListener("blur", () => held.clear());
$("view").addEventListener("pointerdown", (e) => {
	document.activeElement?.blur();
	$("view").setPointerCapture(e.pointerId);
	fingers.set(e.pointerId, e);
	moved = 0;
});
$("view").addEventListener("pointermove", (e) => {
	if (!fingers.has(e.pointerId)) return;
	fingers.set(e.pointerId, e);
	moved += Math.abs(e.movementX) + Math.abs(e.movementY);
	if (fingers.size > 1) {
		camera.translateX(-e.movementX * 0.1);
		camera.translateZ(e.movementY * 0.1);
	} else {
		camera.rotation.y -= e.movementX * 0.004;
		camera.rotation.x = THREE.MathUtils.clamp(camera.rotation.x - e.movementY * 0.004, -1.55, 1.55);
	}
	view = "flying";
});
const lift = (e) => {
	if (e.type === "pointerup" && moved < 4 && fingers.size === 1) pick(e);
	fingers.delete(e.pointerId);
};
$("view").addEventListener("pointerup", lift);
$("view").addEventListener("pointercancel", lift);

function pick(e) {
	const ray = new THREE.Raycaster();
	ray.setFromCamera(new THREE.Vector2((e.clientX / innerWidth) * 2 - 1, 1 - (e.clientY / innerHeight) * 2), camera);
	const seen = now.scene.children.filter((c) => c !== now.signs && c.visible);
	const hit = ray.intersectObjects(seen, true)[0];
	const part = hit?.object.userData.parts?.[hit.instanceId];
	$("picked").textContent = !hit
		? ""
		: part
			? `${part.path}: at ${round(part.cframe.slice(0, 3))}, size ${round(part.size)}`
			: `${hit.object.userData.what} at ${round(hit.point.toArray())}`;
}

let last = 0;
function frame(time) {
	if (document.body.classList.contains("shot")) return; // a picture is drawn once, when it is asked for
	const by = Math.min(0.1, (time - last) / 1000) * (held.has("ShiftLeft") || held.has("ShiftRight") ? 120 : 30);
	last = time;
	const push = (plus, minus) => (held.has(plus) ? by : 0) - (held.has(minus) ? by : 0);
	const [x, y, z] = [push("KeyD", "KeyA"), push("KeyE", "KeyQ"), push("KeyS", "KeyW")];
	if (x || y || z) {
		camera.translateX(x);
		camera.translateZ(z);
		camera.position.y += y;
		view = "flying";
	}
	draw();
	stamp();
	requestAnimationFrame(frame);
}

// What the self-check (check.mjs) and the pictures ask of the page -----------------------------------------

// Every mesh in the scene that is up.
function things() {
	const all = [];
	now.scene.traverse((o) => o.isMesh && all.push(o));
	return all;
}
function shows(object) {
	return object.visible && (!object.parent || shows(object.parent));
}

// The canvas pixels in a box of it (left, top, width, height), RGBA in base64, when all there is to see is the thing at
// `n`, or one instance of it, under an even `light`; with a `wall`, right behind one that hides what isn't on top.
function alone(n, instance, [x, y, w, h], light = 1, wall = false) {
	const thing = things()[n];
	const one = instance === null ? thing.clone() : new THREE.InstancedMesh(thing.geometry, thing.material, 1);
	if (instance !== null) {
		one.instanceMatrix.array.set(thing.instanceMatrix.array.slice(instance * 16, instance * 16 + 16));
		const tint = thing.instanceColor?.array.slice(instance * 3, instance * 3 + 3);
		if (tint) one.setColorAt(0, new THREE.Color(...tint));
	}
	one.matrixAutoUpdate = false;
	one.matrix.copy(thing.matrixWorld);
	one.visible = true;
	const scene = new THREE.Scene().add(one, new THREE.AmbientLight(0xffffff, light * Math.PI));
	scene.background = new THREE.Color(0x000000);
	if (wall) {
		const black = new THREE.Mesh(FLAT, new THREE.MeshBasicMaterial({ color: 0x000000 }));
		black.position.copy(camera.position).add(camera.getWorldDirection(near).multiplyScalar(0.3));
		black.quaternion.copy(camera.quaternion);
		scene.add(black);
	}
	const gl = renderer.getContext();
	renderer.setScissorTest(true); // drawing the rest would only take time
	renderer.setScissor(new THREE.Vector4(x, gl.drawingBufferHeight - y - h, w, h).divideScalar(devicePixelRatio));
	renderer.render(scene, camera);
	renderer.setScissorTest(false);
	const pixels = new Uint8Array(w * h * 4);
	gl.readPixels(x, gl.drawingBufferHeight - y - h, w, h, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
	// WebGL's rows come from the bottom up.
	const rows = Array.from({ length: h }, (_, n) => pixels.subarray((h - 1 - n) * w * 4, (h - n) * w * 4));
	return btoa(rows.map((row) => String.fromCharCode(...row)).join(""));
}

window.look = {
	scenes: data.scenes.map((s) => ({ name: s.name, views: s.views, eye: s.eye })),
	shoot(id, from, to, title) {
		document.body.classList.add("shot");
		show(id);
		if (to) look(from, to, title);
		else go(from);
		const drawn = draw();
		stamp();
		return drawn;
	},
	set(id, on) {
		$(id).checked = on;
	},
	groundAt: (x, z) => groundAt(now.ground, x, z),
	// Puts the camera there: which things show?
	aim(from, to) {
		look(from, to, "self-check");
		settle();
		return things().map(shows);
	},
	// What three.js is given to draw each thing from, as JSON.
	things: () =>
		JSON.stringify(
			things().map((o) => ({
				what: o.userData.what,
				label: !!o.userData.label,
				paths: o.userData.parts?.map((p) => p.path),
				positions: [...o.geometry.getAttribute("position").array],
				index: o.geometry.index && [...o.geometry.index.array],
				matrix: o.matrixWorld.elements,
				colors: o.geometry.getAttribute("color") && [...o.geometry.getAttribute("color").array],
				instances: o.isInstancedMesh && [...o.instanceMatrix.array.slice(0, o.count * 16)],
				tints: o.instanceColor && [...o.instanceColor.array],
				color: o.material.color?.toArray(),
				opacity: o.material.transparent ? o.material.opacity : 1,
			})),
		),
	alone,
};

await document.fonts.load(`20px ${FACE}`);
measure.font = `100px ${FACE}`;
const font = measure.measureText("x");
emOfLine = 100 / (font.fontBoundingBoxAscent + font.fontBoundingBoxDescent);

$("scene").append(...data.scenes.map((s, i) => new Option(s.title, i)));
$("scene").addEventListener("change", (e) => {
	const [at, turn, was] = [camera.position.clone(), camera.rotation.clone(), view];
	show(Number(e.target.value));
	camera.position.copy(at);
	camera.rotation.copy(turn);
	view = was;
});
$("viewpoint").addEventListener("change", (e) => go(e.target.value));
addEventListener("resize", resize);
resize();
show(0);
go(now.s.views[0].name);
requestAnimationFrame(frame);
window.look.ready = true;
