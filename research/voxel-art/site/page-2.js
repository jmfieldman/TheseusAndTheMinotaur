// Page 2: the 11-biome roster, door studies and per-biome kits.
// One shared WebGL renderer draws every view and copies the frame into that view's 2D canvas,
// so the page needs a single GL context. Scenes are built lazily as they scroll into view.
import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { T, FY, buildLevel, meshVolume, genMap, theseus } from './p2-engine.js';
import { BIOMES, DOOR_STUDIES } from './p2-biomes.js';

const STYLE_NAMES = { arch: 'gatepost', gate: 'gatehouse', stair: 'open stair', tunnel: 'tunnel' };
const SIDE_NAMES = { N: 'north', W: 'west', E: 'east', S: 'south' };
const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');

document.getElementById('app').innerHTML = `
<div class="wrap">
  <header>
    <h1>Biome Roster <span class="unit">· 1 tile = 16</span></h1>
    <p class="lede">Page 2. Every biome in the roster gets a generated board and a kit of its own lamp and decorations. Changes from page 1: hairline grout is the default; the exit tile is plain floor, with the glow moved to a landing outside the gap; blocked tiles are rebuilt per biome, cut into the floor the way the lava pit was; and entrances can come in from the sides. Boards are seeded random mazes for looks only, not solvable levels. Drag any view to orbit; double-click to reset.</p>
  </header>
  <div class="controls" role="group" aria-label="Render controls">
    <div class="ctl"><label for="elev">Camera</label><input id="elev" type="range" min="35" max="89" value="66"><output id="elevOut">66°</output></div>
    <div class="ctl"><label for="zoom">Zoom</label><input id="zoom" type="range" min="70" max="200" value="100"><output id="zoomOut">1.0×</output></div>
    <div class="ctl"><label for="glow">Glow</label><input id="glow" type="range" min="0" max="250" value="75"><output id="glowOut">0.75</output></div>
    <div class="ctl"><label for="grout">Grout</label>
      <select id="grout">
        <option value="hairline" selected>Hairline (1 voxel)</option>
        <option value="bevel">Two-tone bevel</option>
        <option value="none">None</option>
      </select></div>
    <label class="toggle"><input id="ao" type="checkbox" checked> Ambient occlusion</label>
    <label class="toggle"><input id="shadows" type="checkbox" checked> Shadows</label>
    <label class="toggle"><input id="wallBlockers" type="checkbox"> Wall off blocked tiles</label>
  </div>

  <section class="p2-section">
    <div class="p2-head"><h2>Doors</h2><p>Entrances on the side walls, and the exit with its glow moved outside. Shown in the Stone Labyrinth look.</p></div>
    <div class="p2-doors" id="doors"></div>
  </section>

  <section class="p2-section">
    <div class="p2-head"><h2>The roster</h2><p>The eleven biomes from the design wiki, in roster order. Left: a board. Right: the kit. The kit's mini board shows a 3-tile blocker opening into the biome (top right), a lone blocked tile (bottom left) and the exit landing (top); the lamp and decorations stand in a row in front.</p></div>
    <div id="biomes" class="p2-biomes"></div>
  </section>
</div>`;

// ---------- views ----------
const state = { elev: 66, zoom: 1, glow: 0.75, grout: 'hairline', ao: true, shadows: true, wallBlockers: false };
const views = [];
const MAX_LIGHTS = 10;
const litMat = new THREE.MeshLambertMaterial({ vertexColors: true });
const glowMat = new THREE.MeshBasicMaterial({ vertexColors: true });

const io = new IntersectionObserver(entries => {
  for (const e of entries) { const v = views.find(v => v.el === e.target); if (!v) continue; v.visible = e.isIntersecting; if (v.visible) invalidate(v); }
  pump();
}, { rootMargin: '400px 0px' });
new ResizeObserver(() => views.forEach(v => v.visible && invalidate(v))).observe(document.body);

function stage(parent, label, vignette, extraClass = '') {
  const el = document.createElement('div');
  el.className = 'stage ' + extraClass;
  el.tabIndex = 0;
  el.setAttribute('aria-label', label);
  el.innerHTML = `<canvas></canvas><div class="vig" style="background: radial-gradient(ellipse at 50% 48%, transparent 58%, ${vignette} 100%)"></div><div class="busy">Building voxels…</div>`;
  parent.appendChild(el);
  return el;
}

