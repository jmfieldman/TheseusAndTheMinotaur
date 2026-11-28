// Page 1: round 2 of the voxel studies, frozen. Do not edit; copy into a new page instead.
import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';

document.getElementById('app').innerHTML = `
<div class="wrap">
  <header>
    <h1>Voxel Board Studies <span class="unit">· 1 tile = 16</span></h1>
    <p class="lede">Round 2: two-tone grout, flush wall joints, a softer groove, and <b>blocked tiles</b>. A blocked tile becomes biome scenery (rubble, forest, a lava pool, a snowbank). Where blocked tiles touch each other the walls between them disappear, and where they touch the board edge the boundary wall opens and the biome flows in. Every surface in these renders is a <b>unit cube</b>; no other primitive exists. A tile is 16 cubes wide, and every element below is sized in whole cubes from that. Lighting is a sun, a sky fill, per-vertex ambient occlusion, real lantern lights and bloom on glowing voxels. Drag a board to orbit it; double-click to reset.</p>
  </header>

  <div class="controls" role="group" aria-label="Render controls">
    <div class="ctl"><label for="elev">Camera</label><input id="elev" type="range" min="35" max="89" value="66"><output id="elevOut">66°</output></div>
    <div class="ctl"><label for="zoom">Zoom</label><input id="zoom" type="range" min="70" max="200" value="100"><output id="zoomOut">1.0×</output></div>
    <label class="toggle"><input id="ao" type="checkbox" checked> Ambient occlusion</label>
    <div class="ctl"><label for="glow">Glow</label><input id="glow" type="range" min="0" max="250" value="75"><output id="glowOut">0.75</output></div>
    <div class="ctl"><label for="grout">Grout</label>
      <select id="grout">
        <option value="bevel" selected>Two-tone bevel</option>
        <option value="hairline">Hairline (1 voxel)</option>
        <option value="dark">Dark ring (round 1)</option>
        <option value="none">None</option>
      </select></div>
    <label class="toggle"><input id="ao" type="checkbox" checked> Ambient occlusion</label>
    <label class="toggle"><input id="shadows" type="checkbox" checked> Shadows</label>
    <label class="toggle"><input id="wallBlockers" type="checkbox"> Wall off blocked tiles</label>
    <span class="hint">Grout, AO and wall options rebuild the meshes.</span>
  </div>

  <div class="grid" id="grid"></div>

  <section class="kit">
    <h2>The voxel kit</h2>
    <p class="notes">All four boards are built by one generator from ASCII level maps. These are the sizes it uses. W×D×H is width (x) × depth (z) × height (y), in voxels. The floor's walking surface is height 0.</p>
    <div class="tablewrap">
      <table>
        <thead><tr><th>Element</th><th>Voxels</th><th>Construction</th></tr></thead>
        <tbody>
          <tr><td>Tile</td><td class="v">16×16, 6 deep</td><td>Two-tone checker with per-tile and per-voxel tint jitter. Grout is flush. Two-tone bevel: each tile's north and west ring is 8% lighter and its south and east ring 10% darker, so every joint reads as a light line beside a dark one. Hairline: only the north and west ring, 12% darker.</td></tr>
          <tr><td>Interior wall</td><td class="v">2 thick × 6 high</td><td>Centered on the tile edge, so it takes 1 voxel from each tile. Bricks are 4×2, staggered by 2 per course. The top course is a lighter cap.</td></tr>
          <tr><td>Boundary wall</td><td class="v">4 thick × 8 high</td><td>1 voxel inside the board, 3 outside.</td></tr>
          <tr><td>Joint</td><td class="v">2×2 to 4×4, flush</td><td>At every lattice point a wall touches, filled to the height of the tallest wall meeting there, with no raised bump. Its bricks continue the wall's courses.</td></tr>
          <tr><td>Theseus</td><td class="v">8×8×8</td><td>Half a tile. A 2-voxel darker base band marks his fixed down face. Two eye voxels sit on the camera-facing side.</td></tr>
          <tr><td>Minotaur</td><td class="v">12×12×10 + horns</td><td>Three quarters of a tile. A 6×4 muzzle sticks out 1 voxel with a gold nose ring, and the horns are 5-voxel L-shapes.</td></tr>
          <tr><td>Exit</td><td class="v">12×12 glow + trim</td><td>A glowing inset inside a 1-voxel gold ring, behind a gap in the boundary wall that opens onto a lit path.</td></tr>
          <tr><td>Entrance</td><td class="v">14 high, 4×4 jambs</td><td>A tunnel mouth in the back wall: tall jambs, a 3-voxel lintel, and a dark floor running out of frame.</td></tr>
          <tr><td>Lantern</td><td class="v">6×6 base, 6×6×6 head</td><td>A 2×2 iron post and a head with an iron frame on its edges. The 4×4 cyan core is the glow. About 20 voxels tall.</td></tr>
          <tr><td>Brazier</td><td class="v">8×8 bowl</td><td>Fire biome lantern: a stone bowl with flames of 1-to-5-voxel columns.</td></tr>
          <tr><td>Spike trap</td><td class="v">3×3 spikes, 4 high</td><td>A 12×12 iron plate. Each spike has a 2×2 base and a 1×1 tip.</td></tr>
          <tr><td>Pressure plate</td><td class="v">10×10×1</td><td>Brass with a 1-voxel darker rim.</td></tr>
          <tr><td>Locking gate</td><td class="v">1×2 bars, 6 high</td><td>Six bars on 2-voxel spacing with two rails, standing in place of a wall and level with it.</td></tr>
          <tr><td>Groove + box</td><td class="v">4-wide, 1-deep indent, 12×12×10 crate</td><td>The groove is a shallow channel in the floor, 30% darker than the tile, running unbroken across tile joints. The crate has 3-voxel planks and a dark frame on its edges.</td></tr>
          <tr><td>Blocked tile</td><td class="v">whole tile, up to ~18 high</td><td>Marked <code>#</code> in the map, or any tile walled on all four sides. Blocked tiles that touch merge into one mass, and on the board edge the boundary wall opens into the biome. Scenery is lowest at its walkable edge and rises toward the middle, so it never covers playable tiles.</td></tr>
          <tr><td>Blocker: Catacomb</td><td class="v">3×3×3 rubble chunks</td><td>A collapse of fallen wall blocks and dark stone, with a broken column on single tiles.</td></tr>
          <tr><td>Blocker: Overgrown</td><td class="v">bush mass + trees, canopy r 7</td><td>Bushes rising from 3 high at the edge, with one tree per tile.</td></tr>
          <tr><td>Blocker: Forge</td><td class="v">lava 8 below floor</td><td>A pit: broken floor tiles at the lip, basalt stepping down, and glowing lava level with the lava outside the board.</td></tr>
          <tr><td>Blocker: Frostbound</td><td class="v">snowbank + ice spires</td><td>A snow mound rising toward the middle, with a cluster of ice spires per tile.</td></tr>
          <tr><td>Teleporter</td><td class="v">r 6.5 disk</td><td>A raised dark disk with a glowing violet ring and core.</td></tr>
          <tr><td>Crumbling floor</td><td class="v">tile, holes 2–4 deep</td><td>Darkened tile with a recessed crack line, holes knocked out and loose pebbles.</td></tr>
          <tr><td>Medusa wall</td><td class="v">2 thick × 10 high</td><td>Green stone, taller than normal walls, with a 10×8 face relief sticking out 1 voxel. Eyes glow.</td></tr>
        </tbody>
      </table>
    </div>
  </section>
</div>
`;

const T = 16;            // voxels per tile
const M = 26;            // margin around the board, in voxels
const FY = 12;           // walking surface height (top floor voxel is FY-1)
const WALL_H = 6, OUTER_H = 8;

// ---------- helpers ----------
function hash(a, b, c, s = 0) {
  let h = Math.imul(a | 0, 374761393) ^ Math.imul(b | 0, 668265263) ^ Math.imul(c | 0, 1440662683) ^ Math.imul((s | 0) + 1, 2246822519);
  h = Math.imul(h ^ (h >>> 13), 1274126177); h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}
function vnoise(x, z, scale, seed) {
  const fx = x / scale, fz = z / scale, x0 = Math.floor(fx), z0 = Math.floor(fz);
  const tx = fx - x0, tz = fz - z0, sx = tx * tx * (3 - 2 * tx), sz = tz * tz * (3 - 2 * tz);
  const a = hash(x0, 7, z0, seed), b = hash(x0 + 1, 7, z0, seed), c = hash(x0, 7, z0 + 1, seed), d = hash(x0 + 1, 7, z0 + 1, seed);
  const top = a + (b - a) * sx, bot = c + (d - c) * sx;
  return top + (bot - top) * sz;
}
function fbm(x, z, scale, seed) { return vnoise(x, z, scale, seed) * 0.65 + vnoise(x, z, scale / 2.3, seed + 11) * 0.35; }
const clamp255 = v => v < 0 ? 0 : v > 255 ? 255 : Math.round(v);
function shade(hex, f) { return (clamp255(((hex >> 16) & 255) * f) << 16) | (clamp255(((hex >> 8) & 255) * f) << 8) | clamp255((hex & 255) * f); }
function jit(hex, amt, h) { return shade(hex, 1 + (h - 0.5) * 2 * amt); }
function mix(a, b, t) {
  const ar = (a >> 16) & 255, ag = (a >> 8) & 255, ab = a & 255, br = (b >> 16) & 255, bg = (b >> 8) & 255, bb = b & 255;
  return (clamp255(ar + (br - ar) * t) << 16) | (clamp255(ag + (bg - ag) * t) << 8) | clamp255(ab + (bb - ab) * t);
}

class Volume {
  constructor(X, Y, Z) { this.X = X; this.Y = Y; this.Z = Z; this.c = new Int32Array(X * Y * Z).fill(-1); this.e = new Uint8Array(X * Y * Z); }
  in(x, y, z) { return x >= 0 && y >= 0 && z >= 0 && x < this.X && y < this.Y && z < this.Z; }
  idx(x, y, z) { return (y * this.Z + z) * this.X + x; }
  set(x, y, z, col, em = 0) { if (!this.in(x, y, z)) return; const i = this.idx(x, y, z); this.c[i] = col; this.e[i] = em; }
  clear(x, y, z) { if (this.in(x, y, z)) this.c[this.idx(x, y, z)] = -1; }
  solid(x, y, z) { return this.in(x, y, z) && this.c[this.idx(x, y, z)] >= 0; }
  get(x, y, z) { return this.in(x, y, z) ? this.c[this.idx(x, y, z)] : -1; }
  box(x0, y0, z0, w, h, d, col, em = 0) {
    for (let y = y0; y < y0 + h; y++) for (let z = z0; z < z0 + d; z++) for (let x = x0; x < x0 + w; x++)
      this.set(x, y, z, typeof col === 'function' ? col(x, y, z) : col, em);
  }
  clearBox(x0, y0, z0, w, h, d) { for (let y = y0; y < y0 + h; y++) for (let z = z0; z < z0 + d; z++) for (let x = x0; x < x0 + w; x++) this.clear(x, y, z); }
  top(x, z) { for (let y = this.Y - 1; y >= 0; y--) if (this.solid(x, y, z)) return y; return -1; }
}

