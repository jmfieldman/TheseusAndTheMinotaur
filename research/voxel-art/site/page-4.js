// Page 4: round 4, motion. Everything from page 3, plus per-biome moving elements:
// animated liquid shaders, voxel particles, flapping creatures, rotating gears, drifting clouds.
// One shared WebGL renderer draws every view and copies the frame into that view's 2D canvas.
import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { T, FY, Volume, buildLevel, meshVolume, genMap, theseus, portcullis, GATE_H, hash, jit, shade, rng } from './p4-engine.js';
import { BIOMES, DOOR_STUDIES, EXTRA_PROPS } from './p4-biomes.js';
import { buildFx, liquidMats, uTime } from './p4-fx.js';
const FIRE = new Set([0xff8a2a, 0x5fffc0, 0xffcf6a, 0xffd87a, 0x4ff0d8, 0xff3a1a, 0xffb347]);

const SIDE_NAMES = { N: 'north', W: 'west', E: 'east', S: 'south' };
const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');

document.getElementById('app').innerHTML = `
<div class="wrap">
  <header>
    <h1>Roster, Round 4 <span class="unit">· in motion</span></h1>
    <p class="lede">Page 4. Everything from page 3, now with moving elements in every biome:</p>
    <ul class="p3-changes">
      <li><b>Shipwreck Shore:</b> waves roll in toward the board with foam on the crests; gulls circle, land on the sand and take off again.</li>
      <li><b>Stone Labyrinth:</b> dust motes drift in the lantern light; grit crumbles off the chasm edge and falls into the dark.</li>
      <li><b>Dark Forest:</b> leaves spin down and settle; fireflies blink low over the ground.</li>
      <li><b>Sunken Temple:</b> the water's light drifts, bubbles rise in the pools, green fireflies, teal sparks from the fire pillars.</li>
      <li><b>Volcano:</b> the lava flows, bursts throw glowing blobs, embers rise, vents smoke, braziers flicker.</li>
      <li><b>Frozen Peaks:</b> snowfall, and gusts of wind streak across; the black water shimmers.</li>
      <li><b>Bronze Workshop:</b> the gears in the pit and the standing gears turn; steam from pipes, sparks off anvils.</li>
      <li><b>Marble Ruins:</b> petals drift, butterflies flutter and land, the fountain sprays (on the prop shelf).</li>
      <li><b>Underworld:</b> the Styx swirls, souls rise from it in slow spirals, teal fire throws sparks.</li>
      <li><b>Sky Terraces:</b> clouds drift beneath the terrace, wind streaks pass, birds circle.</li>
      <li><b>Minotaur's Sanctum:</b> the magma churns and bursts, red ash rises from the abyss, bats wheel overhead.</li>
    </ul>
    <p class="lede">Liquids use a shader sampled per voxel, so the motion stays blocky; everything else is made of moving cubes. Boards are seeded random mazes for looks only. Drag any view to orbit; double-click to reset.</p>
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
    <label class="toggle"><input id="animate" type="checkbox" checked> Play animations</label>
  </div>

  <section class="p2-section">
    <div class="p2-head"><h2>Doors</h2><p>The entrance and exit, in the Stone Labyrinth look. Both corridors stay at floor height and run off the edge of the scene.</p></div>
    <div class="p2-doors" id="doors"></div>
  </section>

  <section class="p2-section">
    <div class="p2-head"><h2>The roster</h2><p>For each biome: a board (left) and a mini board (right) with a 3-tile blocker opening into the biome, a lone blocked tile and the exit. Below them, the prop shelf: the lamp and every prop built for that biome so far.</p></div>
    <div id="biomes" class="p2-biomes"></div>
  </section>
</div>`;

// ---------- views ----------
const state = { elev: 66, zoom: 1, glow: 0.75, grout: 'hairline', ao: true, shadows: true, wallBlockers: false, animate: true };
const views = [];
const MAX_LIGHTS = 10;
const litMat = new THREE.MeshLambertMaterial({ vertexColors: true });
const glowMat = new THREE.MeshBasicMaterial({ vertexColors: true });