function addView(el, opts) {
  const canvas = el.querySelector('canvas');
  const view = { el, canvas, g2: canvas.getContext('2d'), busy: el.querySelector('.busy'), yaw: 0, elevOff: 0, built: false, stale: true, visible: false, ...opts };
  views.push(view);
  let drag = null;
  el.addEventListener('pointerdown', e => { drag = { x: e.clientX, y: e.clientY, yaw: view.yaw, el: view.elevOff }; el.setPointerCapture(e.pointerId); });
  el.addEventListener('pointermove', e => {
    if (!drag) return;
    view.yaw = drag.yaw - (e.clientX - drag.x) * 0.4;
    view.elevOff = Math.max(35 - state.elev, Math.min(89 - state.elev, drag.el + (e.clientY - drag.y) * 0.25));
    invalidate(view);
  });
  const end = () => { drag = null; };
  el.addEventListener('pointerup', end); el.addEventListener('pointercancel', end);
  el.addEventListener('dblclick', () => { view.yaw = 0; view.elevOff = 0; invalidate(view); });
  io.observe(el);
  return view;
}

// door studies
const STONE = BIOMES[1];
const doorsEl = document.getElementById('doors');
DOOR_STUDIES.forEach((d, i) => {
  const card = document.createElement('figure'); card.className = 'p2-card';
  doorsEl.appendChild(card);
  const el = stage(card, d.title, STONE.vignette, 'wide43');
  const cap = document.createElement('figcaption'); cap.innerHTML = `<b>${esc(d.title)}</b> ${esc(d.note)}`; card.appendChild(cap);
  addView(el, { kind: 'door', biome: STONE, def: {
    seed: 50 + i, entranceStyle: d.style === 'exit' ? 'arch' : d.style,
    map: () => doorMap(d),
    after: d.style === 'exit' ? (ctx) => theseus(ctx.vol, ctx.tx(3) + 8, ctx.tz(1) + 4, FY) : null,
  } });
});

function doorMap(d) {
  const W = 3, H = 2;
  const cells = Array.from({ length: H }, () => Array(W).fill('.'));
  const hE = Array.from({ length: H + 1 }, (_, r) => Array(W).fill(r === 0 || r === H ? '-' : ' '));
  const vE = Array.from({ length: H }, () => Array.from({ length: W + 1 }, (_, c) => c === 0 || c === W ? '|' : ' '));
  vE[0][2] = '|'; hE[1][0] = '-';
  if (d.style === 'exit') { vE[1][W] = 'E'; cells[1][W - 1] = 'X'; cells[0][0] = 'M'; }
  else if (d.side === 'W') { vE[1][0] = 'S'; cells[1][0] = 'T'; cells[0][2] = 'M'; }
  else if (d.side === 'E') { vE[0][W] = 'S'; cells[0][W - 1] = 'T'; cells[1][0] = 'M'; }
  else { hE[0][1] = 'S'; cells[0][1] = 'T'; cells[1][2] = 'M'; }
  return { W, H, cells, hE, vE };
}

function kitMap() {
  const W = 5, H = 2;
  const cells = Array.from({ length: H }, () => Array(W).fill('.'));
  const hE = Array.from({ length: H + 1 }, (_, r) => Array(W).fill(r === 0 || r === H ? '-' : ' '));
  const vE = Array.from({ length: H }, () => Array.from({ length: W + 1 }, (_, c) => c === 0 || c === W ? '|' : ' '));
  for (const [r, c] of [[0, 3], [0, 4], [1, 4], [1, 1]]) cells[r][c] = '#';
  hE[0][1] = 'E'; cells[0][1] = 'X';
  return { W, H, cells, hE, vE };
}

// biome sections
const biomesEl = document.getElementById('biomes');
BIOMES.forEach((B, i) => {
  const L = B.level;
  const sec = document.createElement('article'); sec.className = 'p2-biome'; sec.id = 'biome-' + B.id;
  sec.innerHTML = `
    <div class="p2-bhead">
      <span class="p2-num">${String(i).padStart(2, '0')}</span>
      <div><h3>${esc(B.name)}</h3><p>${esc(B.blurb)}</p>
      <p class="p2-meta">Unlocks: ${esc(B.unlocks)} · Board ${L.W}×${L.H}, ${STYLE_NAMES[B.entranceStyle]} entrance from the ${SIDE_NAMES[L.entrance.side]}, exit ${SIDE_NAMES[L.exit.side]}</p></div>
    </div>
    <div class="p2-pair"></div>
    <p class="p2-kitlist"><b>Kit, left to right:</b> ${B.kit.map(k => esc(k.label)).join(' · ')}</p>`;
  biomesEl.appendChild(sec);
  const pair = sec.querySelector('.p2-pair');
  const board = stage(pair, B.name + ' board', B.vignette);
  const kit = stage(pair, B.name + ' kit', B.vignette);
  addView(board, { kind: 'board', biome: B, def: { seed: L.seed, entranceStyle: B.entranceStyle, map: () => genMap(L) } });
  addView(kit, { kind: 'kit', biome: B, def: { seed: L.seed + 1, entranceStyle: B.entranceStyle, map: kitMap, kit: B.kit, margins: { n: 26, s: 44, e: 18, w: 18 } } });
});