// ---------- mesher: culled faces + per-vertex AO ----------
const FACE_DEFS = [];
for (let a = 0; a < 3; a++) for (const s of [1, -1]) {
  const u = (a + 1) % 3, v = (a + 2) % 3, n = [0, 0, 0]; n[a] = s;
  const ks = s > 0 ? [[0, 0], [1, 0], [1, 1], [0, 1]] : [[0, 0], [0, 1], [1, 1], [1, 0]];
  const corners = [], ao = [];
  for (const [ku, kv] of ks) {
    const p = [0, 0, 0]; p[a] = s > 0 ? 1 : 0; p[u] = ku; p[v] = kv; corners.push(p);
    const su = ku ? 1 : -1, sv = kv ? 1 : -1;
    const s1 = [...n]; s1[u] += su; const s2 = [...n]; s2[v] += sv; const cc = [...n]; cc[u] += su; cc[v] += sv;
    ao.push([s1, s2, cc]);
  }
  FACE_DEFS.push({ n, corners, ao });
}
const AOF = [0.42, 0.62, 0.82, 1.0];
const linCache = new Map();
const tmpColor = new THREE.Color();
function lin(hex) { let c = linCache.get(hex); if (!c) { tmpColor.setHex(hex); c = [tmpColor.r, tmpColor.g, tmpColor.b]; linCache.set(hex, c); } return c; }

function meshVolume(vol, useAO) {
  const out = [{ p: [], c: [], n: [], i: [] }, { p: [], c: [], n: [], i: [] }];
  const { X, Y, Z, c: C, e: E } = vol;
  let faces = 0, voxels = 0;
  for (let y = 0; y < Y; y++) for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
    const i = (y * Z + z) * X + x, col = C[i];
    if (col < 0) continue;
    voxels++;
    const em = E[i], B = em ? out[1] : out[0];
    const L = lin(col), gain = em === 1 ? 2.6 : em === 2 ? 1.05 : 1;
    for (const f of FACE_DEFS) {
      const nx = x + f.n[0], ny = y + f.n[1], nz = z + f.n[2];
      if (ny < 0) continue;
      if (vol.solid(nx, ny, nz)) continue;
      const base = B.p.length / 3, ao = [3, 3, 3, 3];
      for (let k = 0; k < 4; k++) {
        const p = f.corners[k];
        B.p.push(x + p[0], y + p[1], z + p[2]);
        B.n.push(f.n[0], f.n[1], f.n[2]);
        if (useAO && !em) {
          const [s1, s2, cc] = f.ao[k];
          const a1 = vol.solid(x + s1[0], y + s1[1], z + s1[2]) ? 1 : 0;
          const a2 = vol.solid(x + s2[0], y + s2[1], z + s2[2]) ? 1 : 0;
          const a3 = vol.solid(x + cc[0], y + cc[1], z + cc[2]) ? 1 : 0;
          ao[k] = (a1 && a2) ? 0 : 3 - (a1 + a2 + a3);
        }
        const g = gain * AOF[ao[k]];
        B.c.push(L[0] * g, L[1] * g, L[2] * g);
      }
      if (ao[0] + ao[2] < ao[1] + ao[3]) B.i.push(base + 1, base + 2, base + 3, base + 1, base + 3, base);
      else B.i.push(base, base + 1, base + 2, base, base + 2, base + 3);
      faces++;
    }
  }
  const geos = out.map(B => {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(B.p, 3));
    g.setAttribute('normal', new THREE.Float32BufferAttribute(B.n, 3));
    g.setAttribute('color', new THREE.Float32BufferAttribute(B.c, 3));
    g.setIndex(B.p.length / 3 > 65535 ? new THREE.Uint32BufferAttribute(B.i, 1) : new THREE.Uint16BufferAttribute(B.i, 1));
    return g;
  });
  return { lit: geos[0], glow: geos[1], faces, voxels };
}

// ---------- level parsing ----------
function parse(lines) {
  const H = (lines.length - 1) / 2, W = (lines[0].length - 1) / 2;
  const ch = (r, c) => (lines[r] || '')[c] || ' ';
  const cells = [], hE = [], vE = [];
  for (let r = 0; r < H; r++) { cells.push([]); for (let c = 0; c < W; c++) cells[r].push(ch(2 * r + 1, 2 * c + 1)); }
  for (let r = 0; r <= H; r++) { hE.push([]); for (let c = 0; c < W; c++) hE[r].push(ch(2 * r, 2 * c + 1)); }
  for (let r = 0; r < H; r++) { vE.push([]); for (let c = 0; c <= W; c++) vE[r].push(ch(2 * r + 1, 2 * c)); }
  // exit tile = cell next to the 'E' opening
  for (let c = 0; c < W; c++) { if (hE[0][c] === 'E') cells[0][c] = 'X'; if (hE[H][c] === 'E') cells[H - 1][c] = 'X'; }
  for (let r = 0; r < H; r++) { if (vE[r][0] === 'E') cells[r][0] = 'X'; if (vE[r][W] === 'E') cells[r][W - 1] = 'X'; }
  // a tile walled on all four sides can never be entered: treat it as blocked
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++)
    if (cells[r][c] === '.' && isWall(hE[r][c]) && isWall(hE[r + 1][c]) && isWall(vE[r][c]) && isWall(vE[r][c + 1])) cells[r][c] = '#';
  return { W, H, cells, hE, vE };
}

// Blocked tiles: drop walls between two blocked tiles, open the boundary next to them,
// and (unless walls are wanted) drop walls between a blocked tile and a walkable one.
function applyBlockers(g, keepWalls) {
  const { W, H, cells, hE, vE } = g;
  const B = (r, c) => r >= 0 && c >= 0 && r < H && c < W && cells[r][c] === '#';
  const drop = (t) => (t === 'S' || t === 'E') ? t : ' ';
  for (let r = 0; r <= H; r++) for (let c = 0; c < W; c++) {
    const a = B(r - 1, c), b = B(r, c), edge = r === 0 || r === H;
    if ((a && b) || (edge && (a || b)) || (!keepWalls && (a || b))) hE[r][c] = drop(hE[r][c]);
  }
  for (let r = 0; r < H; r++) for (let c = 0; c <= W; c++) {
    const a = B(r, c - 1), b = B(r, c), edge = c === 0 || c === W;
    if ((a && b) || (edge && (a || b)) || (!keepWalls && (a || b))) vE[r][c] = drop(vE[r][c]);
  }
  g.blocked = B;
}
const isWall = t => t === '-' || t === '|' || t === 'm';