const io = new IntersectionObserver(entries => {
  for (const e of entries) {
    const v = views.find(v => v.el === e.target); if (!v) continue; v.visible = e.isIntersecting;
    if (v.visible) invalidate(v);
    else if (v.sun?.shadow.map) { v.sun.shadow.map.dispose(); v.sun.shadow.map = null; }   // keep GPU memory to the views on screen
  }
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

const emptyGrid = (W, H) => ({
  W, H,
  cells: Array.from({ length: H }, () => Array(W).fill('.')),
  hE: Array.from({ length: H + 1 }, (_, r) => Array(W).fill(r === 0 || r === H ? '-' : ' ')),
  vE: Array.from({ length: H }, () => Array.from({ length: W + 1 }, (_, c) => c === 0 || c === W ? '|' : ' ')),
});

// ---------- door studies ----------
const STONE = BIOMES[1];
const doorsEl = document.getElementById('doors');
DOOR_STUDIES.forEach((d, i) => {
  const card = document.createElement('figure'); card.className = 'p2-card';
  doorsEl.appendChild(card);
  const el = stage(card, d.title, STONE.vignette, 'wide43');
  const cap = document.createElement('figcaption'); cap.innerHTML = `<b>${esc(d.title)}</b> ${esc(d.note)}`; card.appendChild(cap);
  addView(el, { kind: 'door', biome: STONE, anim: d.anim, def: { seed: 50 + i, gateOpen: d.gate === 'open', animGate: d.anim === 'enter', map: () => doorMap(d) } });
});

function doorMap(d) {
  const g = emptyGrid(3, 2);
  g.vE[0][2] = '|'; g.hE[1][0] = '-';
  if (d.exit) { g.vE[1][3] = 'E'; g.cells[1][2] = 'X'; g.cells[0][0] = 'M'; if (!d.anim) g.cells[1][1] = 'T'; }
  else if (d.side === 'W') { g.vE[1][0] = 'S'; if (!d.anim) g.cells[1][0] = 'T'; g.cells[0][2] = 'M'; }
  else { g.vE[1][3] = 'S'; if (!d.anim) g.cells[1][2] = 'T'; g.cells[0][0] = 'M'; }
  return g;
}

function kitMap() {
  const g = emptyGrid(5, 2);
  for (const [r, c] of [[0, 3], [0, 4], [1, 4], [1, 1]]) g.cells[r][c] = '#';
  g.hE[0][1] = 'E'; g.cells[0][1] = 'X';
  return g;
}

// ---------- biome sections ----------
const biomesEl = document.getElementById('biomes');
BIOMES.forEach((B, i) => {
  const L = B.level, shelf = [...B.kit, ...(EXTRA_PROPS[B.id] || [])];
  const sec = document.createElement('article'); sec.className = 'p2-biome'; sec.id = 'biome-' + B.id;
  sec.innerHTML = `
    <div class="p2-bhead">
      <span class="p2-num">${String(i).padStart(2, '0')}</span>
      <div><h3>${esc(B.name)}</h3><p>${esc(B.blurb)}</p>
      <p class="p2-meta">Unlocks: ${esc(B.unlocks)} · Board ${L.W}×${L.H}, entrance ${SIDE_NAMES[L.entrance.side]}, exit ${SIDE_NAMES[L.exit.side]} · ${shelf.length} props</p></div>
    </div>
    <div class="p2-pair"></div>
    <div class="p3-shelf"></div>
    <p class="p2-kitlist"><b>Prop shelf, left to right, top row then bottom:</b> ${shelf.map(k => esc(k.label)).join(' · ')}</p>`;
  biomesEl.appendChild(sec);
  const pair = sec.querySelector('.p2-pair');
  addView(stage(pair, B.name + ' board', B.vignette), { kind: 'board', biome: B, def: { seed: L.seed, map: () => genMap(L) } });
  addView(stage(pair, B.name + ' mini board', B.vignette), { kind: 'kit', biome: B, def: { seed: L.seed + 1, map: kitMap, margins: { n: 26, s: 26, e: 20, w: 20 } } });
  addView(stage(sec.querySelector('.p3-shelf'), B.name + ' prop shelf', B.vignette, 'shelf'), { kind: 'shelf', biome: B, items: shelf, seed: L.seed + 2 });
});

// a flat display floor with the props laid out in two rows
function buildShelf(B, items, seed) {
  const rows = items.length > 6 ? 2 : 1, cols = Math.ceil(items.length / rows), cell = 23;
  const X = cols * cell + 10, Z = rows === 2 ? 58 : 34, Y = 72, gy = FY - 4;
  const vol = new Volume(X, Y, Z);
  const top = shade(B.floorB, 0.8);
  for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
    for (let y = 0; y < gy; y++) vol.set(x, y, z, B.plinth);
    const seam = x % 13 === 0 || z % 13 === 0;
    vol.set(x, gy, z, seam ? shade(top, 0.88) : jit(top, 0.04, hash(x >> 2, 1, z >> 2)));
  }
  const ctx = { vol, B, X, Y, Z, seed, lights: [], dyn: [], rnd: rng(seed), ground: (x, z) => Math.max(0, vol.top(x, z)), distAt: () => 99, inBlock: () => false };
  items.forEach((item, i) => {
    const row = i < cols ? 0 : 1, col = row ? i - cols : i;
    const cx = 5 + col * cell + (cell >> 1) + (row ? (cell >> 2) : 0), cz = row ? 42 : 18;
    try { item.build(ctx, cx, cz, gy); } catch (err) { console.error(item.label, err); }
  });
  return ctx;
}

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
    comp.setPixelRatio(1); comp.setSize(w, h);
    const rp = new RenderPass(new THREE.Scene(), new THREE.Camera());
    const bloom = new UnrealBloomPass(new THREE.Vector2(w / 2, h / 2), 0.75, 0.55, 1.0);
    comp.addPass(rp); comp.addPass(bloom); comp.addPass(new OutputPass());
    c = { comp, rp, bloom };
    composers.set(key, c);
    if (composers.size > 5) { const [k0, v0] = composers.entries().next().value; v0.comp.dispose?.(); composers.delete(k0); }
  }
  return c;
}