// ---------- shared renderer ----------
const renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(1);
renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFSoftShadowMap;
const composers = new Map();
function composerFor(w, h) {
  const key = w + 'x' + h;
  let c = composers.get(key);
  if (!c) {
    const comp = new EffectComposer(renderer);
    comp.setPixelRatio(1);
    comp.setSize(w, h);
    const rp = new RenderPass(new THREE.Scene(), new THREE.Camera());
    const bloom = new UnrealBloomPass(new THREE.Vector2(w / 2, h / 2), 0.75, 0.55, 1.0);
    comp.addPass(rp); comp.addPass(bloom); comp.addPass(new OutputPass());
    c = { comp, rp, bloom };
    composers.set(key, c);
    if (composers.size > 4) { const [k0, v0] = composers.entries().next().value; v0.comp.dispose?.(); composers.delete(k0); }
  }
  return c;
}

function build(view) {
  const t0 = performance.now();
  if (view.scene) view.scene.traverse(o => { if (o.isMesh) o.geometry.dispose(); });
  const ctx = buildLevel(view.def, { grout: state.grout, wallBlockers: state.wallBlockers }, view.biome);
  if (view.def.after) view.def.after(ctx);
  const { lit, glow, faces, voxels } = meshVolume(ctx.vol, state.ao);
  const B = view.biome, scene = new THREE.Scene();
  scene.background = new THREE.Color(B.bg);
  const litMesh = new THREE.Mesh(lit, litMat); litMesh.castShadow = true; litMesh.receiveShadow = true;
  scene.add(litMesh, new THREE.Mesh(glow, glowMat));
  scene.add(new THREE.HemisphereLight(B.hemi[0], B.hemi[1], B.hemi[2]));
  const cx = ctx.X / 2, cz = ctx.Z / 2;
  const sun = new THREE.DirectionalLight(B.sun.color, B.sun.intensity);
  const sd = new THREE.Vector3(...B.sun.dir).normalize();
  sun.position.set(cx + sd.x * 300, sd.y * 300, cz + sd.z * 300);
  sun.target.position.set(cx, FY, cz);
  sun.castShadow = true;
  const ext = Math.max(ctx.X, ctx.Z) * 0.75;
  Object.assign(sun.shadow.camera, { left: -ext, right: ext, top: ext, bottom: -ext, near: 10, far: 700 });
  sun.shadow.mapSize.set(2048, 2048); sun.shadow.bias = -0.0004; sun.shadow.normalBias = 0.35;
  scene.add(sun, sun.target);
  // Every scene gets exactly MAX_LIGHTS point lights (padded with dark ones) so all scenes share
  // one compiled shader; a different light count per scene forces a slow recompile each time.
  const lights = [...ctx.lights].sort((a, b) => b.intensity - a.intensity).slice(0, MAX_LIGHTS);
  while (lights.length < MAX_LIGHTS) lights.push({ x: 0, y: -50, z: 0, color: 0, intensity: 0, dist: 1 });
  for (const Lt of lights) { const p = new THREE.PointLight(Lt.color, Lt.intensity, Lt.dist, 1.1); p.position.set(Lt.x, Lt.y, Lt.z); scene.add(p); }
  view.scene = scene; view.sun = sun; view.ctx = ctx;
  view.camera = view.camera || new THREE.OrthographicCamera(-1, 1, 1, -1, 1, 2000);
  const door = ctx.doors[0];
  if (view.kind === 'door' && door) {
    const mid = (door.span0 + door.span1) / 2, out = door.side === 'N' || door.side === 'W' ? -1 : 1;
    const c = door.line + out * 6;
    view.fit = door.horiz ? { x: mid, z: c + 4, w: 64, d: 52 } : { x: c, z: mid + 4, w: 64, d: 52 };
  } else if (view.kind === 'board') view.fit = { x: ctx.tx(0) + ctx.W * T / 2, z: ctx.tz(0) + ctx.H * T / 2 + 4, w: ctx.W * T + 30, d: ctx.H * T + 30 };
  else view.fit = { x: ctx.X / 2, z: ctx.Z / 2 + 4, w: ctx.X - 10, d: ctx.Z - 10 };
  view.stats = `${voxels.toLocaleString()} voxels · ${faces.toLocaleString()} faces · ${Math.round(performance.now() - t0)} ms`;
  view.el.title = view.stats;
  view.built = true; view.stale = false; view.busy.hidden = true;
  invalidate(view);
}