// ---------- biomes ----------
const STONE_WALL = { wall: 0xd6cbad, cap: 0xebe3cb, post: 0xc4b99b };
const BIOMES = {
  dungeon: {
    name: 'Catacomb', ...STONE_WALL,
    floorA: 0xa39b8b, floorB: 0x857e71, grout: 0x3e3a35, under: 0x5a554d, plinth: 0x46423c,
    bg: 0x0d0d10, vignette: 'rgba(6,6,9,0.9)',
    sun: { color: 0xfff0d8, intensity: 1.7, dir: [-0.55, 1.35, -0.25] }, hemi: [0xc3cbdb, 0x2a2622, 1.25],
    lamp: 'lantern',
    terrain(ctx) {
      const { vol, X, Z, seed } = ctx;
      for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
        if (ctx.inPlinth(x, z)) continue;
        const sx = Math.floor((x + (Math.floor(z / 8) % 2) * 4) / 8), sz = Math.floor(z / 8), hs = hash(sx, 3, sz, seed);
        const top = FY - 5 + (hs > 0.72 ? 1 : 0) - (hs < 0.08 ? 1 : 0);
        const edge = ((x + (Math.floor(z / 8) % 2) * 4) % 8 === 0) || z % 8 === 0;
        for (let y = 0; y <= top; y++) vol.set(x, y, z, edge && y === top ? 0x1f1f23 : jit(jit(0x36373d, 0.14, hs), 0.05, hash(x, y, z, seed)));
        if (hash(x, 9, z, seed) > 0.993) vol.box(x, top + 1, z, 2, 1 + (hash(x, 1, z) > 0.6 ? 1 : 0), 2, jit(0x6a665e, 0.1, hash(x, 2, z)));
      }
      // broken pillars around the board
      for (const [px, pz, maxH] of ctx.ring(34, 15)) {
        const h = Math.round(4 + hash(px, 5, pz, seed) * maxH);
        const top = vol.top(px + 3, pz + 3);
        for (let y = top + 1; y <= top + h; y++) for (let z = pz; z < pz + 6; z++) for (let x = px; x < px + 6; x++) {
          const crack = y > top + h - 3 && hash(x, y, z, seed) < (y - (top + h - 3)) * 0.33;
          if (crack) continue;
          const course = Math.floor(y / 3);
          vol.set(x, y, z, jit(jit(0x6d685f, 0.1, hash(course, Math.floor((x + z + course) / 3), px, seed)), 0.04, hash(x, y, z)));
        }
      }
    },
    spill(ctx, x, z, d) {
      const n = vnoise(x, z, 3, ctx.seed + 4);
      if (n > 0.62 + d * 0.05 && hash(x, 0, z, ctx.seed) > 0.45) return jit(0x5d5952, 0.15, hash(x, 4, z));
      return -1;
    },
    // collapsed masonry: 3×3 chunks of fallen wall blocks and dark stone
    blocker(ctx, x, z, d, dOut) {
      const { vol, seed } = ctx;
      const bx = Math.floor(x / 3), bz = Math.floor(z / 3);
      const dc = Math.min(ctx.distAt(bx * 3 + 1, bz * 3 + 1) || d, dOut * 1.2 + 2);
      let top = FY - 1 + Math.round(Math.min(dc, 9) * 0.95 + hash(bx, 1, bz, seed) * 3 - 1);
      if (dc < 2) top = FY - 1 + (hash(bx, 2, bz, seed) > 0.55 ? 1 : 0);
      for (let y = 0; y <= top; y++) {
        if (y < FY - 1) { vol.set(x, y, z, ctx.B.plinth); continue; }
        const h = hash(bx, Math.floor(y / 3), bz, seed + 3);
        const base = h < 0.35 ? ctx.B.wall : h < 0.55 ? ctx.B.post : h < 0.8 ? 0x5d5952 : 0x45413b;
        vol.set(x, y, z, jit(base, 0.05, hash(x, y, z)));
      }
    },
    blockerProps(ctx, tiles) {
      const { vol, seed } = ctx;
      for (const t of tiles) {
        if (!t.alone && hash(t.r, t.c, 5, seed) > 0.4) continue;
        const px = t.x + 5, pz = t.z + 5, g = vol.top(px + 3, pz + 3), h = 9 + Math.round(hash(t.r, t.c, 6, seed) * 5);
        for (let y = g + 1; y <= g + h; y++) for (let z = pz; z < pz + 6; z++) for (let x = px; x < px + 6; x++) {
          if (y > g + h - 3 && hash(x, y, z, seed) < (y - (g + h - 3)) * 0.33) continue;
          const course = Math.floor(y / 3);
          vol.set(x, y, z, jit(jit(0x8a8478, 0.1, hash(course, Math.floor((x + z + course) / 3), px, seed)), 0.04, hash(x, y, z)));
        }
      }
    },
  },
  forest: {
    name: 'Overgrown', ...STONE_WALL,
    floorA: 0x76855b, floorB: 0x5f6d49, grout: 0x2b3522, under: 0x4a4a3a, plinth: 0x47473a,
    bg: 0x0b140d, vignette: 'rgba(5,12,6,0.92)',
    sun: { color: 0xfff3d2, intensity: 1.55, dir: [-0.5, 1.4, -0.3] }, hemi: [0xd2ecc8, 0x1f2c18, 1.2],
    lamp: 'lantern',
    terrain(ctx) {
      const { vol, X, Z, seed } = ctx;
      const greens = [0x3e6a2c, 0x4d7c33, 0x2f5624, 0x5a8a3a];
      for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
        if (ctx.inPlinth(x, z)) continue;
        const d = ctx.distPlinth(x, z), south = z > ctx.pz1;
        const g = FY - 3 + Math.round(vnoise(x, z, 9, seed) * 2);
        for (let y = 0; y < g; y++) vol.set(x, y, z, jit(0x4b3826, 0.1, hash(x, y, z)));
        vol.set(x, g, z, jit(greens[Math.floor(hash(x, 1, z, seed) * 4)], 0.06, hash(x, 2, z)));
        // bushes: blobby voxel hills; denser away from the board, low on the camera side
        const n = fbm(x, z, 8, seed + 5) + Math.min(d, 12) * 0.012;
        if (n > 0.58) {
          let h = Math.round((n - 0.58) * 34); if (south) h = Math.min(h, 4); else if (d < 3) h = Math.min(h, 3);
          for (let y = g + 1; y <= g + h; y++) {
            const topv = y === g + h;
            vol.set(x, y, z, jit(topv ? 0x6aa043 : greens[Math.floor(hash(x, y, z, seed) * 3)], 0.1, hash(x, y, z, 2)));
          }
        } else if (hash(x, 3, z, seed) > 0.985) {
          vol.set(x, g + 1, z, [0xe8d44a, 0xd94b6a, 0xb98be0, 0xf2efe6][Math.floor(hash(x, 4, z) * 4)]);
        }
      }
      // trees on the far side
      for (const [tx, tz] of ctx.treeSpots) {
        const g = vol.top(tx, tz);
        vol.box(tx - 1, g + 1, tz - 1, 4, 14, 4, (x, y, z) => jit(0x5b3d24, 0.12, hash(x, y, z)));
        const cy = g + 18, R = 9;
        for (let y = cy - R; y <= cy + R; y++) for (let z = tz - R; z <= tz + R; z++) for (let x = tx - R; x <= tx + R; x++) {
          const dx = x - tx, dy = (y - cy) * 1.25, dz = z - tz, r = Math.sqrt(dx * dx + dy * dy + dz * dz);
          if (r > R - hash(x, y, z, seed) * 2.2) continue;
          const lightness = 0.75 + (y - (cy - R)) / (2 * R) * 0.45;
          vol.set(x, y, z, jit(shade(0x3f7a2e, lightness), 0.1, hash(x, y, z, 9)));
        }
      }
      // mushrooms
      for (let k = 0; k < 7; k++) {
        const mx = Math.floor(hash(k, 1, 2, seed) * X), mz = Math.floor(hash(k, 3, 4, seed) * Z);
        if (ctx.distPlinth(mx, mz) < 3 || ctx.inPlinth(mx, mz)) continue;
        const g = vol.top(mx, mz);
        vol.box(mx, g + 1, mz, 2, 3, 2, 0xeee6d6);
        vol.box(mx - 1, g + 4, mz - 1, 4, 2, 4, (x, y, z) => (y === g + 5 && (x + z) % 3 === 0) ? 0xfaf5ea : 0xc8362f);
      }
    },
    wallTint(ctx, x, y, z, top, col) {
      const n = vnoise(x + y * 0.5, z, 4, ctx.seed + 8);
      if (top && n > 0.57) return jit(0x5f8f3a, 0.12, hash(x, y, z));
      if (y === FY && n > 0.62) return jit(0x557f34, 0.12, hash(x, y, z));
      return col;
    },
    spill(ctx, x, z, d) {
      const n = vnoise(x, z, 4, ctx.seed + 4);
      if (n > 0.5 + d * 0.045) return jit([0x4d7c33, 0x5c8c3a, 0x3e6a2c][Math.floor(hash(x, 1, z) * 3)], 0.08, hash(x, 2, z));
      return -1;
    },
    // a mass of bushes rising away from the playable edge, one tree per tile
    blocker(ctx, x, z, d, dOut) {
      const { vol, seed } = ctx;
      const g = FY - 3 + Math.round(vnoise(x, z, 9, seed) * 2);
      for (let y = 0; y < g; y++) vol.set(x, y, z, jit(0x4b3826, 0.1, hash(x, y, z)));
      vol.set(x, g, z, jit(0x3e6a2c, 0.06, hash(x, 2, z)));
      const e = Math.min(d, dOut + 4);
      const top = FY - 1 + Math.round(2 + Math.min(e, 10) * 0.55 + fbm(x, z, 6, seed + 5) * 4 - (e < 1.5 ? 2 : 0));
      const greens = [0x3e6a2c, 0x4d7c33, 0x2f5624];
      for (let y = g + 1; y <= top; y++)
        vol.set(x, y, z, jit(y === top ? 0x6aa043 : greens[Math.floor(hash(x, y, z, seed) * 3)], 0.1, hash(x, y, z, 2)));
      if (e < 3 && hash(x, 3, z, seed) > 0.96) vol.set(x, top + 1, z, [0xe8d44a, 0xd94b6a, 0xf2efe6][Math.floor(hash(x, 4, z) * 3)]);
    },
    blockerProps(ctx, tiles) {
      for (const t of tiles) {
        const jx = Math.round((hash(t.r, t.c, 1, ctx.seed) - 0.5) * 4), jz = Math.round((hash(t.r, t.c, 2, ctx.seed) - 0.5) * 4);
        canopyTree(ctx, t.x + 8 + jx, t.z + 8 + jz, 4, 7);
      }
    },
  },
  fire: {
    name: 'Forge', ...STONE_WALL,
    floorA: 0x6e5545, floorB: 0x574236, grout: 0x241713, under: 0x3a2b24, plinth: 0x2c2523,
    bg: 0x140805, vignette: 'rgba(16,5,2,0.88)',
    sun: { color: 0xffe2c4, intensity: 1.45, dir: [-0.45, 1.3, -0.35] }, hemi: [0xf2d6c4, 0x3a1a10, 1.1],
    lamp: 'brazier',
    terrain(ctx) {
      const { vol, X, Z, seed } = ctx;
      const lavaY = FY - 8;
      for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
        if (ctx.inPlinth(x, z)) continue;
        const d = ctx.distPlinth(x, z), south = z > ctx.pz1;
        const ln = fbm(x * 1.3, z, 10, seed + 2);
        const lavaCol = ln > 0.72 ? 0xffd25a : ln > 0.55 ? 0xff9a24 : ln > 0.4 ? 0xff6a14 : 0xd8400e;
        vol.set(x, lavaY - 1, z, 0x5a1a08);
        vol.set(x, lavaY, z, jit(lavaCol, 0.06, hash(x, 1, z)), ln > 0.74 ? 1 : 2);
        // basalt islands hugging the board edge
        const n = fbm(x, z, 9, seed) + Math.max(0, 6 - d) * 0.06;
        if (n > 0.56) {
          let h = Math.round((n - 0.56) * 30); h = Math.min(h, south ? 5 : 12);
          for (let y = lavaY; y <= lavaY + h; y++) {
            const topv = y === lavaY + h;
            const slab = hash(Math.floor(x / 5), Math.floor(y / 4), Math.floor(z / 5), seed);
            let col = jit(jit(0x3b3331, 0.18, slab), 0.05, hash(x, y, z));
            let em = 0;
            if (topv && hash(x, y, z, 5) < 0.035) { col = 0xff7a2a; em = 1; }
            else if (!topv && y === lavaY + 1 && hash(x, y, z, 6) < 0.25) { col = 0xb8380e; em = 2; }
            vol.set(x, y, z, col, em);
          }
        }
      }
    },
    plinthTint(ctx, x, y, z, col) { return (y % 3 === 0 && hash(x, y, z) < 0.12) ? 0x8a2a0c : col; },
    wallTint(ctx, x, y, z, top, col) { return (y === FY && hash(x, y, z, 3) < 0.25) ? shade(col, 0.72) : col; },
    spill(ctx, x, z, d) {
      const n = vnoise(x, z, 3, ctx.seed + 4);
      if (n > 0.6 + d * 0.05) return hash(x, 6, z) < 0.12 ? [0xff7a2a, 1] : jit(0x3b3331, 0.15, hash(x, 4, z));
      return -1;
    },
    // a lava pit: broken floor at the lip, basalt stepping down, lava level with the lava outside
    blocker(ctx, x, z, d, dOut) {
      const { vol, seed, B } = ctx, lavaY = FY - 8;
      const basalt = (y) => jit(jit(0x3b3331, 0.18, hash(Math.floor(x / 4), Math.floor(y / 3), Math.floor(z / 4), seed)), 0.05, hash(x, y, z));
      let top, kind;
      const n = vnoise(x, z, 3, seed + 7);
      if (d < 1.5) { top = n < 0.35 ? FY - 3 : FY - 1; kind = 'lip'; }
      else if (d < 4.5) { top = FY - 2 - Math.round((d - 1.5) * 1.8 + n * 2); kind = 'rock'; }
      else if (fbm(x, z, 7, seed + 1) > 0.68) { top = lavaY + 1 + Math.round(hash(x >> 2, 1, z >> 2, seed) * 2); kind = 'rock'; }
      else { top = lavaY; kind = 'lava'; }
      for (let y = 0; y <= top; y++) vol.set(x, y, z, basalt(y));
      if (kind === 'lip') vol.set(x, top, z, jit(shade(B.floorA, 0.85), 0.06, hash(x, 3, z)));
      else if (kind === 'lava') { const [col, em] = lavaVoxel(x, z, seed); vol.set(x, top, z, col, em); }
      else if (hash(x, top, z, 11) < 0.05) vol.set(x, top, z, 0xff7a2a, 1);
    },
    blockerProps(ctx, tiles) {
      for (const t of tiles) ctx.lights.push({ x: t.x + 8, y: FY - 2, z: t.z + 8, color: 0xff7a2a, intensity: 14, dist: 45 });
    },
  },
  ice: {
    name: 'Frostbound', ...STONE_WALL,
    floorA: 0x9eacbc, floorB: 0x8796aa, grout: 0x46526a, under: 0x5d6a80, plinth: 0x56627a,
    bg: 0x0b1220, vignette: 'rgba(6,10,22,0.9)',
    sun: { color: 0xf3f7ff, intensity: 1.55, dir: [-0.5, 1.3, -0.3] }, hemi: [0xdae8ff, 0x5d6b86, 1.2],
    lamp: 'lantern',
    terrain(ctx) {
      const { vol, X, Z, seed } = ctx;
      for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
        if (ctx.inPlinth(x, z)) continue;
        const pool = fbm(x, z, 13, seed + 9) < 0.33;
        const g = pool ? FY - 5 : FY - 3 + Math.round(fbm(x, z, 10, seed) * 3);
        for (let y = 0; y < g; y++) vol.set(x, y, z, 0x8a98ae);
        const sn = vnoise(x, z, 5, seed + 1);
        const col = pool ? ((x * 2 + z) % 11 === 0 ? 0xd8f1fb : jit(0x8fc6e0, 0.04, hash(x, 1, z)))
          : jit(sn > 0.6 ? 0xf2f6fc : sn > 0.35 ? 0xe2eaf5 : 0xcfdbea, 0.03, hash(x, 2, z));
        vol.set(x, g, z, col);
      }
      for (const [cx, cz, maxH] of ctx.ring(30, 13)) {
        const h = Math.round(6 + hash(cx, 1, cz, seed) * maxH * 1.3), g = vol.top(cx + 2, cz + 2);
        for (let y = 1; y <= h; y++) {
          const w = Math.max(1, 5 - Math.floor((y / h) * 5));
          const off = Math.floor((5 - w) / 2);
          for (let z = cz + off; z < cz + off + w; z++) for (let x = cx + off; x < cx + off + w; x++) {
            const edge = x === cx + off || z === cz + off + w - 1;
            vol.set(x, g + y, z, jit(edge ? 0xe3f7ff : 0x9fdcf5, 0.05, hash(x, y, z)), y > h - 2 ? 2 : 0);
          }
        }
      }
    },
    wallTint(ctx, x, y, z, top, col) {
      if (top) return jit(0xf4f8fe, 0.03, hash(x, y, z));
      if (y === FY + WALL_H - 2 && hash(x, y, z, 4) < 0.3) return 0xe9f1fb;
      return col;
    },
    spill(ctx, x, z, d) {
      const n = vnoise(x, z, 4, ctx.seed + 4);
      if (n > 0.48 + d * 0.04) return jit(0xeef4fb, 0.03, hash(x, 2, z));
      return -1;
    },
    // a snowbank rising toward the middle, with ice spires per tile
    blocker(ctx, x, z, d, dOut) {
      const { vol, seed } = ctx;
      const e = Math.min(d, dOut * 0.9 + 2);
      // lumpy drifts: chunked into 2×2 columns so the bank reads as packed snow, not contour rings
      const cx = x >> 1, cz = z >> 1;
      const lump = fbm(cx * 2, cz * 2, 7, seed + 3) * 5 + hash(cx, 5, cz, seed) * 1.5;
      let top = FY - 1 + Math.round(Math.min(e, 7) * 0.7 + lump - 1.5);
      if (e < 1.2) top = FY - 1;
      top = Math.max(FY - 1, top);
      const rock = fbm(x, z, 5, seed + 21) > 0.7 && e > 3;
      for (let y = 0; y <= top; y++) {
        const fromTop = top - y;
        let col = y < FY - 2 ? 0x8a98ae : fromTop === 0 ? jit(0xf4f8fe, 0.02, hash(x, y, z)) : fromTop < 2 ? jit(0xe3ebf6, 0.03, hash(x, y, z)) : jit(0xcdd9ea, 0.04, hash(x, y, z));
        if (rock && fromTop > 0 && y >= FY - 1) col = jit(0x5e6676, 0.1, hash(x >> 1, y, z >> 1));
        vol.set(x, y, z, col);
      }
    },
    blockerProps(ctx, tiles) {
      const { vol, seed } = ctx;
      for (const t of tiles) {
        const spots = [[7, 7, 1], [11, 4, 0.7], [4, 10, 0.65], [11, 11, 0.8]];
        let placed = 0;
        for (const [ox, oz, s] of spots) {
          if (placed && hash(t.r * 7 + ox, t.c, oz, seed) < 0.45) continue;
          const w0 = s > 0.75 ? 6 : 4, cx = t.x + ox - (w0 >> 1), cz = t.z + oz - (w0 >> 1);
          if (ctx.distAt(cx + (w0 >> 1), cz + (w0 >> 1)) < 4) continue;
          iceSpire(vol, cx, cz, Math.round((10 + hash(t.r, t.c, ox, seed) * 6) * s), vol.top(cx + (w0 >> 1), cz + (w0 >> 1)), w0);
          placed++;
        }
      }
    },
  },
};