function meshOf(vol, cast = true) {
  const { lit, glow } = meshVolume(vol, state.ao);
  const g = new THREE.Group();
  const m = new THREE.Mesh(lit, litMat); m.castShadow = cast; m.receiveShadow = true;
  g.add(m, new THREE.Mesh(glow, glowMat));
  return g;
}

function build(view) {
  const t0 = performance.now();
  if (view.scene) view.scene.traverse(o => { if (o.isMesh) o.geometry.dispose(); });
  const B = view.biome;
  const ctx = view.kind === 'shelf' ? buildShelf(B, view.items, view.seed) : buildLevel(view.def, { grout: state.grout, wallBlockers: state.wallBlockers }, B);
  const { lit, glow, liquids, faces, voxels } = meshVolume(ctx.vol, state.ao);
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(B.bg);
  const litMesh = new THREE.Mesh(lit, litMat); litMesh.castShadow = true; litMesh.receiveShadow = true;
  scene.add(litMesh, new THREE.Mesh(glow, glowMat));
  liquids.forEach((geo, tag) => { if (tag && liquidMats[tag] && geo.attributes.position.count) { const m = new THREE.Mesh(geo, liquidMats[tag]); m.receiveShadow = true; scene.add(m); } });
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
  // Every scene gets exactly MAX_LIGHTS point lights (padded with dark ones) so all scenes
  // share one compiled shader; a different light count per scene forces a slow recompile.
  const lights = [...ctx.lights].sort((a, b) => b.intensity - a.intensity).slice(0, MAX_LIGHTS);
  while (lights.length < MAX_LIGHTS) lights.push({ x: 0, y: -50, z: 0, color: 0, intensity: 0, dist: 1 });
  view.flicker = [];
  for (const Lt of lights) {
    const p = new THREE.PointLight(Lt.color, Lt.intensity, Lt.dist, 1.1); p.position.set(Lt.x, Lt.y, Lt.z); scene.add(p);
    Lt.fire = FIRE.has(Lt.color);
    if (Lt.fire) view.flicker.push({ p, base: Lt.intensity, ph: Math.random() * 6 });
  }
  view.scene = scene; view.sun = sun; view.ctx = ctx;
  view.fx = buildFx(scene, ctx, B, { lit: litMat, glow: glowMat }, lights);
  view.camera = view.camera || new THREE.OrthographicCamera(-1, 1, 1, -1, 1, 2000);
  setupAnim(view, ctx, scene);
  const door = ctx.doors?.[0];
  if (view.kind === 'door' && door) {
    const mid = (door.span0 + door.span1) / 2, out = door.side === 'N' || door.side === 'W' ? -1 : 1;
    const c = door.line + out * 4;
    view.fit = door.horiz ? { x: mid, z: c + 4, w: 70, d: 56 } : { x: c, z: mid + 4, w: 70, d: 56 };
  } else if (view.kind === 'board') view.fit = { x: ctx.tx(0) + ctx.W * T / 2, z: ctx.tz(0) + ctx.H * T / 2 + 4, w: ctx.W * T + 30, d: ctx.H * T + 30 };
  else if (view.kind === 'shelf') { view.fit = { x: ctx.X / 2, z: ctx.Z / 2 + 2, w: ctx.X - 4, d: ctx.Z - 4 }; view.el.style.aspectRatio = (ctx.X / (ctx.Z * 0.95 + 14)).toFixed(3); }
  else view.fit = { x: ctx.X / 2, z: ctx.Z / 2 + 4, w: ctx.X - 10, d: ctx.Z - 10 };
  view.el.title = `${voxels.toLocaleString()} voxels · ${faces.toLocaleString()} faces · ${Math.round(performance.now() - t0)} ms`;
  view.built = true; view.stale = false; view.busy.hidden = true;
  invalidate(view);
}