function placeCamera(view, w, h) {
  const el = THREE.MathUtils.degToRad(Math.min(89, state.elev + view.elevOff)), yaw = THREE.MathUtils.degToRad(view.yaw);
  const f = view.fit, t = new THREE.Vector3(f.x, FY + 2, f.z), R = 600, cam = view.camera;
  cam.position.set(t.x + R * Math.cos(el) * Math.sin(yaw), t.y + R * Math.sin(el), t.z + R * Math.cos(el) * Math.cos(yaw));
  cam.up.set(0, 1, 0); cam.lookAt(t);
  const c = Math.abs(Math.cos(yaw)), s = Math.abs(Math.sin(yaw));
  const sw = f.w * c + f.d * s, sdp = f.w * s + f.d * c;
  const halfW = sw / 2, halfH = (sdp * Math.sin(el) + 18 * Math.cos(el)) / 2;
  const aspect = w / h, half = Math.max(halfH, halfW / aspect) / state.zoom;
  Object.assign(cam, { left: -half * aspect, right: half * aspect, top: half, bottom: -half, near: 1, far: 2000 });
  cam.updateProjectionMatrix();
}

function draw(view) {
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const w = Math.round(view.el.clientWidth * dpr), h = Math.round(view.el.clientHeight * dpr);
  if (!w || !h) return;
  if (view.canvas.width !== w || view.canvas.height !== h) { view.canvas.width = w; view.canvas.height = h; }
  renderer.setSize(w, h, false);
  renderer.shadowMap.enabled = state.shadows;
  view.sun.castShadow = state.shadows;
  placeCamera(view, w, h);
  if (state.glow > 0) {
    const c = composerFor(w, h);
    c.rp.scene = view.scene; c.rp.camera = view.camera; c.bloom.strength = state.glow;
    c.comp.render();
  } else renderer.render(view.scene, view.camera);
  view.g2.drawImage(renderer.domElement, 0, 0, w, h);
  if (view.sun.shadow.map) { view.sun.shadow.map.dispose(); view.sun.shadow.map = null; }
}

// ---------- scheduling ----------

let pumping = false;
function pump() {
  if (pumping) return;
  const next = views.find(v => v.visible && v.stale);
  if (!next) return;
  pumping = true;
  next.busy.hidden = false;
  setTimeout(() => { try { build(next); } catch (err) { next.busy.textContent = 'Build failed: ' + err.message; next.stale = false; console.error(err); } pumping = false; pump(); }, 16);
}

const dirty = new Set();
let raf = 0;
function invalidate(view) { dirty.add(view); if (!raf) raf = requestAnimationFrame(frame); }
function frame() {
  raf = 0;
  const t0 = performance.now();
  for (const v of [...dirty]) {
    if (!v.visible || !v.built) { dirty.delete(v); continue; }
    draw(v); dirty.delete(v);
    if (performance.now() - t0 > 40) break;   // spread big redraws over several frames
  }
  if (dirty.size) raf = requestAnimationFrame(frame);
}
function rebuildAll() { views.forEach(v => { v.stale = true; }); pump(); }

// ---------- controls ----------
const $ = id => document.getElementById(id);
Object.assign(state, {
  elev: +$('elev').value, zoom: $('zoom').value / 100, glow: $('glow').value / 100, grout: $('grout').value,
  ao: $('ao').checked, shadows: $('shadows').checked, wallBlockers: $('wallBlockers').checked,
});
const sync = () => { $('elevOut').textContent = state.elev + '°'; $('zoomOut').textContent = state.zoom.toFixed(1) + '×'; $('glowOut').textContent = state.glow.toFixed(2); };
sync();
const redrawAll = () => views.forEach(v => v.visible && invalidate(v));
$('elev').addEventListener('input', e => { state.elev = +e.target.value; sync(); redrawAll(); });
$('zoom').addEventListener('input', e => { state.zoom = e.target.value / 100; sync(); redrawAll(); });
$('glow').addEventListener('input', e => { state.glow = e.target.value / 100; sync(); redrawAll(); });
$('shadows').addEventListener('change', e => { state.shadows = e.target.checked; views.forEach(v => v.scene?.traverse(o => { if (o.material) o.material.needsUpdate = true; })); redrawAll(); });
$('grout').addEventListener('change', e => { state.grout = e.target.value; rebuildAll(); });
$('ao').addEventListener('change', e => { state.ao = e.target.checked; rebuildAll(); });
$('wallBlockers').addEventListener('change', e => { state.wallBlockers = e.target.checked; rebuildAll(); });
pump();