// ---------- levels ----------
const LEVELS = [
  { biome: 'dungeon', seed: 11, title: 'Catacomb', tag: '6×6 · rubble collapse, walled-in tile, spikes, gate, Medusa', map: [
    '+-+-+S+-+-+-+',
    '|. . T|. . .|',
    '+-+ + + +-+ +',
    '|. .|. .|.|M|',
    '+ + +-+-+-+ +',
    '|.|^ . .|. .|',
    '+ +-+-+ + +-+',
    '|. . p|. .|.E',
    '+-+ + +g+ + +',
    '|. .|. .|^ .|',
    '+ +-+ +m+-+ +',
    '|# # . . . .|',
    '+-+-+-+-+-+-+'] },
  { biome: 'forest', seed: 23, title: 'Overgrown', tag: '7×7 · corner forest, walled-in tree, crumbling floor, teleporters', map: [
    '+-+S+-+-+-+-+-+',
    '|. T .|. . . M|',
    '+ +-+ + +-+-+ +',
    '|.|o .|. .|. .|',
    '+ + +-+-+ + + +',
    '|. .|c c .|.|.|',
    '+-+ + +-+-+ + +',
    '|. . .|.|. .|.|',
    '+ +-+-+-+ +-+ +',
    '|.|. . .|. . .|',
    '+ + +-+-+-+ + +',
    '|# #|. o .|c .|',
    '+ +-+ + + + +-+',
    '|# # .|. . . .E',
    '+-+-+-+-+-+-+-+'] },
  { biome: 'fire', seed: 37, title: 'Forge', tag: '6×6 · lava pool cutting in, groove box, braziers', map: [
    '+S+-+-+-+-+-+',
    '|T . .|. . M|',
    '+ +-+ + +-+ +',
    '|. .|. . .|.|',
    '+-+ + +-+ + +',
    '|= b = = =|.|',
    '+ + +-+ + + +',
    '|.|. .|. . .|',
    '+ +-+ + +-+ +',
    '|# . .|. .|.E',
    '+ + + + +-+ +',
    '|# #|. . . .|',
    '+-+-+-+-+-+-+'] },
  { biome: 'ice', seed: 41, title: 'Frostbound', tag: '8×6 · snowbank, ice run, teleporters', map: [
    '+-+-+-+S+-+-+-+-+',
    '|. . . T .|. . M|',
    '+ +-+-+ + + +-+ +',
    '|.|i i i i|. .|.|',
    '+ + + + + +-+ + +',
    '|. .|o . i i i .|',
    '+-+ + +-+-+ + +-+',
    '|. . .|. .|i|. .|',
    '+ +-+ + + + + + +',
    '|.|. . .|o i|.|.E',
    '+ + +-+ + +-+ + +',
    '|. . .|. # # # #|',
    '+-+-+-+-+-+-+-+-+'] },
];