// ---------- animation: Theseus walks in and the gate drops, or he steps out ----------
function setupAnim(view, ctx, scene) {
  view.tick = null;
  if (!view.anim) return;
  const d = ctx.doors[0];
  const o = d.side === 'W' ? [-1, 0] : d.side === 'E' ? [1, 0] : d.side === 'N' ? [0, -1] : [0, 1];
  const tv = new Volume(8, 8, 8); theseus(tv, 0, 0, 0);
  const hero = meshOf(tv); scene.add(hero);
  const tilePos = (r, c) => [ctx.tx(c) + 4, ctx.tz(r) + 4];
  const at = (p, k) => [p[0] + o[0] * k, p[1] + o[1] * k];
  const hop = (a, b, u) => { const e = Math.min(1, Math.max(0, u)); return [a[0] + (b[0] - a[0]) * e, FY + Math.sin(Math.PI * e) * 5, a[1] + (b[1] - a[1]) * e]; };
  if (view.anim === 'enter') {
    const gv = new Volume(ctx.X, ctx.Y, ctx.Z); portcullis(ctx, d, gv, false);
    const gate = meshOf(gv); scene.add(gate);
    const lift = -(GATE_H + 2);
    const p0 = tilePos(1, d.side === 'W' ? 0 : 2), p1 = at(p0, 16), p2 = at(p0, 32), p3 = at(p0, 48);
    view.tick = (t) => {
      t %= 4.6;
      let p = t < 0.5 ? hop(p3, p2, (t - 0.15) / 0.35) : t < 1.0 ? hop(p2, p1, (t - 0.6) / 0.35) : hop(p1, p0, (t - 1.05) / 0.35);
      if (t >= 1.4) { const u = (t - 1.4) / 0.18; p = [p0[0], FY - (u > 0 && u < 1 ? Math.sin(Math.PI * u) * 0.6 : 0), p0[1]]; }
      hero.position.set(p[0], p[1], p[2]);
      const g = (t - 1.7) / 0.22;
      gate.position.y = g <= 0 ? lift : g >= 1 ? (g < 1.4 ? Math.sin((g - 1) / 0.4 * Math.PI) * 1.2 : 0) : lift * (1 - g) * (1 - g);
    };
  } else {
    const p0 = tilePos(1, 1), p1 = tilePos(1, 2), p2 = at(p1, 90);
    view.tick = (t) => {
      t %= 3.6;
      let p;
      if (t < 0.6) p = [p0[0], FY, p0[1]];
      else if (t < 1.0) p = hop(p0, p1, (t - 0.6) / 0.4);
      else if (t < 1.3) p = [p1[0], FY, p1[1]];
      else { const u = Math.min(1, (t - 1.3) / 0.55); const e = u * u; p = [p1[0] + (p2[0] - p1[0]) * e, FY + Math.abs(Math.sin(u * Math.PI * 4)) * 1.5 * (1 - u), p1[1] + (p2[1] - p1[1]) * e]; }
      hero.position.set(p[0], p[1], p[2]);
      hero.visible = t < 2.2;
    };
  }
  view.tick(0);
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
let raf = 0, lastAnim = 0;
const clock0 = performance.now();
function invalidate(view) { dirty.add(view); if (!raf) raf = requestAnimationFrame(frame); }
function frame(now) {
  raf = 0;
  const t0 = performance.now();
  if (state.animate && now - lastAnim > 33) {
    const dt = Math.min(0.1, (now - (lastAnim || now)) / 1000) || 1 / 30;
    lastAnim = now;
    const t = (now - clock0) / 1000;
    uTime.value = t;
    for (const v of views) {
      if (!v.visible || !v.built || !moving(v)) continue;
      v.tick?.(t);
      for (const f of v.fx) f.update(t, dt);
      for (const l of v.flicker) l.p.intensity = l.base * (0.8 + 0.14 * Math.sin(t * 9 + l.ph) + 0.08 * Math.sin(t * 23 + l.ph * 2));
      dirty.add(v);
    }
  }
  for (const v of [...dirty]) {
    if (!v.visible || !v.built) { dirty.delete(v); continue; }
    draw(v); dirty.delete(v);
    if (performance.now() - t0 > 40) break;
  }
  const animating = state.animate && views.some(v => v.visible && v.built && moving(v));
  if (dirty.size || animating) raf = requestAnimationFrame(frame);
}
const moving = v => !!v.tick || (v.fx && v.fx.length > 0) || (v.flicker && v.flicker.length > 0) || v.kind !== 'door';
function rebuildAll() { views.forEach(v => { v.stale = true; }); pump(); }

// ---------- controls ----------
const $ = id => document.getElementById(id);
Object.assign(state, {
  elev: +$('elev').value, zoom: $('zoom').value / 100, glow: $('glow').value / 100, grout: $('grout').value,
  ao: $('ao').checked, shadows: $('shadows').checked, wallBlockers: $('wallBlockers').checked,
  animate: $('animate').checked && !matchMedia('(prefers-reduced-motion: reduce)').matches,
});
$('animate').checked = state.animate;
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
$('animate').addEventListener('change', e => { state.animate = e.target.checked; redrawAll(); });
pump();