// ---------- the generator ----------
function buildLevel(def, opts) {
  const g = parse(def.map), { W, H } = g, B = BIOMES[def.biome];
  applyBlockers(g, opts.wallBlockers);
  const X = W * T + 2 * M, Z = H * T + 2 * M, Y = 72;
  const vol = new Volume(X, Y, Z);
  const tx = c => M + c * T, tz = r => M + r * T;
  const px0 = M - 4, px1 = M + W * T + 4, pz0 = M - 4, pz1 = M + H * T + 4;
  const ctx = {
    vol, g, B, W, H, X, Z, seed: def.seed, opts, lights: [], tx, tz, px0, px1, pz0, pz1,
    inPlinth: (x, z) => x >= px0 && x < px1 && z >= pz0 && z < pz1,
    distPlinth: (x, z) => Math.max(px0 - x, x - (px1 - 1), pz0 - z, z - (pz1 - 1), 0),
  };
  // spots around the board: [x, z, maxExtraHeight]; lower on the camera (south) side
  ctx.ring = (step, dist) => {
    const pts = [];
    for (let x = px0 + 6; x < px1 - 10; x += step) { pts.push([x + Math.floor(hash(x, 1, 1, def.seed) * 8), pz0 - dist, 14]); pts.push([x + Math.floor(hash(x, 2, 1, def.seed) * 8), pz1 + dist - 6, 1]); }
    for (let z = pz0 + 6; z < pz1 - 10; z += step) { pts.push([px0 - dist, z + Math.floor(hash(1, 3, z, def.seed) * 8), 8]); pts.push([px1 + dist - 6, z + Math.floor(hash(1, 4, z, def.seed) * 8), 8]); }
    return pts.filter(([x, z]) => x > 1 && z > 1 && x < X - 7 && z < Z - 7 && !ctx.nearDoor(x + 3, z + 3, 14));
  };
  ctx.treeSpots = [[Math.round(M + W * T * 0.22), M - 15], [Math.round(M + W * T * 0.78), M - 13], [M - 14, Math.round(M + H * T * 0.55)]];
  ctx.doors = [];
  for (let c = 0; c < W; c++) for (const r of [0, H]) if ('SE'.includes(g.hE[r][c])) ctx.doors.push({ kind: g.hE[r][c], cx: tx(c) + T / 2, cz: tz(r) });
  for (let r = 0; r < H; r++) for (const c of [0, W]) if ('SE'.includes(g.vE[r][c])) ctx.doors.push({ kind: g.vE[r][c], cx: tx(c), cz: tz(r) + T / 2 });
  ctx.nearDoor = (x, z, d) => ctx.doors.some(o => Math.abs(o.cx - x) < d && Math.abs(o.cz - z) < d * 3 && (o.cx === tx(0) || o.cx === tx(W) ? Math.abs(o.cz - z) < d : Math.abs(o.cx - x) < d));

  B.terrain(ctx);
  // plinth under the board
  for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) for (let y = 0; y < FY; y++) {
    const course = Math.floor(y / 3), brick = Math.floor((x + z + (course % 2) * 3) / 6);
    let col = jit(jit(B.plinth, 0.1, hash(brick, course, 5, def.seed)), 0.03, hash(x, y, z));
    if (B.plinthTint) col = B.plinthTint(ctx, x, y, z, col);
    vol.set(x, y, z, col);
  }
  buildFloor(ctx);
  buildFeatures(ctx);
  buildBlockers(ctx);
  buildWalls(ctx);
  buildDoors(ctx);
  buildActors(ctx);
  buildSpill(ctx);
  buildLamps(ctx);
  return ctx;
}

function buildFloor(ctx) {
  const { vol, g, B, W, H, tx, tz, seed, opts } = ctx;
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) {
    const light = (r + c) % 2 === 0, tileTint = 1 + (hash(c, r, 1, seed) - 0.5) * 0.08;
    const base = shade(light ? B.floorA : B.floorB, tileTint);
    for (let lz = 0; lz < T; lz++) for (let lx = 0; lx < T; lx++) {
      const x = tx(c) + lx, z = tz(r) + lz;
      const ring = lx === 0 || lx === T - 1 || lz === 0 || lz === T - 1;
      const nw = lx === 0 || lz === 0, se = lx === T - 1 || lz === T - 1;
      for (let y = FY - 6; y < FY - 1; y++) vol.set(x, y, z, B.under);
      const blot = vnoise(x, z, 5, seed + 3) * 0.08 - 0.04;
      let col = jit(shade(base, 1 + blot), 0.035, hash(x, 0, z, seed));
      // grout is always flush with the tile (a sunken groove read as walls at small sizes)
      if (opts.grout === 'bevel') { if (nw && !(lx === T - 1 || lz === T - 1)) col = shade(col, 1.08); else if (se) col = shade(col, 0.9); }
      else if (opts.grout === 'hairline' && nw) col = shade(col, 0.88);
      else if (opts.grout === 'dark' && ring) col = jit(shade(base, 0.8), 0.03, hash(x, 1, z));
      vol.set(x, FY - 1, z, col);
    }
  }
}

function tileOrigin(ctx, r, c) { return [ctx.tx(c), ctx.tz(r)]; }

// Blocked tiles become biome scenery. `d` is the distance (in voxels) to the nearest walkable
// floor voxel, so scenery stays low at the playable edge and rises toward the middle.
// `dOut` is the distance to the plinth's outer edge, where the scenery meets the biome outside.
function buildBlockers(ctx) {
  const { vol, g, W, H, tx, tz, px0, px1, pz0, pz1, B } = ctx;
  if (!B.blocker) return;
  const nx = px1 - px0, nz = pz1 - pz0, INF = 1e9;
  const mask = new Uint8Array(nx * nz), dist = new Float32Array(nx * nz).fill(INF);
  let any = false;
  for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) {
    const c = Math.min(W - 1, Math.max(0, Math.floor((x - tx(0)) / T))), r = Math.min(H - 1, Math.max(0, Math.floor((z - tz(0)) / T)));
    const i = (z - pz0) * nx + (x - px0);
    const inBoard = x >= tx(0) && x < tx(W) && z >= tz(0) && z < tz(H);
    if (g.blocked(r, c)) { mask[i] = 1; any = true; }
    else if (inBoard) dist[i] = 0;
  }
  if (!any) return;
  const S2 = Math.SQRT2;
  const relax = (i, j, w) => { if (dist[j] + w < dist[i]) dist[i] = dist[j] + w; };
  for (let z = 0; z < nz; z++) for (let x = 0; x < nx; x++) {
    const i = z * nx + x;
    if (x > 0) relax(i, i - 1, 1);
    if (z > 0) { relax(i, i - nx, 1); if (x > 0) relax(i, i - nx - 1, S2); if (x < nx - 1) relax(i, i - nx + 1, S2); }
  }
  for (let z = nz - 1; z >= 0; z--) for (let x = nx - 1; x >= 0; x--) {
    const i = z * nx + x;
    if (x < nx - 1) relax(i, i + 1, 1);
    if (z < nz - 1) { relax(i, i + nx, 1); if (x < nx - 1) relax(i, i + nx + 1, S2); if (x > 0) relax(i, i + nx - 1, S2); }
  }
  ctx.distAt = (x, z) => (x >= px0 && x < px1 && z >= pz0 && z < pz1 && mask[(z - pz0) * nx + (x - px0)]) ? dist[(z - pz0) * nx + (x - px0)] : 0;
  for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) {
    const i = (z - pz0) * nx + (x - px0);
    if (!mask[i]) continue;
    for (let y = 0; y < vol.Y; y++) vol.clear(x, y, z);
    const dOut = Math.min(x - px0, px1 - 1 - x, z - pz0, pz1 - 1 - z);
    B.blocker(ctx, x, z, dist[i], dOut);
  }
  const tiles = [];
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) if (g.blocked(r, c)) {
    const n = [[r - 1, c], [r + 1, c], [r, c - 1], [r, c + 1]].filter(([a, b]) => g.blocked(a, b)).length;
    tiles.push({ r, c, x: tx(c), z: tz(r), alone: n === 0 });
  }
  if (B.blockerProps) B.blockerProps(ctx, tiles);
}

function lavaVoxel(x, z, seed) {
  const ln = fbm(x * 1.3, z, 10, seed + 2);
  const col = ln > 0.72 ? 0xffd25a : ln > 0.55 ? 0xff9a24 : ln > 0.4 ? 0xff6a14 : 0xd8400e;
  return [jit(col, 0.06, hash(x, 1, z)), ln > 0.74 ? 1 : 2];
}

function iceSpire(vol, cx, cz, h, g, w0 = 5) {
  for (let y = 1; y <= h; y++) {
    const w = Math.max(1, w0 - Math.floor((y / h) * w0));
    const off = Math.floor((w0 - w) / 2);
    for (let z = cz + off; z < cz + off + w; z++) for (let x = cx + off; x < cx + off + w; x++) {
      const edge = x === cx + off || z === cz + off + w - 1;
      vol.set(x, g + y, z, jit(edge ? 0xbfeaff : 0x6fc0ea, 0.05, hash(x, y, z)), y > h - 2 ? 2 : 0);
    }
  }
}

function canopyTree(ctx, tx0, tz0, trunkH, R) {
  const { vol, seed } = ctx;
  const g = vol.top(tx0 + 1, tz0 + 1);
  vol.box(tx0 - 1, g + 1, tz0 - 1, 3, trunkH, 3, (x, y, z) => jit(0x5b3d24, 0.12, hash(x, y, z)));
  const cy = g + trunkH + 2;
  for (let y = cy - R; y <= cy + R; y++) for (let z = tz0 - R; z <= tz0 + R; z++) for (let x = tx0 - R; x <= tx0 + R; x++) {
    const dx = x - tx0, dy = (y - cy) * 1.45, dz = z - tz0, r = Math.sqrt(dx * dx + dy * dy + dz * dz);
    if (r > R - hash(x, y, z, seed) * 2) continue;
    const lightness = 0.72 + (y - (cy - R)) / (2 * R) * 0.5;
    vol.set(x, y, z, jit(shade(hash(x >> 2, y >> 2, z >> 2, seed) > 0.5 ? 0x3f7a2e : 0x4a8634, lightness), 0.08, hash(x, y, z, 9)));
  }
}

function buildFeatures(ctx) {
  const { vol, g, W, H, seed, opts } = ctx;
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) {
    const k = g.cells[r][c], [x0, z0] = tileOrigin(ctx, r, c), cx = x0 + 7.5, cz = z0 + 7.5;
    const inner = (f) => { for (let lz = 1; lz < T - 1; lz++) for (let lx = 1; lx < T - 1; lx++) f(x0 + lx, z0 + lz, lx, lz); };
    if (k === '^') {
      inner((x, z, lx, lz) => { if (lx >= 2 && lx <= 13 && lz >= 2 && lz <= 13) vol.set(x, FY - 1, z, (lx === 2 || lx === 13 || lz === 2 || lz === 13) ? 0x3a3d42 : jit(0x5b6067, 0.05, hash(x, 0, z))); });
      for (const ox of [3, 7, 11]) for (const oz of [3, 7, 11]) {
        vol.box(x0 + ox, FY, z0 + oz, 2, 2, 2, (x, y, z) => jit(0xa9afb8, 0.06, hash(x, y, z)));
        vol.box(x0 + ox, FY + 2, z0 + oz, 1, 2, 1, (x, y) => y === FY + 3 ? 0xf0f3f6 : 0xc9ced5);
      }
    } else if (k === 'p') {
      for (let lz = 3; lz <= 12; lz++) for (let lx = 3; lx <= 12; lx++) {
        const rim = lx === 3 || lx === 12 || lz === 3 || lz === 12;
        vol.set(x0 + lx, FY, z0 + lz, rim ? 0x86661f : jit(0xcfa53c, 0.05, hash(lx, lz, 7)));
      }
    } else if (k === 'c') {
      inner((x, z, lx, lz) => {
        const crack = (lx === lz && lx > 1 && lx < 12) || (lx + lz === 15 && lx > 6) || (lz === 9 && lx < 6);
        if (crack) { vol.clear(x, FY - 1, z); vol.set(x, FY - 2, z, 0x2a241f); }
        else vol.set(x, FY - 1, z, shade(vol.get(x, FY - 1, z), 0.9));
      });
      for (const [hx, hz, rr] of [[4, 11, 1.8], [11, 4, 1.4], [9, 10, 1]]) {
        for (let lz = 0; lz < T; lz++) for (let lx = 0; lx < T; lx++) {
          const d = Math.hypot(lx - hx, lz - hz);
          if (d <= rr) { const depth = d < rr * 0.5 ? 4 : 2; for (let y = FY - depth; y < FY; y++) vol.clear(x0 + lx, y, z0 + lz); vol.set(x0 + lx, FY - depth - 1, z0 + lz, 0x17130f); }
        }
      }
      for (let p = 0; p < 6; p++) { const px = x0 + 2 + Math.floor(hash(p, r, c, seed) * 12), pz = z0 + 2 + Math.floor(hash(p, c, r, seed) * 12); if (vol.solid(px, FY - 1, pz)) vol.set(px, FY, pz, jit(0x6f675c, 0.15, hash(p, 1, 2))); }
    } else if (k === 'o') {
      inner((x, z, lx, lz) => {
        const d = Math.hypot(lx - 7.5, lz - 7.5);
        if (d < 7) {
          let col = jit(0x37314a, 0.06, hash(x, 1, z)), em = 0;
          if (d >= 4.6 && d < 6.2) { col = 0xb25cff; em = 1; }
          else if (d < 1.6) { col = 0xf0d9ff; em = 1; }
          else if (d < 4.6 && Math.floor((Math.atan2(lz - 7.5, lx - 7.5) + Math.PI) / (Math.PI / 3) + d * 0.6) % 2 === 0) col = 0x4c4268;
          vol.set(x, FY, z, col, em);
        }
      });
      ctx.lights.push({ x: cx + 0.5, y: FY + 3, z: cz + 0.5, color: 0xb25cff, intensity: 10, dist: 40 });
    } else if (k === 'i') {
      inner((x, z, lx, lz) => {
        const streak = (lx * 2 + lz * 3 + Math.floor(hash(c, r, 3) * 9)) % 13 === 0;
        vol.set(x, FY - 1, z, streak ? 0xf4fcff : jit(0xbfe4f2, 0.035, hash(x, 3, z)));
        vol.set(x, FY - 2, z, 0x86bfd8);
      });
      if (opts.grout === 'none') for (let lz = 0; lz < T; lz++) for (let lx = 0; lx < T; lx++) if (lx === 0 || lz === 0 || lx === T - 1 || lz === T - 1) vol.set(x0 + lx, FY - 1, z0 + lz, 0xa9d5e8);
    } else if (k === '=' || k === 'b') {
      const isG = (rr, cc) => rr >= 0 && cc >= 0 && rr < H && cc < W && '=b'.includes(g.cells[rr][cc]);
      const horiz = isG(r, c - 1) || isG(r, c + 1);
      // a shallow indent: 4 wide, 1 deep, a darker shade of the floor, unbroken across tile joints
      const ends = [isG(r, c - 1) || isG(r - 1, c), isG(r, c + 1) || isG(r + 1, c)];
      const a0 = ends[0] ? 0 : 3, a1 = ends[1] ? T : T - 3;
      for (let a = a0; a < a1; a++) for (let b = 6; b <= 9; b++) {
        const x = x0 + (horiz ? a : b), z = z0 + (horiz ? b : a);
        const floorCol = vol.get(x, FY - 1, z);
        vol.clear(x, FY - 1, z);
        vol.set(x, FY - 2, z, jit(shade(floorCol < 0 ? ctx.B.floorB : floorCol, 0.7), 0.04, hash(x, 6, z)));
      }
      if (k === 'b') {
        const bx = x0 + 2, bz = z0 + 2, bh = 10;
        vol.box(bx, FY, bz, 12, bh, 12, (x, y, z) => {
          const ex = x === bx || x === bx + 11, ey = y === FY || y === FY + bh - 1, ez = z === bz || z === bz + 11;
          if ((ex && ey) || (ex && ez) || (ey && ez)) return 0x7a4314;
          if (y === FY + bh - 1) return jit(0xe39a44, 0.05, hash(x, y, z));
          return (y - FY) % 3 === 2 ? 0xb4641c : jit(0xd9842d, 0.05, hash(Math.floor(x / 4), y, z));
        });
      }
    } else if (k === 'X') {
      inner((x, z, lx, lz) => {
        const rim = lx === 1 || lx === T - 2 || lz === 1 || lz === T - 2;
        if (rim) vol.set(x, FY - 1, z, 0xb98a26);
        else vol.set(x, FY - 1, z, jit(0xffd23f, 0.05, hash(x, 9, z)), 1);
      });
      ctx.lights.push({ x: cx + 0.5, y: FY + 6, z: cz + 0.5, color: 0xffc94a, intensity: 18, dist: 60 });
    }
  }
}

function brickColor(ctx, x, y, z, along, line, h, base) {
  const course = Math.floor((y - FY) / 2), brick = Math.floor((along + (course % 2) * 2) / 4);
  const top = y === FY + h - 1;
  let col = top ? jit(ctx.B.cap, 0.04, hash(x, y, z)) : jit(jit(base, 0.07, hash(brick, course, line, ctx.seed)), 0.025, hash(x, y, z));
  if (ctx.B.wallTint) col = ctx.B.wallTint(ctx, x, y, z, top, col);
  return col;
}

const MEDUSA_FACE = [
  ' ssssssss ',
  'ssFFFFFFss',
  'sFFFFFFFFs',
  'FFEEFFEEFF',
  'FFFFNNFFFF',
  'FFMMMMMMFF',
  ' FFFFFFFF ',
  '  FFFFFF  '];

function buildWalls(ctx) {
  const { vol, g, W, H, tx, tz } = ctx;
  const heightOf = (t, boundary) => t === 'm' ? 10 : boundary ? OUTER_H : WALL_H;
  // horizontal edges
  for (let r = 0; r <= H; r++) for (let c = 0; c < W; c++) {
    const t = g.hE[r][c], L = tz(r), boundary = r === 0 || r === H;
    const zr = r === 0 ? [L - 3, L + 1] : r === H ? [L - 1, L + 3] : [L - 1, L + 1];
    if (isWall(t)) {
      const h = heightOf(t, boundary), base = t === 'm' ? 0x8d9a7c : ctx.B.wall;
      for (let y = FY; y < FY + h; y++) for (let z = zr[0]; z < zr[1]; z++) for (let x = tx(c) + 1; x < tx(c) + T - 1; x++)
        vol.set(x, y, z, brickColor(ctx, x, y, z, x - tx(c), L, h, base));
      if (t === 'm') medusaFace(ctx, tx(c) + 3, L + 1, 'z');
    } else if (t === 'g') gate(ctx, tx(c), L, 'x');
  }
  for (let r = 0; r < H; r++) for (let c = 0; c <= W; c++) {
    const t = g.vE[r][c], L = tx(c), boundary = c === 0 || c === W;
    const xr = c === 0 ? [L - 3, L + 1] : c === W ? [L - 1, L + 3] : [L - 1, L + 1];
    if (isWall(t)) {
      const h = heightOf(t, boundary), base = t === 'm' ? 0x8d9a7c : ctx.B.wall;
      for (let y = FY; y < FY + h; y++) for (let z = tz(r) + 1; z < tz(r) + T - 1; z++) for (let x = xr[0]; x < xr[1]; x++)
        vol.set(x, y, z, brickColor(ctx, x, y, z, z - tz(r), L + 1000, h, base));
    } else if (t === 'g') gate(ctx, L, tz(r), 'z');
  }
  // posts
  for (let r = 0; r <= H; r++) for (let c = 0; c <= W; c++) {
    const inc = [r < H ? g.vE[r][c] : null, r > 0 ? g.vE[r - 1][c] : null, c < W ? g.hE[r][c] : null, c > 0 ? g.hE[r][c - 1] : null];
    let h = 0;
    for (const t of inc) {
      if (!t || t === ' ' || t === '.') continue;
      const boundary = r === 0 || r === H || c === 0 || c === W;
      h = Math.max(h, t === 'm' ? 10 : boundary ? OUTER_H : WALL_H);
    }
    if (!h) continue;
    const L = tx(c), N = tz(r);
    const xr = c === 0 ? [L - 3, L + 1] : c === W ? [L - 1, L + 3] : [L - 1, L + 1];
    const zr = r === 0 ? [N - 3, N + 1] : r === H ? [N - 1, N + 3] : [N - 1, N + 1];
    for (let y = FY; y < FY + h; y++) for (let z = zr[0]; z < zr[1]; z++) for (let x = xr[0]; x < xr[1]; x++) {
      const top = y === FY + h - 1;
      let col = top ? jit(ctx.B.cap, 0.04, hash(x, y, z)) : jit(jit(ctx.B.wall, 0.07, hash(Math.floor((y - FY) / 2), r * 31 + c, 77, ctx.seed)), 0.025, hash(x, y, z));
      if (ctx.B.wallTint) col = ctx.B.wallTint(ctx, x, y, z, top, col);
      vol.set(x, y, z, col);
    }
  }
}

function gate(ctx, x0, z0, axis) {
  const { vol } = ctx, H8 = WALL_H;
  for (let a = 1; a < T - 1; a++) for (let y = FY; y < FY + H8; y++) for (let b = -1; b < 1; b++) {
    const rail = y === FY + H8 - 1 || y === FY + 3;
    const bar = a % 2 === 0;
    if (!rail && !bar) continue;
    if (rail && b === -1 && y === FY + 3) continue;
    const x = axis === 'x' ? x0 + a : x0 + b, z = axis === 'x' ? z0 + b : z0 + a;
    vol.set(x, y, z, rail ? 0x5d646e : jit(0x454b54, 0.08, hash(x, y, z)));
  }
}

function medusaFace(ctx, x0, z, axis) {
  const { vol } = ctx;
  MEDUSA_FACE.forEach((row, i) => {
    const y = FY + 9 - i;
    [...row].forEach((ch, j) => {
      if (ch === ' ') return;
      const x = x0 + j;
      if (ch === 'E') vol.set(x, y, z, 0x7dff8a, 1);
      else if (ch === 's') vol.set(x, y, z, jit(0x4f8a3c, 0.12, hash(x, y, z)));
      else if (ch === 'N') vol.set(x, y, z, 0x6f7b60);
      else if (ch === 'M') vol.set(x, y, z, 0x3a4234);
      else vol.set(x, y, z, jit(0xa3ae8f, 0.05, hash(x, y, z)));
    });
  });
  // snake hair on top
  for (let j = 0; j < 12; j++) if (hash(j, 1, x0) > 0.35) vol.set(x0 - 1 + j, FY + 10, z - 1 - (j % 2), jit(0x4f8a3c, 0.12, hash(j, 2, 3)));
  ctx.lights.push({ x: x0 + 5, y: FY + 7, z: z + 3, color: 0x7dff8a, intensity: 4, dist: 22 });
}

function buildDoors(ctx) {
  const { vol, g, W, H, tx, tz, X, Z, B } = ctx;
  const doors = [];
  for (let c = 0; c < W; c++) { if ('SE'.includes(g.hE[0][c])) doors.push([g.hE[0][c], 'N', c]); if ('SE'.includes(g.hE[H][c])) doors.push([g.hE[H][c], 'S', c]); }
  for (let r = 0; r < H; r++) { if ('SE'.includes(g.vE[r][0])) doors.push([g.vE[r][0], 'W', r]); if ('SE'.includes(g.vE[r][W])) doors.push([g.vE[r][W], 'E', r]); }
  for (const [kind, side, idx] of doors) {
    // express the corridor in (along, across) space, then map to world
    const horizWall = side === 'N' || side === 'S';
    const span0 = horizWall ? tx(idx) + 1 : tz(idx) + 1, span1 = span0 + T - 2;
    const line = side === 'N' ? tz(0) : side === 'S' ? tz(H) : side === 'W' ? tx(0) : tx(W);
    const dir = side === 'N' || side === 'W' ? -1 : 1;
    const far = dir < 0 ? 0 : (horizWall ? Z : X);
    const put = (along, across, y, col, em) => horizWall ? vol.set(across, y, along, col, em) : vol.set(along, y, across, col, em);
    const clr = (along, across, y) => horizWall ? vol.clear(across, y, along) : vol.clear(along, y, across);
    const len = Math.abs(far - line);
    const tall = kind === 'S' ? 15 : OUTER_H + 1;
    for (let s = 0; s < len; s++) {
      const a = line + (dir > 0 ? s : -1 - s);
      for (let k = span0 - 2; k < span1 + 2; k++) for (let y = FY; y < 72; y++) clr(a, k, y);
      for (let k = span0; k < span1; k++) {
        for (let y = 0; y < FY - 1; y++) put(a, k, y, B.plinth);
        if (kind === 'S') put(a, k, FY - 1, shade(0x1d1a1f, Math.max(0.35, 1 - s / 18)));
        else put(a, k, FY - 1, jit((s + (k - span0)) % 4 === 0 ? 0xc9a24a : 0xa48a58, 0.05, hash(a, k, 3)), 0);
      }
      // side walls of the corridor
      const wallLen = kind === 'S' ? len : 10;
      if (s < wallLen) for (const k of [span0 - 2, span0 - 1, span1, span1 + 1]) {
        for (let y = 0; y < FY + tall - (kind === 'S' ? 0 : 1); y++) {
          const top = y === FY + tall - (kind === 'S' ? 1 : 2);
          put(a, k, y, top ? jit(B.cap, 0.04, hash(a, y, k)) : y < FY ? B.plinth : brickColor(ctx, a, y, k, a, k, 99, kind === 'S' ? B.post : B.wall));
        }
      }
      if (kind === 'S') for (let k = span0 - 2; k < span1 + 2; k++) for (let y = FY + 12; y < FY + 15; y++) put(a, k, y, y === FY + 14 ? jit(B.cap, 0.04, hash(a, y, k)) : jit(B.post, 0.05, hash(a, y, k)));
    }
    if (kind === 'S') {
      // lintel face on the board side and a step down into darkness
      for (let k = span0 - 2; k < span1 + 2; k++) for (let y = FY + 11; y < FY + 15; y++) put(line + (dir > 0 ? 0 : -1), k, y, jit(B.post, 0.05, hash(k, y, 1)));
      for (let k = span0 - 2; k < span1 + 2; k++) put(line + (dir > 0 ? 0 : -1), k, FY + 11, 0x8a8070);
    } else {
      ctx.lights.push({ x: horizWall ? (span0 + span1) / 2 : line + dir * 6, y: FY + 5, z: horizWall ? line + dir * 6 : (span0 + span1) / 2, color: 0xffc94a, intensity: 8, dist: 40 });
    }
  }
}

function buildActors(ctx) {
  const { vol, g, W, H } = ctx;
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) {
    const k = g.cells[r][c], [x0, z0] = tileOrigin(ctx, r, c);
    if (k === 'T') {
      const bx = x0 + 4, bz = z0 + 4;
      vol.box(bx, FY, bz, 8, 8, 8, (x, y, z) => {
        if (y < FY + 2) return 0x2d6db6;
        if (y === FY + 7) return jit(0x86c6ff, 0.03, hash(x, y, z));
        return jit(0x50a8fb, 0.03, hash(x, y, z));
      });
      for (const ex of [bx + 2, bx + 5]) { vol.set(ex, FY + 4, bz + 7, 0x0e1a2a); vol.set(ex, FY + 5, bz + 7, 0x0e1a2a); }
      vol.set(bx + 2, FY + 5, bz + 7, 0xffffff); vol.set(bx + 5, FY + 5, bz + 7, 0xffffff);
    } else if (k === 'M') {
      const bx = x0 + 2, bz = z0 + 2, top = FY + 10;
      vol.box(bx, FY, bz, 12, 10, 12, (x, y, z) => {
        if (y < FY + 2) return 0xa31414;
        if (y === top - 1) return jit(0xff4b3e, 0.03, hash(x, y, z));
        return jit(0xef2222, 0.035, hash(x, y, z));
      });
      // muzzle
      vol.box(bx + 3, FY + 1, bz + 12, 6, 4, 1, (x, y, z) => jit(0xc81a1a, 0.03, hash(x, y, z)));
      vol.set(bx + 4, FY + 3, bz + 12, 0x2a0606); vol.set(bx + 7, FY + 3, bz + 12, 0x2a0606);
      vol.set(bx + 5, FY + 1, bz + 13, 0xf2c544); vol.set(bx + 6, FY + 1, bz + 13, 0xf2c544);
      vol.set(bx + 5, FY + 2, bz + 13, 0xf2c544); vol.set(bx + 6, FY + 2, bz + 13, 0xf2c544);
      vol.set(bx + 5, FY + 3, bz + 13, -1);
      vol.clear(bx + 5, FY + 3, bz + 13);
      // eyes + brow
      for (const [ex, dir] of [[bx + 2, 1], [bx + 8, -1]]) {
        vol.set(ex, FY + 6, bz + 11, 0x1a0505); vol.set(ex + 1, FY + 6, bz + 11, 0x1a0505);
        vol.set(dir > 0 ? ex + 1 : ex, FY + 6, bz + 11, 0xfff6d0);
        vol.set(ex, FY + 7 + (dir > 0 ? 0 : 1), bz + 11, 0x7a0d0d); vol.set(ex + 1, FY + 7 + (dir > 0 ? 1 : 0), bz + 11, 0x7a0d0d);
      }
      // horns: L-shaped, outward then up
      for (const [hx, out] of [[bx, -1], [bx + 10, 1]]) {
        const hz = bz + 5, horn = 0xf1e9d6, tip = 0xffffff;
        vol.box(hx, top, hz, 2, 1, 2, horn);
        vol.box(hx + out, top + 1, hz, 2, 1, 2, horn);
        vol.box(hx + out * 2 + (out > 0 ? 0 : 1), top + 2, hz, 1, 2, 2, horn);
        vol.set(hx + out * 2 + (out > 0 ? 0 : 1), top + 4, hz, tip);
        vol.set(hx + out * 2 + (out > 0 ? 0 : 1), top + 4, hz + 1, tip);
      }
    }
  }
}

function buildSpill(ctx) {
  const { vol, g, W, H, tx, tz, B } = ctx;
  if (!B.spill) return;
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) {
    if (g.cells[r][c] !== '.') continue;
    for (let lz = 1; lz < T - 1; lz++) for (let lx = 1; lx < T - 1; lx++) {
      const x = tx(c) + lx, z = tz(r) + lz;
      const d = Math.min(x - tx(0), tx(W) - x, z - tz(0), tz(H) - z);
      if (d > 26) continue;
      if (!vol.solid(x, FY - 1, z) || vol.solid(x, FY, z)) continue;
      const res = B.spill(ctx, x, z, d);
      if (res === -1) continue;
      if (Array.isArray(res)) vol.set(x, FY, z, res[0], res[1]); else vol.set(x, FY, z, res);
    }
  }
}

function buildLamps(ctx) {
  const { vol, px0, px1, pz0, pz1, B } = ctx;
  const spots = [[px0 - 9, pz0 - 9], [px1 + 3, pz0 - 9], [px0 - 9, pz1 + 3], [px1 + 3, pz1 + 3]];
  for (const [lx, lz] of spots) {
    if (B.lamp === 'lantern') {
      vol.clearBox(lx - 1, FY - 4, lz - 1, 8, 40, 8);
      vol.box(lx, 0, lz, 6, FY + 1, 6, (x, y, z) => y === FY ? jit(B.cap, 0.04, hash(x, y, z)) : jit(0x5d5952, 0.08, hash(Math.floor(y / 3), x, z)));
      vol.box(lx + 2, FY + 1, lz + 2, 2, 9, 2, 0x2f3238);
      const hy = FY + 10;
      for (let y = hy; y < hy + 6; y++) for (let z = lz; z < lz + 6; z++) for (let x = lx; x < lx + 6; x++) {
        const ex = x === lx || x === lx + 5, ey = y === hy || y === hy + 5, ez = z === lz || z === lz + 5;
        if ((ex ? 1 : 0) + (ey ? 1 : 0) + (ez ? 1 : 0) >= 2) vol.set(x, y, z, 0x2a2d33);
        else if (ey) vol.set(x, y, z, 0x3a3e46);
        else vol.set(x, y, z, (ex || ez) ? 0x6fe3ef : 0xc8fbff, 1);
      }
      vol.box(lx + 1, hy + 6, lz + 1, 4, 1, 4, 0x2a2d33);
      vol.box(lx + 2, hy + 7, lz + 2, 2, 1, 2, 0x2a2d33);
      ctx.lights.push({ x: lx + 3, y: hy + 3, z: lz + 3, color: 0x6fe3ef, intensity: 22, dist: 75 });
    } else {
      const bx = lx - 1, bz = lz - 1;
      vol.clearBox(bx - 1, FY - 6, bz - 1, 10, 40, 10);
      vol.box(bx, 0, bz, 8, FY + 2, 8, (x, y, z) => jit(0x3d3533, 0.12, hash(Math.floor(y / 3), Math.floor(x / 3), z)));
      for (let y = FY + 2; y < FY + 4; y++) for (let z = bz; z < bz + 8; z++) for (let x = bx; x < bx + 8; x++) {
        const rim = x === bx || x === bx + 7 || z === bz || z === bz + 7;
        if (rim) vol.set(x, y, z, jit(0x55493f, 0.08, hash(x, y, z)));
        else if (y === FY + 2) vol.set(x, y, z, 0x2a120a);
      }
      for (let z = bz + 1; z < bz + 7; z++) for (let x = bx + 1; x < bx + 7; x++) {
        const d = Math.hypot(x - (bx + 3.5), z - (bz + 3.5));
        const h = Math.max(1, Math.round((3.6 - d) * 1.7 + hash(x, 1, z, ctx.seed) * 2));
        for (let k = 0; k < h; k++) {
          const t = k / Math.max(1, h - 1);
          vol.set(x, FY + 3 + k, z, d < 1.3 && k < h - 1 ? 0xfff1a8 : t > 0.7 ? 0xff5a14 : 0xffa42a, 1);
        }
      }
      ctx.lights.push({ x: bx + 4, y: FY + 8, z: bz + 4, color: 0xff8a2a, intensity: 26, dist: 80 });
    }
  }
}

// ---------- views ----------
const state = { elev: 66, zoom: 1, ao: true, grout: 'bevel', glow: 0.75, shadows: true, wallBlockers: false };
const views = [];

function makeView(def, idx) {
  const grid = document.getElementById('grid');
  const card = document.createElement('article'); card.className = 'card';
  const B = BIOMES[def.biome];
  card.innerHTML = `
    <div class="stage" tabindex="0" aria-label="${def.title} board render">
      <canvas></canvas>
      <div class="vig" style="background: radial-gradient(ellipse at 50% 48%, transparent 58%, ${B.vignette} 100%)"></div>
      <div class="busy">Building voxels…</div>
    </div>
    <div class="meta">
      <h2>${def.title}</h2><span class="tag">${def.tag}</span>
      <span class="stats" id="stats${idx}"></span>
      <button type="button" id="enlarge${idx}">Enlarge</button>
    </div>`;
  grid.appendChild(card);
  const stage = card.querySelector('.stage'), canvas = card.querySelector('canvas'), busy = card.querySelector('.busy');
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  const scene = new THREE.Scene(); scene.background = new THREE.Color(B.bg);
  const camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 1, 2000);
  const composer = new EffectComposer(renderer);
  composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(256, 256), 0.75, 0.55, 1.0);
  composer.addPass(bloom); composer.addPass(new OutputPass());
  const view = { def, card, stage, canvas, busy, renderer, scene, camera, composer, bloom, yaw: 0, elevOff: 0, group: null, dirty: true, ctx: null };
  views.push(view);

  card.querySelector(`#enlarge${idx}`).addEventListener('click', e => {
    card.classList.toggle('wide'); e.target.textContent = card.classList.contains('wide') ? 'Shrink' : 'Enlarge';
    card.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
  });
  let drag = null;
  stage.addEventListener('pointerdown', e => { drag = { x: e.clientX, y: e.clientY, yaw: view.yaw, el: view.elevOff }; stage.setPointerCapture(e.pointerId); });
  stage.addEventListener('pointermove', e => {
    if (!drag) return;
    view.yaw = drag.yaw - (e.clientX - drag.x) * 0.4;
    view.elevOff = Math.max(35 - state.elev, Math.min(89 - state.elev, drag.el + (e.clientY - drag.y) * 0.25));
    invalidate(view);
  });
  const end = () => { drag = null; };
  stage.addEventListener('pointerup', end); stage.addEventListener('pointercancel', end);
  stage.addEventListener('dblclick', () => { view.yaw = 0; view.elevOff = 0; invalidate(view); });
  new ResizeObserver(() => invalidate(view)).observe(stage);
  return view;
}

function build(view) {
  const t0 = performance.now();
  if (view.group) { view.scene.remove(view.group); view.group.traverse(o => { o.geometry?.dispose(); }); }
  const ctx = buildLevel(view.def, { grout: state.grout, wallBlockers: state.wallBlockers });
  const { lit, glow, faces, voxels } = meshVolume(ctx.vol, state.ao);
  const B = ctx.B, group = new THREE.Group();
  const litMesh = new THREE.Mesh(lit, new THREE.MeshLambertMaterial({ vertexColors: true }));
  litMesh.castShadow = true; litMesh.receiveShadow = true;
  const glowMesh = new THREE.Mesh(glow, new THREE.MeshBasicMaterial({ vertexColors: true }));
  group.add(litMesh, glowMesh);
  const cx = ctx.X / 2, cz = ctx.Z / 2;
  group.add(new THREE.HemisphereLight(B.hemi[0], B.hemi[1], B.hemi[2]));
  const sun = new THREE.DirectionalLight(B.sun.color, B.sun.intensity);
  const sd = new THREE.Vector3(...B.sun.dir).normalize();
  sun.position.set(cx + sd.x * 300, sd.y * 300, cz + sd.z * 300);
  sun.target.position.set(cx, FY, cz);
  sun.castShadow = true;
  const ext = Math.max(ctx.X, ctx.Z) * 0.75;
  Object.assign(sun.shadow.camera, { left: -ext, right: ext, top: ext, bottom: -ext, near: 10, far: 700 });
  sun.shadow.mapSize.set(4096, 4096); sun.shadow.bias = -0.0004; sun.shadow.normalBias = 0.35; sun.shadow.radius = 2;
  group.add(sun, sun.target);
  for (const L of ctx.lights) {
    const p = new THREE.PointLight(L.color, L.intensity, L.dist, 1.1);
    p.position.set(L.x, L.y, L.z); group.add(p);
  }
  view.scene.add(group);
  view.group = group; view.ctx = ctx; view.sun = sun;
  view.target = new THREE.Vector3(cx, FY + 2, cz + 4);
  view.boardW = ctx.W * T; view.boardD = ctx.H * T;
  document.getElementById(`stats${views.indexOf(view)}`).textContent =
    `${(view.boardW)}×${view.boardD} vox floor · ${voxels.toLocaleString()} voxels · ${faces.toLocaleString()} faces · ${Math.round(performance.now() - t0)} ms`;
  view.busy.hidden = true;
  invalidate(view);
}

function placeCamera(view, w, h) {
  const el = THREE.MathUtils.degToRad(Math.min(89, state.elev + view.elevOff)), yaw = THREE.MathUtils.degToRad(view.yaw);
  const t = view.target, R = 600, cam = view.camera;
  cam.position.set(t.x + R * Math.cos(el) * Math.sin(yaw), t.y + R * Math.sin(el), t.z + R * Math.cos(el) * Math.cos(yaw));
  cam.up.set(0, 1, 0); cam.lookAt(t);
  const pad = 30, bw = view.boardW + pad, bd = view.boardD + pad;
  const c = Math.abs(Math.cos(yaw)), s = Math.abs(Math.sin(yaw));
  const sw = bw * c + bd * s, sd = bw * s + bd * c;
  const halfW = sw / 2, halfH = (sd * Math.sin(el) + 18 * Math.cos(el)) / 2;
  const aspect = w / h, half = Math.max(halfH, halfW / aspect) / state.zoom;
  Object.assign(cam, { left: -half * aspect, right: half * aspect, top: half, bottom: -half, near: 1, far: 2000 });
  cam.updateProjectionMatrix();
}

let rafPending = false;
function invalidate(view) { view.dirty = true; if (!rafPending) { rafPending = true; requestAnimationFrame(frame); } }
function frame() {
  rafPending = false;
  for (const v of views) {
    if (!v.dirty || !v.ctx) continue;
    v.dirty = false;
    const w = v.stage.clientWidth, h = v.stage.clientHeight;
    if (!w || !h) continue;
    const pr = v.renderer.getPixelRatio();
    if (v.canvas.width !== Math.round(w * pr) || v.canvas.height !== Math.round(h * pr)) {
      v.renderer.setSize(w, h, false); v.composer.setSize(w, h);
      v.bloom.resolution.set(w / 2, h / 2);
    }
    v.renderer.shadowMap.enabled = state.shadows;
    v.sun.castShadow = state.shadows;
    placeCamera(v, w, h);
    v.bloom.strength = state.glow;
    if (state.glow > 0) v.composer.render(); else v.renderer.render(v.scene, v.camera);
  }
}

function rebuildAll() {
  views.forEach(v => { v.busy.hidden = false; });
  let i = 0;
  const step = () => { if (i < views.length) { build(views[i++]); setTimeout(step, 0); } };
  setTimeout(step, 30);
}

// ---------- controls ----------
const $ = id => document.getElementById(id);
$('elev').addEventListener('input', e => { state.elev = +e.target.value; $('elevOut').textContent = state.elev + '°'; views.forEach(invalidate); });
$('zoom').addEventListener('input', e => { state.zoom = e.target.value / 100; $('zoomOut').textContent = state.zoom.toFixed(1) + '×'; views.forEach(invalidate); });
$('glow').addEventListener('input', e => { state.glow = e.target.value / 100; $('glowOut').textContent = state.glow.toFixed(2); views.forEach(invalidate); });
$('grout').addEventListener('change', e => { state.grout = e.target.value; rebuildAll(); });
$('wallBlockers').addEventListener('change', e => { state.wallBlockers = e.target.checked; rebuildAll(); });
$('shadows').addEventListener('change', e => {
  state.shadows = e.target.checked;
  views.forEach(v => { v.scene.traverse(o => { if (o.material) o.material.needsUpdate = true; }); invalidate(v); });
});
$('ao').addEventListener('change', e => { state.ao = e.target.checked; rebuildAll(); });

// browsers can restore form values on reload; start from what the controls show
Object.assign(state, {
  elev: +$('elev').value, zoom: $('zoom').value / 100, glow: $('glow').value / 100, grout: $('grout').value,
  ao: $('ao').checked, shadows: $('shadows').checked, wallBlockers: $('wallBlockers').checked,
});
$('elevOut').textContent = state.elev + '°'; $('zoomOut').textContent = state.zoom.toFixed(1) + '×'; $('glowOut').textContent = state.glow.toFixed(2);
LEVELS.forEach((d, i) => makeView(d, i));
rebuildAll();
