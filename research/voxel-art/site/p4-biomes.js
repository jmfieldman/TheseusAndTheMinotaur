// Page 4 biomes: the 11-biome roster from docs/design/biomes.md, each with its own terrain,
// blocked-tile scenery, lamp, decorations and kit.
import { FY, hash, vnoise, fbm, shade, jit, mix, pick, rng } from './p4-engine.js';
import * as P from './p4-props.js';

const forMargin = (ctx, f) => { for (let z = 0; z < ctx.Z; z++) for (let x = 0; x < ctx.X; x++) if (!ctx.inPlinth(x, z)) f(x, z, ctx.distPlinth(x, z), z >= ctx.pz1); };
const fill = (vol, x, z, y0, y1, colFn, em = 0) => { for (let y = y0; y <= y1; y++) vol.set(x, y, z, typeof colFn === 'function' ? colFn(y) : colFn, em); };
const STONE = { wall: 0xd6cbad, cap: 0xebe3cb, post: 0xc4b99b };

// The pit: broken floor at the lip, rock stepping down, then a liquid (or nothing) at `level`.
// This is the round 2 lava pit made generic.
function pit(o) {
  return (ctx, x, z, d) => {
    const { vol, seed, B } = ctx, n = vnoise(x, z, 3, seed + 7);
    const y0 = o.floor ?? 0;
    const wall = (y) => o.wall ? o.wall(ctx, x, y, z) : jit(jit(o.rock, 0.16, hash(x >> 2, Math.floor(y / 3), z >> 2, seed)), 0.05, hash(x, y, z));
    let top, kind;
    if (d < 1.5) { top = n < 0.35 ? FY - 3 : FY - 1; kind = 'lip'; }
    else if (d < 4.5) { top = Math.max(o.level + 1, FY - 2 - Math.round((d - 1.5) * (o.slope ?? 1.8) + n * 2)); kind = 'step'; }
    else {
      const isl = o.island ? o.island(ctx, x, z, d) : null;
      if (isl != null) { top = isl; kind = 'island'; } else { top = o.level; kind = 'liquid'; }
    }
    for (let y = y0; y < top; y++) vol.set(x, y, z, wall(y));
    if (kind === 'lip') vol.set(x, top, z, o.lip ? o.lip(ctx, x, z) : jit(shade(B.floorA, 0.85), 0.06, hash(x, 3, z)));
    else if (kind === 'liquid') { if (o.liquid) { const [c, em] = o.liquid(ctx, x, z, d); if (c >= 0) vol.set(x, top, z, c, em, o.tag || 0); } }
    else if (kind === 'island') vol.set(x, top, z, o.islandTop ? o.islandTop(ctx, x, top, z) : wall(top));
    else vol.set(x, top, z, o.stepTop ? o.stepTop(ctx, x, top, z) : wall(top));
  };
}

function lavaVoxel(x, z, seed) {
  const ln = fbm(x * 1.3, z, 10, seed + 2);
  const col = ln > 0.72 ? 0xffd25a : ln > 0.55 ? 0xff9a24 : ln > 0.4 ? 0xff6a14 : 0xd8400e;
  return [jit(col, 0.06, hash(x, 1, z)), ln > 0.74 ? 1 : 2];
}
const waterVoxel = (pal, foamAt) => (ctx, x, z, d) => {
  const n = fbm(x * 1.2, z, 8, ctx.seed + 5);
  if (foamAt && d !== undefined && d < foamAt && hash(x, 2, z) < 0.5) return [0xe8f4f6, 0];
  const c = n > 0.66 ? pal[2] : n > 0.45 ? pal[1] : pal[0];
  return [(x * 3 + z * 2) % 17 === 0 && n > 0.5 ? shade(pal[2], 1.12) : jit(c, 0.03, hash(x, 1, z)), 0];
};

// spot-based decoration: f(x, z, side, i)
const decorate = (ctx, step, dist, sides, f) => ctx.spots(step, dist, sides).forEach(([x, z, s], i) => f(x, z, s, i, ctx.ground(x, z)));

export const BIOMES = [];
const dyn = (ctx, o) => { (ctx.dyn ||= []).push(o); };

// ---------------------------------------------------------------- 0 Shipwreck Shore
BIOMES.push({
  id: 'shore', name: 'Shipwreck Shore', blurb: 'Tutorial. A wrecked deck on a beach: sand, surf and driftwood.', unlocks: 'Walls, Wait',
  wall: 0xd9ccb0, cap: 0xece3cd, post: 0xc9bb9c, floorA: 0x9a9282, floorB: 0x857e70, under: 0x6a6356, plinth: 0x6e5a44, path: 0xc9ad7a, stair: 0xb9a27c,
  bg: 0x123446, vignette: 'rgba(8,26,38,0.85)', sun: { color: 0xfff4dc, intensity: 1.8, dir: [-0.5, 1.4, -0.3] }, hemi: [0xd8ecf5, 0x6a5a40, 1.3],
  level: { W: 5, H: 5, seed: 101, entrance: { side: 'W', idx: 2 }, exit: { side: 'E', idx: 1 }, blocked: [[4, 3], [4, 4], [3, 4]], loops: 0.6 }, entranceStyle: 'stair',
  terrain(ctx) {
    const { vol, X, Z, seed } = ctx;
    forMargin(ctx, (x, z, d) => {
      const w = fbm(x, z, 14, seed) + (x / X) * 0.3 + (z / Z) * 0.2;
      if (w > 0.9 && d > 3) {
        fill(vol, x, z, 0, FY - 8, 0xb89c6a);
        const [c] = waterVoxel([0x2b7ea6, 0x3b95bb, 0x66bcd6])(ctx, x, z);
        vol.set(x, FY - 7, z, w < 0.93 && hash(x, 3, z) < 0.6 ? 0xeaf6f8 : c, 0, 1);
      } else {
        const top = FY - 4 + Math.round(fbm(x, z, 9, seed + 1) * 3 * Math.min(1, Math.max(0, 0.9 - w) * 6));
        const wet = w > 0.83;
        fill(vol, x, z, 0, top - 1, 0xc8ae78);
        let c = wet ? jit(0xb89c6a, 0.04, hash(x, 1, z)) : jit(pick([0xe2cc98, 0xd9c28c, 0xe8d4a4], hash(x, 2, z, seed)), 0.03, hash(x, 4, z));
        if (hash(x, 5, z, seed) > 0.993) c = pick([0xf4e9e0, 0xe8a6a0, 0xf0c98a], hash(x, 6, z));
        if (wet && hash(x, 7, z, seed) > 0.95) c = 0x3a5a2a;
        vol.set(x, top, z, c);
      }
    });
  },
  blocker(ctx, x, z, d, dOut, alone) {
    if (alone) { fill(ctx.vol, x, z, 0, FY - 2, 0xc8ae78); ctx.vol.set(x, FY - 1, z, jit(0xe2cc98, 0.04, hash(x, 1, z))); return; }
    SHORE_PIT(ctx, x, z, d);
  },
  blockerProps(ctx, tiles) {
    for (const t of tiles) if (t.alone) {
      P.crate(ctx.vol, t.x + 2, t.z + 3, FY - 1, { s: 7 });
      P.crate(ctx.vol, t.x + 3, t.z + 4, FY + 6, { s: 5, col: 0xb07a3a });
      P.barrel(ctx.vol, t.x + 12, t.z + 5, FY - 1);
      P.barrel(ctx.vol, t.x + 11, t.z + 12, FY - 1, { h: 6 });
    }
  },
  lamp(ctx, cx, cz) {
    const { vol } = ctx;
    P.lampPedestal(ctx, cx, cz, 4, 0x8a7458);
    vol.box(cx - 1, FY + 1, cz - 1, 2, 12, 2, (x, y, z) => jit(0x7a5c3c, 0.1, hash(x, y, z)));
    vol.box(cx - 1, FY + 12, cz - 1, 5, 1, 2, 0x6a4c30);
    vol.set(cx + 2, FY + 11, cz, 0x3a3a3a);
    P.lanternHead(vol, cx + 1, FY + 6, cz - 2, 4, 0x2e2a26, 0xffb347);
    ctx.lights.push({ x: cx + 3, y: FY + 8, z: cz, color: 0xffb347, intensity: 20, dist: 70 });
  },
  decor(ctx) {
    const { vol } = ctx;
    const dry = (x, z) => ctx.ground(x, z) >= FY - 5;
    decorate(ctx, 28, 13, 'NW', (x, z, s, i, g) => { if (dry(x, z)) P.palm(vol, x, z, g, { h: 12 + (i % 3) * 2, seed: i, lean: [i % 2 ? 1 : -1, -0.6] }); });
    decorate(ctx, 44, 14, 'E', (x, z, s, i, g) => { if (dry(x, z)) P.hullRibs(vol, x, z - 6, g - 1, { seed: i }); });
    decorate(ctx, 22, 8, 'S', (x, z, s, i, g) => { if (dry(x, z)) i % 2 ? P.barrel(vol, x, z, g, { h: 5 }) : P.rubble(vol, x, z, { n: 4, R: 3, pal: [0x6a665e, 0x8a8478], seed: i }); });
  },
  kit: [
    { label: 'Driftwood lantern (lamp)', build: (ctx, x, z) => BIOMES[0].lamp(ctx, x, z) },
    { label: 'Palm', build: (ctx, x, z, g) => P.palm(ctx.vol, x, z, g, { h: 13, lean: [1, -0.4] }) },
    { label: 'Hull ribs', build: (ctx, x, z, g) => P.hullRibs(ctx.vol, x, z - 6, g - 1, { n: 4 }) },
    { label: 'Barrel', build: (ctx, x, z, g) => P.barrel(ctx.vol, x, z, g) },
    { label: 'Cargo crates', build: (ctx, x, z, g) => { P.crate(ctx.vol, x - 4, z - 4, g, { s: 7 }); P.crate(ctx.vol, x - 3, z - 3, g + 7, { s: 5, col: 0xb07a3a }); } },
  ],
  spill(ctx, x, z, d) { const n = vnoise(x, z, 4, ctx.seed + 4); return n > 0.55 + d * 0.04 ? jit(0xe2cc98, 0.04, hash(x, 2, z)) : -1; },
});
const SHORE_PIT = pit({ tag: 1, level: FY - 6, rock: 0x7a6a52, slope: 1.4,
  lip: (ctx, x, z) => jit(0xd9c28c, 0.05, hash(x, 1, z)),
  stepTop: (ctx, x, y, z) => jit(0xb89c6a, 0.05, hash(x, y, z)),
  island: (ctx, x, z) => fbm(x, z, 5, ctx.seed + 3) > 0.7 ? FY - 5 : null,
  islandTop: (ctx, x, y, z) => hash(x, y, z) < 0.2 ? 0xe8e0d0 : jit(0x5a5650, 0.1, hash(x, y, z)),
  liquid: waterVoxel([0x2b7ea6, 0x3b95bb, 0x66bcd6], 6.5) });

// ---------------------------------------------------------------- 1 Stone Labyrinth
BIOMES.push({
  id: 'stone', name: 'Stone Labyrinth', blurb: 'The classic maze: pale walls, dusty flagstones, broken columns.', unlocks: 'Groove box, Locking gate',
  ...STONE, floorA: 0xa39b8b, floorB: 0x857e71, under: 0x5a554d, plinth: 0x46423c, path: 0x8a7a55,
  bg: 0x0d0d10, vignette: 'rgba(6,6,9,0.9)', sun: { color: 0xfff0d8, intensity: 1.7, dir: [-0.55, 1.35, -0.25] }, hemi: [0xc3cbdb, 0x2a2622, 1.25],
  level: { W: 6, H: 6, seed: 202, entrance: { side: 'N', idx: 2 }, exit: { side: 'E', idx: 3 }, blocked: [[5, 0], [5, 1], [4, 0], [2, 4]], gates: 1, groove: [3, 1, 3], loops: 0.5 }, entranceStyle: 'tunnel',
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z) => {
      const sx = Math.floor((x + (Math.floor(z / 8) % 2) * 4) / 8), sz = Math.floor(z / 8), hs = hash(sx, 3, sz, seed);
      const top = FY - 5 + (hs > 0.72 ? 1 : 0) - (hs < 0.08 ? 1 : 0);
      const edge = ((x + (Math.floor(z / 8) % 2) * 4) % 8 === 0) || z % 8 === 0;
      fill(vol, x, z, 0, top, (y) => edge && y === top ? 0x1f1f23 : jit(jit(0x36373d, 0.14, hs), 0.05, hash(x, y, z, seed)));
      if (hash(x, 9, z, seed) > 0.994) vol.box(x, top + 1, z, 2, 1, 2, jit(0x6a665e, 0.1, hash(x, 2, z)));
    });
  },
  // groups of blocked tiles fall away into a chasm; a lone tile becomes a dais with a broken column
  blocker(ctx, x, z, d, dOut, alone) {
    const { vol } = ctx;
    if (alone) {
      const top = d < 2.5 ? FY - 1 : FY;
      fill(vol, x, z, 0, top, (y) => y === top ? jit(d < 2.5 ? 0xb9ae96 : 0xcfc4ab, 0.04, hash(x, y, z)) : 0x6a655c);
      return;
    }
    STONE_CHASM(ctx, x, z, d);
  },
  blockerProps(ctx, tiles) {
    for (const t of tiles) {
      if (t.alone) P.column(ctx.vol, t.x + 8, t.z + 8, FY, { w: 6, h: 12, broken: true, col: 0xcfc6b2, seed: t.r });
      else for (let k = 0; k < 3; k++) { // a few blocks caught on the ledges
        const x = t.x + 3 + Math.floor(hash(t.r, t.c, k) * 10), z = t.z + 3 + Math.floor(hash(t.c, t.r, k) * 10);
        if (ctx.distAt(x, z) > 3 && ctx.distAt(x, z) < 6) ctx.vol.box(x, ctx.vol.top(x, z) + 1, z, 3, 2, 3, jit(STONE.wall, 0.06, hash(x, k, z)));
      }
    }
  },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 6, 0x5d5952);
    ctx.vol.box(cx - 1, FY + 1, cz - 1, 2, 9, 2, 0x2f3238);
    P.lanternHead(ctx.vol, cx - 3, FY + 10, cz - 3, 6, 0x2a2d33, 0x6fe3ef);
    ctx.vol.box(cx - 2, FY + 16, cz - 2, 4, 1, 4, 0x2a2d33);
    ctx.lights.push({ x: cx, y: FY + 13, z: cz, color: 0x6fe3ef, intensity: 22, dist: 75 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 30, 12, 'N', (x, z, s, i, g) => P.column(vol, x, z, g, { w: 6, h: 10 + Math.floor(hash(i, 1, 2) * 10), broken: true, col: 0x8a8478, seed: i }));
    decorate(ctx, 26, 12, 'WE', (x, z, s, i, g) => i % 3 === 0 ? P.amphora(vol, x, z, g) : i % 3 === 1 ? P.column(vol, x, z, g, { w: 6, h: 6 + (i % 5), broken: true, col: 0x8a8478, seed: i }) : P.rubble(vol, x, z, { seed: i }));
    decorate(ctx, 24, 9, 'S', (x, z, s, i) => P.rubble(vol, x, z, { n: 4, R: 3, max: 3, seed: i }));
  },
  kit: [
    { label: 'Cyan lantern (lamp)', build: (ctx, x, z) => BIOMES[1].lamp(ctx, x, z) },
    { label: 'Broken column', build: (ctx, x, z, g) => P.column(ctx.vol, x, z, g, { w: 6, h: 14, broken: true, col: 0x8a8478 }) },
    { label: 'Amphora', build: (ctx, x, z, g) => P.amphora(ctx.vol, x, z, g) },
    { label: 'Rubble', build: (ctx, x, z) => P.rubble(ctx.vol, x, z, { n: 7, R: 4 }) },
    { label: 'Dais (lone blocked tile)', build: (ctx, x, z, g) => { ctx.vol.box(x - 7, g + 1, z - 7, 14, 1, 14, 0xcfc4ab); P.column(ctx.vol, x, z, g + 1, { w: 6, h: 11, broken: true, col: 0xcfc6b2 }); } },
  ],
  spill(ctx, x, z, d) { const n = vnoise(x, z, 3, ctx.seed + 4); return n > 0.64 + d * 0.05 && hash(x, 0, z, ctx.seed) > 0.45 ? jit(0x5d5952, 0.15, hash(x, 4, z)) : -1; },
});
const STONE_CHASM = pit({ level: 1, slope: 2.4,
  wall: (ctx, x, y, z) => jit(shade(0x6d685f, 0.18 + 0.82 * Math.pow(y / FY, 1.6)), 0.08, hash(x >> 1, Math.floor(y / 2), z >> 1, ctx.seed)),
  island: (ctx, x, z, d) => fbm(x, z, 5, ctx.seed + 9) > 0.7 ? Math.round(FY - 6 - (d - 4.5) * 0.4) : null,
  liquid: (ctx, x, z) => [0x0a0a0c, 0] });

// ---------------------------------------------------------------- 2 Dark Forest
BIOMES.push({
  id: 'forest', name: 'Dark Forest', blurb: 'Mossy flagstones under a canopy, lit by glowing mushrooms.', unlocks: 'Spike trap, Weight plate',
  wall: 0xcfc6ad, cap: 0xe2dac4, post: 0xbcb399, floorA: 0x76855b, floorB: 0x5f6d49, under: 0x4a4a3a, plinth: 0x47473a, path: 0x8a7a55, stair: 0x7a7a62,
  bg: 0x0b140d, vignette: 'rgba(5,12,6,0.92)', sun: { color: 0xfff3d2, intensity: 1.45, dir: [-0.5, 1.4, -0.3] }, hemi: [0xd2ecc8, 0x1f2c18, 1.15],
  level: { W: 7, H: 7, seed: 303, entrance: { side: 'W', idx: 1 }, exit: { side: 'N', idx: 5 }, blocked: [[5, 5], [5, 6], [6, 5], [6, 6], [2, 2]], features: { '^': 3, p: 1 }, loops: 0.5 }, entranceStyle: 'arch',
  terrain(ctx) {
    const { vol, seed } = ctx, greens = [0x3e6a2c, 0x4d7c33, 0x2f5624, 0x5a8a3a];
    forMargin(ctx, (x, z, d, south) => {
      const g = FY - 3 + Math.round(vnoise(x, z, 9, seed) * 2);
      fill(vol, x, z, 0, g - 1, (y) => jit(0x4b3826, 0.1, hash(x, y, z)));
      vol.set(x, g, z, jit(pick(greens, hash(x, 1, z, seed)), 0.06, hash(x, 2, z)));
      const n = fbm(x, z, 7, seed + 5) + Math.min(d, 14) * 0.008;
      if (n > 0.6) {
        const h = Math.min(Math.round((n - 0.6) * 22), south ? 2 : d < 5 ? 2 : 5);
        for (let y = g + 1; y <= g + h; y++) vol.set(x, y, z, jit(y === g + h ? 0x5f9a3e : pick(greens, hash(x, y, z, seed)), 0.1, hash(x, y, z, 2)));
      } else if (hash(x, 3, z, seed) > 0.988) vol.set(x, g + 1, z, pick([0xe8d44a, 0xd94b6a, 0xb98be0], hash(x, 4, z)));
    });
  },
  // a grove sunk into the floor: soil and undergrowth with one tree per tile
  blocker(ctx, x, z, d) {
    const { vol, seed } = ctx, n = vnoise(x, z, 2.5, seed + 7);
    if (d < 1.5 && n > 0.32) { fill(vol, x, z, 0, FY - 2, 0x4b3826); vol.set(x, FY - 1, z, jit(shade(0x6f7a58, 0.85), 0.08, hash(x, 1, z))); return; }
    const soil = FY - 2;
    fill(vol, x, z, 0, soil - 1, (y) => jit(0x4b3826, 0.1, hash(x, y, z)));
    const h = hash(x, 5, z, seed);
    vol.set(x, soil, z, h < 0.12 ? pick([0x8a5a2a, 0xa86a2c, 0x7a4a22], hash(x, 6, z)) : jit(pick([0x3e6a2c, 0x4d7c33, 0x557f34], hash(x, 7, z)), 0.06, hash(x, 8, z)));
    const u = fbm(x, z, 4, seed + 13);
    if (u > 0.56 && d > 1.5) {
      const uh = Math.min(3, 1 + Math.round((u - 0.56) * 14));
      for (let y = soil + 1; y <= soil + uh; y++) vol.set(x, y, z, jit(y === soil + uh ? 0x6aa043 : 0x3f7a2e, 0.1, hash(x, y, z, 3)));
    }
  },
  blockerProps(ctx, tiles) {
    for (const t of tiles) {
      const jx = Math.round((hash(t.r, t.c, 1, ctx.seed) - 0.5) * 3), jz = Math.round((hash(t.r, t.c, 2, ctx.seed) - 0.5) * 3);
      P.tree(ctx.vol, t.x + 8 + jx, t.z + 8 + jz, FY - 2, { trunkH: 7, trunkW: t.alone ? 3 : 2, R: t.alone ? 6.5 : 6, seed: t.r * 9 + t.c });
      if (hash(t.r, t.c, 4) > 0.4) P.mushroom(ctx.vol, t.x + 3, t.z + 12, FY - 2, { stemH: 2, R: 2 });
    }
  },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 4, 0x4a4a3a);
    P.mushroom(ctx.vol, cx, cz, FY, { stemH: 9, stemW: 2, R: 5, cap: 0x1f4a55, spot: 0x8ff6ff, glow: true, glowCol: 0x6fe3ef, stem: 0xd8e6dc });
    P.mushroom(ctx.vol, cx + 4, cz + 2, FY, { stemH: 3, R: 2.2, cap: 0x1f4a55, spot: 0x8ff6ff, glow: true, glowCol: 0x6fe3ef, stem: 0xd8e6dc });
    ctx.lights.push({ x: cx, y: FY + 12, z: cz, color: 0x6fe3ef, intensity: 22, dist: 75 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 24, 13, 'N', (x, z, s, i, g) => i % 2 ? P.pine(vol, x, z, g, { tiers: 5, R: 6, seed: i }) : P.tree(vol, x, z, g, { trunkH: 9, R: 7, seed: i }));
    decorate(ctx, 26, 13, 'WE', (x, z, s, i, g) => i % 3 === 0 ? P.tree(vol, x, z, g, { trunkH: 6, R: 6, seed: i + 30 }) : i % 3 === 1 ? P.stump(vol, x, z, g) : P.mushroom(vol, x, z, g, { stemH: 3, R: 3 }));
    decorate(ctx, 18, 8, 'S', (x, z, s, i, g) => i % 2 ? P.fern(vol, x, z, g) : P.mushroom(vol, x, z, g, { stemH: 2, R: 2 }));
  },
  kit: [
    { label: 'Glow mushroom (lamp)', build: (ctx, x, z) => BIOMES[2].lamp(ctx, x, z) },
    { label: 'Oak', build: (ctx, x, z, g) => P.tree(ctx.vol, x, z, g, { trunkH: 7, R: 6 }) },
    { label: 'Pine', build: (ctx, x, z, g) => P.pine(ctx.vol, x, z, g, { tiers: 4, R: 5 }) },
    { label: 'Stump and toadstools', build: (ctx, x, z, g) => { P.stump(ctx.vol, x - 2, z, g); P.mushroom(ctx.vol, x + 4, z + 2, g, { stemH: 3, R: 2.5 }); P.mushroom(ctx.vol, x + 3, z - 4, g, { stemH: 2, R: 1.8 }); } },
    { label: 'Ferns', build: (ctx, x, z, g) => { P.fern(ctx.vol, x - 3, z, g); P.fern(ctx.vol, x + 3, z + 2, g, { col: 0x5f9a3e }); P.fern(ctx.vol, x, z - 4, g); } },
  ],
  wallTint(ctx, x, y, z, top, col) {
    const n = vnoise(x + y * 0.5, z, 4, ctx.seed + 8);
    if (top && n > 0.57) return jit(0x5f8f3a, 0.12, hash(x, y, z));
    if (y === FY && n > 0.62) return jit(0x557f34, 0.12, hash(x, y, z));
    return col;
  },
  spill(ctx, x, z, d) { const n = vnoise(x, z, 4, ctx.seed + 4); return n > 0.5 + d * 0.045 ? jit(pick([0x4d7c33, 0x5c8c3a, 0x3e6a2c], hash(x, 1, z)), 0.08, hash(x, 2, z)) : -1; },
});

// ---------------------------------------------------------------- 3 Sunken Temple
BIOMES.push({
  id: 'temple', name: 'Sunken Temple', blurb: 'A flooded sanctuary: green water, mossy columns, reeds and lilies.', unlocks: 'Toggle plate, Conveyor',
  wall: 0xc4cbb8, cap: 0xdbe0cf, post: 0xb3bba6, floorA: 0x7a8f88, floorB: 0x667a74, under: 0x4f5e58, plinth: 0x4c5a52, path: 0x8a9a80, stair: 0x8a9a8a,
  bg: 0x0a1a18, vignette: 'rgba(4,16,14,0.9)', sun: { color: 0xf4f6e6, intensity: 1.5, dir: [-0.5, 1.4, -0.3] }, hemi: [0xcfe8e0, 0x203a30, 1.2],
  level: { W: 6, H: 6, seed: 404, entrance: { side: 'E', idx: 4 }, exit: { side: 'N', idx: 1 }, blocked: [[0, 4], [0, 5], [1, 5], [4, 1]], features: { p: 2 }, groove: [2, 0, 3], loops: 0.5 }, entranceStyle: 'gate',
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z) => {
      const plat = fbm(x, z, 11, seed) > 0.56;
      if (plat) {
        const top = FY - 3 + (fbm(x, z, 11, seed) > 0.66 ? 1 : 0);
        fill(vol, x, z, 0, top, (y) => y === top ? (hash(x, y, z, seed) < 0.3 ? jit(0x5f8a3e, 0.1, hash(x, 1, z)) : jit(0x8a978a, 0.06, hash(x >> 2, 1, z >> 2))) : 0x5a665e);
      } else {
        fill(vol, x, z, 0, FY - 7, 0x3a4a40);
        const [c] = waterVoxel([0x2f6e62, 0x3a8072, 0x5aa08c])(ctx, x, z);
        vol.set(x, FY - 6, z, c, 0, 2);
      }
    });
  },
  blocker(ctx, x, z, d) { TEMPLE_POOL(ctx, x, z, d); },
  blockerProps(ctx, tiles) {
    for (const t of tiles) {
      for (let k = 0; k < 3; k++) {
        const x = t.x + 4 + Math.floor(hash(t.r, k, t.c) * 8), z = t.z + 4 + Math.floor(hash(t.c, k, t.r) * 8);
        if (ctx.distAt(x, z) > 5) P.lily(ctx.vol, x, FY - 3, z, { flower: k === 0 });
      }
      if (t.alone) P.column(ctx.vol, t.x + 8, t.z + 8, FY - 4, { w: 4, h: 12, moss: true, col: 0xb8c0aa, broken: true, seed: 3 });
      else P.reeds(ctx.vol, t.x + (hash(t.r, 1, t.c) > 0.5 ? 4 : 12), t.z + 6, FY - 4, { n: 7, R: 2, seed: t.r + t.c });
    }
  },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 6, 0x5f6e62);
    P.column(ctx.vol, cx, cz, FY, { w: 4, h: 8, moss: true, col: 0xa9b39c, seed: cx });
    P.fireBowl(ctx.vol, cx, cz, FY + 9, { w: 6, fire: [0xd8fff0, 0x5fffc0, 0x1fb88a], bowl: 0x6a7a6a });
    ctx.lights.push({ x: cx, y: FY + 13, z: cz, color: 0x5fffc0, intensity: 20, dist: 70 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 26, 13, 'N', (x, z, s, i, g) => P.column(vol, x, z, Math.max(g, FY - 6), { w: 6, h: 12 + (i % 3) * 4, moss: true, fluted: true, broken: i % 2 === 0, col: 0xb8c0aa, seed: i }));
    decorate(ctx, 24, 12, 'WE', (x, z, s, i, g) => i % 2 ? P.reeds(vol, x, z, g, { seed: i }) : P.column(vol, x, z, Math.max(g, FY - 6), { w: 4, h: 6 + (i % 4), moss: true, broken: true, col: 0xb8c0aa, seed: i }));
    decorate(ctx, 16, 8, 'S', (x, z, s, i, g) => g <= FY - 6 ? P.lily(vol, x, FY - 6, z, { flower: i % 3 === 0 }) : P.reeds(vol, x, z, g, { n: 4, seed: i }));
  },
  kit: [
    { label: 'Teal fire pillar (lamp)', build: (ctx, x, z) => BIOMES[3].lamp(ctx, x, z) },
    { label: 'Mossy fluted column', build: (ctx, x, z, g) => P.column(ctx.vol, x, z, g, { w: 6, h: 16, moss: true, fluted: true, col: 0xb8c0aa }) },
    { label: 'Reeds', build: (ctx, x, z, g) => P.reeds(ctx.vol, x, z, g, { n: 12, R: 3 }) },
    { label: 'Lilies on water', build: (ctx, x, z, g) => { ctx.vol.box(x - 6, g, z - 6, 12, 1, 12, 0x3a8072); P.lily(ctx.vol, x - 2, g + 1, z, { flower: true }); P.lily(ctx.vol, x + 3, g + 1, z + 3, {}); } },
    { label: 'Fallen drum', build: (ctx, x, z, g) => P.drum(ctx.vol, x - 6, z, g, { len: 12, r: 3, moss: true, fluted: true, col: 0xb8c0aa }) },
  ],
  wallTint(ctx, x, y, z, top, col) { return y <= FY + 1 && vnoise(x, z, 3, ctx.seed) > 0.45 ? jit(0x6f8a5a, 0.1, hash(x, y, z)) : col; },
  spill(ctx, x, z, d) { const n = vnoise(x, z, 3, ctx.seed + 4); return n > 0.6 + d * 0.05 ? jit(0x5f8a3e, 0.1, hash(x, 2, z)) : -1; },
});
const TEMPLE_POOL = pit({ tag: 2, level: FY - 4, rock: 0x4c5a52, slope: 1.2,
  lip: (ctx, x, z) => jit(shade(0x7a8f88, 0.8), 0.06, hash(x, 1, z)),
  stepTop: (ctx, x, y, z) => hash(x, y, z) < 0.5 ? jit(0x5f8a3e, 0.1, hash(x, y, z)) : jit(0x5a665e, 0.06, hash(x, y, z)),
  liquid: waterVoxel([0x2f6e62, 0x3a8072, 0x5aa08c]) });

// ---------------------------------------------------------------- 4 Volcano
BIOMES.push({
  id: 'volcano', name: 'Volcano', blurb: 'A forge on a lava sea. Blocked tiles break away into lava pits.', unlocks: 'Crumbling floor, Moving platform',
  ...STONE, floorA: 0x6e5545, floorB: 0x574236, under: 0x3a2b24, plinth: 0x2c2523, path: 0x6a5040, stair: 0x5a4a40,
  bg: 0x140805, vignette: 'rgba(16,5,2,0.88)', sun: { color: 0xffe2c4, intensity: 1.45, dir: [-0.45, 1.3, -0.35] }, hemi: [0xf2d6c4, 0x3a1a10, 1.1],
  level: { W: 6, H: 6, seed: 505, entrance: { side: 'N', idx: 1 }, exit: { side: 'W', idx: 4 }, blocked: [[5, 4], [5, 5], [4, 5], [2, 2]], features: { c: 3, '^': 1 }, loops: 0.55 }, entranceStyle: 'tunnel',
  terrain(ctx) {
    const { vol, seed } = ctx, lavaY = FY - 8;
    forMargin(ctx, (x, z, d, south) => {
      vol.set(x, lavaY - 1, z, 0x5a1a08);
      const [lc, le] = lavaVoxel(x, z, seed); vol.set(x, lavaY, z, lc, le, 3);
      const n = fbm(x, z, 9, seed) + Math.max(0, 6 - d) * 0.06;
      if (n > 0.56) {
        const h = Math.min(Math.round((n - 0.56) * 30), south ? 5 : 12);
        for (let y = lavaY; y <= lavaY + h; y++) {
          const topv = y === lavaY + h;
          let col = jit(jit(0x3b3331, 0.18, hash(x >> 2, y >> 2, z >> 2, seed)), 0.05, hash(x, y, z)), em = 0;
          if (topv && hash(x, y, z, 5) < 0.03) { col = 0xff7a2a; em = 1; }
          else if (!topv && y === lavaY + 1 && hash(x, y, z, 6) < 0.25) { col = 0xb8380e; em = 2; }
          vol.set(x, y, z, col, em);
        }
      }
    });
  },
  blocker(ctx, x, z, d) { LAVA_PIT(ctx, x, z, d); },
  blockerProps(ctx, tiles) { for (const t of tiles) ctx.lights.push({ x: t.x + 8, y: FY - 2, z: t.z + 8, color: 0xff7a2a, intensity: 14, dist: 45 }); },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 8, 0x3d3533);
    P.fireBowl(ctx.vol, cx, cz, FY + 1, { w: 8 });
    ctx.lights.push({ x: cx, y: FY + 7, z: cz, color: 0xff8a2a, intensity: 26, dist: 80 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 28, 13, 'N', (x, z, s, i, g) => i % 2 ? P.basaltCols(vol, x, z, g, { seed: i, h: 12 }) : P.shard(vol, x, z, g, { h: 12, w: 3, tilt: [0.15, -0.1], col: 0x16131a, edge: 0x3a2a44 }));
    decorate(ctx, 30, 13, 'WE', (x, z, s, i, g) => i % 2 ? (P.vent(vol, x, z, g), dyn(ctx, { kind: 'smoke', x, y: g + 2, z })) : P.basaltCols(vol, x, z, g, { seed: i, n: 4, h: 6 }));
  },
  kit: [
    { label: 'Brazier (lamp)', build: (ctx, x, z) => BIOMES[4].lamp(ctx, x, z) },
    { label: 'Basalt columns', build: (ctx, x, z, g) => P.basaltCols(ctx.vol, x, z, g, { h: 10 }) },
    { label: 'Obsidian shards', build: (ctx, x, z, g) => { P.shard(ctx.vol, x, z, g, { h: 13, w: 3, tilt: [0.15, 0], col: 0x16131a, edge: 0x3a2a44 }); P.shard(ctx.vol, x - 3, z + 2, g, { h: 7, w: 2, tilt: [-0.2, 0.1], col: 0x16131a, edge: 0x3a2a44 }); } },
    { label: 'Smoking vent', build: (ctx, x, z, g) => { P.vent(ctx.vol, x, z, g); dyn(ctx, { kind: 'smoke', x, y: g + 2, z }); } },
  ],
  plinthTint(ctx, x, y, z, col) { return (y % 3 === 0 && hash(x, y, z) < 0.12) ? 0x8a2a0c : col; },
  wallTint(ctx, x, y, z, top, col) { return (y === FY && hash(x, y, z, 3) < 0.25) ? shade(col, 0.72) : col; },
  spill(ctx, x, z, d) { const n = vnoise(x, z, 3, ctx.seed + 4); return n > 0.6 + d * 0.05 ? (hash(x, 6, z) < 0.12 ? [0xff7a2a, 1] : jit(0x3b3331, 0.15, hash(x, 4, z))) : -1; },
});
const LAVA_PIT = pit({ tag: 3, level: FY - 8, rock: 0x3b3331,
  island: (ctx, x, z) => fbm(x, z, 7, ctx.seed + 1) > 0.68 ? FY - 7 + Math.round(hash(x >> 2, 1, z >> 2, ctx.seed) * 2) : null,
  islandTop: (ctx, x, y, z) => hash(x, y, z, 11) < 0.05 ? 0xff7a2a : jit(0x3b3331, 0.15, hash(x, y, z)),
  liquid: (ctx, x, z) => lavaVoxel(x, z, ctx.seed) });

// ---------------------------------------------------------------- 5 Frozen Peaks
BIOMES.push({
  id: 'frozen', name: 'Frozen Peaks', blurb: 'Snowfields and frozen pools. Blocked tiles crack open onto black water.', unlocks: 'Ice tile',
  ...STONE, floorA: 0x9eacbc, floorB: 0x8796aa, under: 0x5d6a80, plinth: 0x56627a, path: 0x9aa8b8, stair: 0x8796aa,
  bg: 0x0b1220, vignette: 'rgba(6,10,22,0.9)', sun: { color: 0xf3f7ff, intensity: 1.55, dir: [-0.5, 1.3, -0.3] }, hemi: [0xdae8ff, 0x5d6b86, 1.2],
  level: { W: 8, H: 6, seed: 606, entrance: { side: 'E', idx: 1 }, exit: { side: 'W', idx: 3 }, blocked: [[5, 0], [5, 1], [5, 2], [1, 5]], iceRun: [2, 2, 4], features: { c: 1 }, loops: 0.5 }, entranceStyle: 'stair',
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z) => {
      const pool = fbm(x, z, 13, seed + 9) < 0.33;
      const g = pool ? FY - 5 : FY - 3 + Math.round(fbm(x, z, 10, seed) * 3);
      fill(vol, x, z, 0, g - 1, 0x8a98ae);
      const sn = vnoise(x, z, 5, seed + 1);
      vol.set(x, g, z, pool ? ((x * 2 + z) % 11 === 0 ? 0xd8f1fb : jit(0x8fc6e0, 0.04, hash(x, 1, z))) : jit(sn > 0.6 ? 0xf2f6fc : sn > 0.35 ? 0xe2eaf5 : 0xcfdbea, 0.03, hash(x, 2, z)));
    });
  },
  blocker(ctx, x, z, d) { ICE_HOLE(ctx, x, z, d); },
  blockerProps(ctx, tiles) {
    for (const t of tiles) if (t.alone) {
      P.shard(ctx.vol, t.x + 8, t.z + 8, FY - 6, { h: 15, w: 4, tilt: [0.05, -0.05], col: 0x6fc0ea, edge: 0xbfeaff, em: 2, emEdgeOnly: true });
      P.shard(ctx.vol, t.x + 5, t.z + 10, FY - 6, { h: 9, w: 3, tilt: [-0.2, 0.1], col: 0x6fc0ea, edge: 0xbfeaff });
      P.shard(ctx.vol, t.x + 11, t.z + 6, FY - 6, { h: 8, w: 2, tilt: [0.2, -0.1], col: 0x6fc0ea, edge: 0xbfeaff });
    }
  },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 6, 0x6a778c);
    P.shard(ctx.vol, cx, cz, FY, { h: 12, w: 3, col: 0x6fe3ef, edge: 0xc8fbff, em: 1 });
    P.shard(ctx.vol, cx - 2, cz + 1, FY, { h: 7, w: 2, tilt: [-0.2, 0.1], col: 0x6fe3ef, edge: 0xc8fbff, em: 1 });
    P.shard(ctx.vol, cx + 2, cz - 1, FY, { h: 6, w: 2, tilt: [0.2, -0.1], col: 0x6fe3ef, edge: 0xc8fbff, em: 1 });
    ctx.lights.push({ x: cx, y: FY + 8, z: cz, color: 0x6fe3ef, intensity: 22, dist: 75 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 22, 13, 'N', (x, z, s, i, g) => P.pine(vol, x, z, g, { tiers: 4 + (i % 2), R: 5 + (i % 2), snow: true, seed: i }));
    decorate(ctx, 26, 13, 'WE', (x, z, s, i, g) => i % 2 ? P.shard(vol, x, z, g, { h: 10 + (i % 4) * 2, w: 4, tilt: [0.1 * (i % 3 - 1), 0], col: 0x6fc0ea, edge: 0xbfeaff }) : P.pine(vol, x, z, g, { tiers: 3, R: 4, snow: true, seed: i }));
    decorate(ctx, 22, 8, 'S', (x, z, s, i) => P.rubble(vol, x, z, { n: 3, R: 3, max: 3, pal: [0xf2f6fc, 0x8a98ae], seed: i }));
  },
  kit: [
    { label: 'Ice crystal lamp', build: (ctx, x, z) => BIOMES[5].lamp(ctx, x, z) },
    { label: 'Snowy pine', build: (ctx, x, z, g) => P.pine(ctx.vol, x, z, g, { tiers: 4, R: 5, snow: true }) },
    { label: 'Ice shards', build: (ctx, x, z, g) => { P.shard(ctx.vol, x, z, g, { h: 13, w: 4, col: 0x6fc0ea, edge: 0xbfeaff }); P.shard(ctx.vol, x + 3, z + 2, g, { h: 7, w: 2, tilt: [0.25, 0], col: 0x6fc0ea, edge: 0xbfeaff }); } },
    { label: 'Snow-capped rocks', build: (ctx, x, z) => P.rubble(ctx.vol, x, z, { n: 6, R: 4, pal: [0x6a778c, 0x8a98ae], seed: 3 }) },
  ],
  wallTint(ctx, x, y, z, top, col) { if (top) return jit(0xf4f8fe, 0.03, hash(x, y, z)); if (y === FY + 4 && hash(x, y, z, 4) < 0.3) return 0xe9f1fb; return col; },
  spill(ctx, x, z, d) { const n = vnoise(x, z, 4, ctx.seed + 4); return n > 0.5 + d * 0.04 ? jit(0xeef4fb, 0.03, hash(x, 2, z)) : -1; },
});
const ICE_HOLE = pit({ tag: 6, level: FY - 5, rock: 0x6a778c, slope: 1.2,
  lip: (ctx, x, z) => jit(0xeef4fb, 0.03, hash(x, 1, z)),
  stepTop: (ctx, x, y, z) => jit(0xdfe8f4, 0.04, hash(x, y, z)),
  island: (ctx, x, z) => fbm(x, z, 4, ctx.seed + 3) > 0.64 ? FY - 4 : null,
  islandTop: (ctx, x, y, z) => jit(hash(x >> 1, 1, z >> 1) > 0.5 ? 0xeaf4fc : 0xcde6f4, 0.03, hash(x, y, z)),
  liquid: (ctx, x, z) => [jit(fbm(x, z, 6, ctx.seed) > 0.55 ? 0x1f4a6b : 0x16364f, 0.05, hash(x, 1, z)), 0] });

// ---------------------------------------------------------------- 6 Bronze Workshop
BIOMES.push({
  id: 'workshop', name: 'Bronze Workshop', blurb: 'Riveted plates and bronze trim. Blocked tiles open onto the gears below.', unlocks: 'Manual turnstile, Auto turnstile',
  wall: 0xd2c7b0, cap: 0xc9a35a, post: 0xbfb398, floorA: 0x6f665a, floorB: 0x5e564b, under: 0x3d3832, plinth: 0x3b3632, path: 0x7a6a50, stair: 0x6a6050,
  bg: 0x120e0a, vignette: 'rgba(14,10,6,0.9)', sun: { color: 0xffeed8, intensity: 1.55, dir: [-0.5, 1.35, -0.3] }, hemi: [0xe8dcc8, 0x2a2218, 1.2],
  level: { W: 6, H: 6, seed: 707, entrance: { side: 'W', idx: 4 }, exit: { side: 'N', idx: 4 }, blocked: [[2, 2], [2, 3], [3, 2], [3, 3]], gates: 1, features: { p: 1 }, groove: [5, 2, 3], loops: 0.55 }, entranceStyle: 'gate',
  floorDetail(ctx, x, z, lx, lz, col) { return ((lx === 2 || lx === 13) && (lz === 2 || lz === 13)) ? 0xb08a3e : col; },
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z) => {
      const top = FY - 4, plate = hash(x >> 3, 1, z >> 3, seed) > 0.7, lx = x & 7, lz = z & 7;
      fill(vol, x, z, 0, top, (y) => y < top ? 0x2a2622 : plate ? ((lx === 1 || lx === 6) && (lz === 1 || lz === 6) ? 0xc9a35a : jit(0x6a5a40, 0.05, hash(x, y, z))) : (lx === 0 || lz === 0 ? 0x24201c : jit(0x3a3530, 0.08, hash(x >> 3, y, z >> 3))));
    });
  },
  blocker(ctx, x, z, d) { GEAR_PIT(ctx, x, z, d); },
  blockerProps(ctx, tiles) {
    const { vol } = ctx;
    const xs = tiles.map(t => t.x), zs = tiles.map(t => t.z);
    const cx = Math.round((Math.min(...xs) + Math.max(...xs) + 16) / 2), cz = Math.round((Math.min(...zs) + Math.max(...zs) + 16) / 2);
    dyn(ctx, { kind: 'gear', cx: cx - 3, cy: FY - 6, cz: cz - 2, R: 9, teeth: 16, thick: 2, col: 0xb08a3e, speed: 0.35 });
    tiles.forEach((t, i) => dyn(ctx, { kind: 'gear', cx: t.x + 8 + (t.c % 2 ? 2 : -2), cy: FY - 8 + (t.r % 2), cz: t.z + 8, R: 4, teeth: 8, thick: 2, col: 0x9a7432, speed: (i % 2 ? -1 : 1) * 0.9 }));
    dyn(ctx, { kind: 'gear', cx: cx + 9, cy: FY - 4, cz: cz + 7, R: 5, teeth: 10, thick: 2, col: 0xc9a35a, speed: -0.6 });
  },
  lamp(ctx, cx, cz) {
    const { vol } = ctx;
    P.lampPedestal(ctx, cx, cz, 6, 0x4a423a);
    P.gear(vol, cx, FY + 1, cz, { R: 3, teeth: 8, thick: 1, col: 0xb08a3e });
    for (const [dx, dz] of [[-2, -2], [1, -2], [-1, 1]]) for (let k = 0; k < 8; k++) vol.set(cx + dx + Math.round((dx < 0 ? 1 : -1) * k / 5), FY + 2 + k, cz + dz + Math.round((dz < 0 ? 1 : -1) * k / 5), 0x9a7432);
    P.fireBowl(vol, cx, cz, FY + 10, { w: 6, fire: [0xfff6c8, 0xffd060, 0xff9a2a], bowl: 0xb08a3e });
    ctx.lights.push({ x: cx, y: FY + 14, z: cz, color: 0xffcf6a, intensity: 22, dist: 75 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 34, 13, 'N', (x, z, s, i, g) => i % 2 ? dyn(ctx, { kind: 'gear', cx: x, cy: g + 10, cz: z, R: 8, teeth: 14, thick: 2, axis: 'z', col: 0xb08a3e, speed: 0.5 }) : (P.crate(vol, x - 4, z - 4, g, { s: 8 }), P.crate(vol, x - 3, z - 3, g + 8, { s: 6 })));
    decorate(ctx, 28, 12, 'WE', (x, z, s, i, g) => i % 3 === 0 ? P.barrel(vol, x, z, g, { col: 0x7a5a3a }) : i % 3 === 1 ? (P.anvil(vol, x, z, g), dyn(ctx, { kind: 'sparks', x, y: g + 7, z })) : (dyn(ctx, { kind: 'smoke', x: x + 3, y: g + 10, z: z + 1, steam: true }), P.pipes)(vol, x - 6, z, g, { L: 8 }));
    decorate(ctx, 22, 8, 'S', (x, z, s, i, g) => i % 2 ? dyn(ctx, { kind: 'gear', cx: x, cy: g + 1, cz: z, R: 3, teeth: 8, thick: 1, col: 0x9a7432, speed: 1.2 }) : P.crate(vol, x - 2, z - 2, g, { s: 5 }));
  },
  kit: [
    { label: 'Bronze tripod lamp', build: (ctx, x, z) => BIOMES[6].lamp(ctx, x, z) },
    { label: 'Standing gear', build: (ctx, x, z, g) => dyn(ctx, { kind: 'gear', cx: x, cy: g + 10, cz: z, R: 8, teeth: 14, thick: 2, axis: 'z', col: 0xb08a3e, speed: 0.5 }) },
    { label: 'Crates', build: (ctx, x, z, g) => { P.crate(ctx.vol, x - 4, z - 4, g, { s: 8 }); P.crate(ctx.vol, x - 3, z - 3, g + 8, { s: 6 }); } },
    { label: 'Anvil', build: (ctx, x, z, g) => { P.anvil(ctx.vol, x, z, g); dyn(ctx, { kind: 'sparks', x, y: g + 7, z }); } },
    { label: 'Copper pipes', build: (ctx, x, z, g) => { P.pipes(ctx.vol, x - 6, z, g, { L: 8 }); dyn(ctx, { kind: 'smoke', x: x + 3, y: g + 10, z: z + 1, steam: true }); } },
  ],
  spill(ctx, x, z, d) { const n = vnoise(x, z, 3, ctx.seed + 4); return n > 0.66 + d * 0.05 ? (hash(x, 3, z) < 0.3 ? 0xb08a3e : jit(0x2a2622, 0.1, hash(x, 4, z))) : -1; },
});
const GEAR_PIT = pit({ level: FY - 10, rock: 0x3b3632, slope: 2.2,
  wall: (ctx, x, y, z) => ((x + z) % 6 === 0 && y % 4 === 0) ? 0xc9a35a : jit(0x3b3632, 0.08, hash(x >> 2, y >> 2, z >> 2)),
  lip: (ctx, x, z) => jit(0x5e564b, 0.05, hash(x, 1, z)),
  liquid: (ctx, x, z) => ((x & 3) === 0 || (z & 3) === 0) ? [0x1a1714, 0] : [fbm(x, z, 5, ctx.seed) > 0.62 ? 0xff8a2a : 0x2a2420, fbm(x, z, 5, ctx.seed) > 0.62 ? 1 : 0] });

// ---------------------------------------------------------------- 7 Marble Ruins
BIOMES.push({
  id: 'marble', name: 'Marble Ruins', blurb: 'White marble in a meadow. Blocked tiles are overgrown garden beds.', unlocks: 'Medusa wall',
  wall: 0xf0ece4, cap: 0xfbf9f4, post: 0xe2ddd2, floorA: 0xbdb39f, floorB: 0xa79d8a, under: 0x8a8272, plinth: 0x9a9284, path: 0xc9bfa8, stair: 0xd9d2c4,
  bg: 0x101810, vignette: 'rgba(10,18,10,0.85)', sun: { color: 0xfff6e2, intensity: 1.75, dir: [-0.5, 1.4, -0.3] }, hemi: [0xe2ecf5, 0x404a30, 1.25],
  level: { W: 7, H: 6, seed: 808, entrance: { side: 'N', idx: 5 }, exit: { side: 'W', idx: 2 }, blocked: [[0, 0], [1, 0], [4, 4]], medusa: 1, gates: 1, features: { '^': 2 }, loops: 0.5 }, entranceStyle: 'arch',
  floorDetail(ctx, x, z, lx, lz, col) { return Math.abs(vnoise(x, z, 6, ctx.seed + 2) - 0.5) < 0.025 ? shade(col, 0.88) : col; },
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z, d, south) => {
      const g = FY - 3 + Math.round(vnoise(x, z, 10, seed) * 1.5);
      fill(vol, x, z, 0, g - 1, 0x5a4a36);
      const paving = fbm(x, z, 9, seed + 4) > 0.64;
      vol.set(x, g, z, paving ? jit(((x >> 2) + (z >> 2)) % 2 ? 0xe6e0d4 : 0xd2cbbc, 0.04, hash(x >> 2, 1, z >> 2)) : jit(pick([0x5f8a3e, 0x6f9a48, 0x557f34], hash(x, 1, z, seed)), 0.06, hash(x, 2, z)));
      if (!paving && hash(x, 3, z, seed) > 0.975) vol.set(x, g + 1, z, pick([0xd8342c, 0xf2efe6, 0x9a6ad0, 0xe8c840], hash(x, 4, z)));
    });
  },
  // an overgrown garden bed sunk into the floor: grass, poppies, an olive tree or a fallen drum
  blocker(ctx, x, z, d) {
    const { vol, seed } = ctx, n = vnoise(x, z, 2.5, seed + 7);
    if (d < 1.5 && n > 0.3) { fill(vol, x, z, 0, FY - 2, 0x5a4a36); vol.set(x, FY - 1, z, jit(0xd9d2c4, 0.05, hash(x, 1, z))); return; }
    fill(vol, x, z, 0, FY - 3, 0x5a4a36);
    vol.set(x, FY - 2, z, jit(pick([0x5f8a3e, 0x6f9a48, 0x557f34], hash(x, 1, z, seed)), 0.06, hash(x, 2, z)));
    const f = fbm(x, z, 4, seed + 21);
    if (f > 0.58 && hash(x, 3, z, seed) > 0.35) vol.set(x, FY - 1, z, pick([0xd8342c, 0xd8342c, 0xf2efe6, 0x9a6ad0], hash(x, 4, z, seed)));
    else if (hash(x, 5, z, seed) > 0.8) vol.set(x, FY - 1, z, 0x6f9a48);
  },
  blockerProps(ctx, tiles) {
    const { vol } = ctx;
    tiles.forEach((t, i) => {
      if (t.alone || i % 2 === 0) P.olive(vol, t.x + 8, t.z + 8, FY - 2, { seed: t.r * 5 + t.c });
      else P.column(vol, t.x + 8, t.z + 8, FY - 2, { w: 6, h: 10, broken: true, fluted: true, col: 0xf0ece4, seed: i });
    });
    if (tiles.length > 1 && !tiles[0].alone) { const t = tiles[0]; P.drum(vol, t.x + 1, t.z + 13, FY - 2, { len: 13, r: 2, fluted: true, moss: true, col: 0xf0ece4 }); }
  },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 6, 0xc9c2b4);
    P.column(ctx.vol, cx, cz, FY, { w: 4, h: 9, fluted: true, col: 0xf0ece4 });
    P.fireBowl(ctx.vol, cx, cz, FY + 10, { w: 6, fire: [0xfff8d8, 0xffd87a, 0xffa84a], bowl: 0xd8b04a });
    ctx.lights.push({ x: cx, y: FY + 14, z: cz, color: 0xffd87a, intensity: 20, dist: 70 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 22, 13, 'N', (x, z, s, i, g) => i % 3 === 2 ? P.cypress(vol, x, z, g, { h: 18 + (i % 2) * 4 }) : P.column(vol, x, z, g, { w: 6, h: 12 + (i % 3) * 5, fluted: true, broken: i % 2 === 0, col: 0xf0ece4, seed: i }));
    decorate(ctx, 28, 13, 'WE', (x, z, s, i, g) => i % 3 === 0 ? P.olive(vol, x, z, g, { seed: i }) : i % 3 === 1 ? P.drum(vol, x - 5, z, g, { len: 10, r: 3, fluted: true, col: 0xf0ece4 }) : P.amphora(vol, x, z, g, { col: 0xc9784a }));
    decorate(ctx, 20, 8, 'S', (x, z, s, i, g) => P.flowers(vol, x, z, g, { R: 3, seed: i }));
  },
  kit: [
    { label: 'Marble fire bowl (lamp)', build: (ctx, x, z) => BIOMES[7].lamp(ctx, x, z) },
    { label: 'Fluted column', build: (ctx, x, z, g) => P.column(ctx.vol, x, z, g, { w: 6, h: 16, fluted: true, col: 0xf0ece4 }) },
    { label: 'Olive tree', build: (ctx, x, z, g) => P.olive(ctx.vol, x, z, g) },
    { label: 'Cypress', build: (ctx, x, z, g) => P.cypress(ctx.vol, x, z, g, { h: 18 }) },
    { label: 'Fallen drum', build: (ctx, x, z, g) => P.drum(ctx.vol, x - 6, z, g, { len: 12, r: 3, fluted: true, col: 0xf0ece4 }) },
    { label: 'Poppies', build: (ctx, x, z, g) => P.flowers(ctx.vol, x, z, g, { R: 4 }) },
  ],
  spill(ctx, x, z, d) { const n = vnoise(x, z, 4, ctx.seed + 4); return n > 0.55 + d * 0.045 ? (hash(x, 9, z) < 0.12 ? 0xd8342c : jit(0x6f9a48, 0.08, hash(x, 2, z))) : -1; },
});

// ---------------------------------------------------------------- 8 Underworld
BIOMES.push({
  id: 'underworld', name: 'Underworld', blurb: 'Black rock, teal fire and the river Styx glowing in the cracks.', unlocks: 'Teleporter',
  wall: 0xb3aea4, cap: 0xc9c4b8, post: 0xa39e94, floorA: 0x4a4c53, floorB: 0x3c3e44, under: 0x2a2b30, plinth: 0x1f1e22, path: 0x3a5a58, stair: 0x4a4c53,
  bg: 0x05090a, vignette: 'rgba(2,6,7,0.92)', sun: { color: 0xc8dcff, intensity: 1.1, dir: [-0.5, 1.4, -0.3] }, hemi: [0x8fb8c0, 0x0a1414, 1.0],
  level: { W: 6, H: 6, seed: 909, entrance: { side: 'W', idx: 0 }, exit: { side: 'E', idx: 5 }, blocked: [[5, 2], [5, 3], [2, 5], [3, 5]], features: { o: 2, c: 2 }, gates: 1, medusa: 1, loops: 0.5 }, entranceStyle: 'arch',
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z) => {
      const f = fbm(x, z, 12, seed), river = Math.abs(f - 0.5) < 0.035;
      if (river) { fill(vol, x, z, 0, FY - 8, 0x101012); const hot = hash(x, 1, z) < 0.04; vol.set(x, FY - 7, z, hot ? 0x4ff0d8 : jit(0x0f5e58, 0.08, hash(x, 2, z)), hot ? 1 : 2, 4); return; }
      const top = FY - 4 + Math.round(vnoise(x, z, 6, seed + 1) * 2);
      fill(vol, x, z, 0, top, (y) => jit(y === top ? 0x26252a : 0x1a191d, 0.12, hash(x >> 1, y, z >> 1, seed)));
    });
  },
  blocker(ctx, x, z, d) { STYX_PIT(ctx, x, z, d); },
  blockerProps(ctx, tiles) { for (const t of tiles) ctx.lights.push({ x: t.x + 8, y: FY - 3, z: t.z + 8, color: 0x2fe0c8, intensity: 10, dist: 40 }); },
  lamp(ctx, cx, cz) {
    P.lampPedestal(ctx, cx, cz, 6, 0x26252a);
    ctx.vol.box(cx - 1, FY + 1, cz - 1, 2, 5, 2, 0x1a191d);
    P.fireBowl(ctx.vol, cx, cz, FY + 6, { w: 8, fire: [0xd8fff8, 0x4ff0d8, 0x0f9a8a], bowl: 0x2e3036 });
    ctx.lights.push({ x: cx, y: FY + 11, z: cz, color: 0x4ff0d8, intensity: 26, dist: 80 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 20, 13, 'N', (x, z, s, i, g) => i % 2 ? P.stalagmite(vol, x, z, g, { h: 12 + (i % 3) * 4, r: 3 }) : P.shard(vol, x, z, g, { h: 11, w: 3, tilt: [0.15, 0], col: 0x101014, edge: 0x2fe0c8, em: 1, emEdgeOnly: true }));
    decorate(ctx, 24, 12, 'WE', (x, z, s, i, g) => i % 2 ? P.stalagmite(vol, x, z, g, { h: 7 + (i % 3) * 2 }) : P.shard(vol, x, z, g, { h: 8, w: 3, tilt: [-0.15, 0.1], col: 0x101014, edge: 0x2fe0c8, em: 1, emEdgeOnly: true }));
    decorate(ctx, 22, 8, 'S', (x, z, s, i, g) => P.stalagmite(vol, x, z, g, { h: 4, r: 2 }));
  },
  kit: [
    { label: 'Teal brazier (lamp)', build: (ctx, x, z) => BIOMES[8].lamp(ctx, x, z) },
    { label: 'Stalagmites', build: (ctx, x, z, g) => { P.stalagmite(ctx.vol, x, z, g, { h: 14, r: 3 }); P.stalagmite(ctx.vol, x + 4, z + 2, g, { h: 7, r: 2 }); } },
    { label: 'Obsidian with teal veins', build: (ctx, x, z, g) => { P.shard(ctx.vol, x, z, g, { h: 13, w: 4, col: 0x101014, edge: 0x2fe0c8, em: 1, emEdgeOnly: true }); P.shard(ctx.vol, x - 3, z + 2, g, { h: 7, w: 2, tilt: [-0.2, 0], col: 0x101014, edge: 0x2fe0c8, em: 1, emEdgeOnly: true }); } },
    { label: 'Styx pool', build: (ctx, x, z, g) => { for (let dz = -5; dz < 5; dz++) for (let dx = -6; dx < 6; dx++) if (dx * dx / 36 + dz * dz / 25 < 1) ctx.vol.set(x + dx, g, z + dz, hash(dx, 1, dz) < 0.15 ? 0x4ff0d8 : 0x137a70, hash(dx, 1, dz) < 0.15 ? 1 : 2); } },
  ],
  spill(ctx, x, z, d) { const n = vnoise(x, z, 3, ctx.seed + 4); return n > 0.62 + d * 0.05 ? jit(0x1a191d, 0.12, hash(x, 4, z)) : -1; },
});
const STYX_PIT = pit({ tag: 4, level: FY - 7, rock: 0x1a191d, slope: 1.6,
  lip: (ctx, x, z) => jit(0x3c3e44, 0.06, hash(x, 1, z)),
  liquid: (ctx, x, z) => { const f = fbm(x * 1.3, z, 6, ctx.seed + 3); return f > 0.74 && hash(x, 2, z) < 0.4 ? [0x4ff0d8, 1] : [jit(f > 0.5 ? 0x0f5e58 : 0x0a3e3c, 0.05, hash(x, 1, z)), 2]; } });

// ---------------------------------------------------------------- 9 Sky Terraces
BIOMES.push({
  id: 'sky', name: 'Sky Terraces', blurb: 'A marble terrace floating above the clouds. Blocked tiles drop away into open sky.', unlocks: 'Remix',
  wall: 0xf4f2ee, cap: 0xe6c66a, post: 0xe6e2da, floorA: 0xd2d8e4, floorB: 0xbcc4d4, under: 0xa8a090, plinth: 0xc8c2b4, path: 0xe6dcc0, stair: 0xd8d2c4,
  bg: 0x8fb4de, vignette: 'rgba(80,110,160,0.55)', sun: { color: 0xfff8ec, intensity: 1.45, dir: [-0.5, 1.4, -0.3] }, hemi: [0xdce8ff, 0x8a8aa8, 1.1],
  plinthBottom: FY - 7, kitKeepGround: true,
  level: { W: 6, H: 6, seed: 1010, entrance: { side: 'N', idx: 3 }, exit: { side: 'W', idx: 1 }, blocked: [[5, 5], [4, 5], [5, 4], [0, 0]], features: { p: 1, o: 2 }, loops: 0.55 }, entranceStyle: 'stair',
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z) => {
      const c = fbm(x, z, 18, seed) * 0.7 + vnoise(x, z, 6, seed + 3) * 0.3;
      if (c > 0.34) {
        const h = Math.min(7, Math.round(Math.sqrt(c - 0.34) * 11));
        for (let y = 0; y <= h; y++) vol.set(x, y, z, cloudCol(h - y));
      }
    });
  },
  // the floating island under the terrace
  underside(ctx) {
    const { vol, px0, px1, pz0, pz1, seed } = ctx;
    for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) {
      const din = Math.min(x - px0, px1 - 1 - x, z - pz0, pz1 - 1 - z);
      const hang = Math.min(16, Math.round(din * 0.55 + fbm(x, z, 6, seed) * 5));
      for (let y = FY - 8; y > FY - 8 - hang && y >= 0; y--) vol.set(x, y, z, jit(y > FY - 11 ? 0x9a8f80 : 0x7a6f62, 0.08, hash(x >> 1, y >> 1, z >> 1)));
    }
  },
  blocker(ctx, x, z, d) { SKY_VOID(ctx, x, z, d); },
  // a cloud bank under each path in or out, so Theseus has something to walk on
  corridorBase(ctx, f, d, a, k) {
    const mid = (d.span0 + d.span1 - 1) / 2, dk = Math.max(0, Math.abs(k - mid) - 6);
    const top = Math.round(FY - 2 - dk * 1.3 + (vnoise(a, k, 3, ctx.seed) - 0.5) * 2);
    for (let y = Math.max(0, top - 7); y <= top; y++) f.put(ctx.vol, a, k, y, cloudCol(top - y));
  },
  lamp(ctx, cx, cz) {
    const { vol } = ctx;
    vol.clearBox(cx - 5, 0, cz - 5, 10, 60, 10);
    vol.box(cx - 3, FY - 6, cz - 3, 6, 6, 6, (x, y, z) => jit(0x9a8f80, 0.08, hash(x, y, z)));
    vol.box(cx - 3, FY, cz - 3, 6, 1, 6, 0xf4f2ee);
    P.column(vol, cx, cz, FY, { w: 4, h: 6, fluted: true, col: 0xf4f2ee, cap: 0xe6c66a });
    for (let dy = -3; dy < 3; dy++) for (let dz = -3; dz < 3; dz++) for (let dx = -3; dx < 3; dx++) {
      const r = Math.hypot(dx + 0.5, dy + 0.5, dz + 0.5); if (r < 2.9) vol.set(cx + dx, FY + 13 + dy, cz + dz, r < 1.8 ? 0xffffff : 0xcff4ff, 1);
    }
    ctx.lights.push({ x: cx, y: FY + 13, z: cz, color: 0xcff4ff, intensity: 22, dist: 75 });
  },
  decor(ctx) {
    const { vol } = ctx;
    decorate(ctx, 34, 14, 'NWE', (x, z, s, i) => {
      vol.clearBox(x - 7, 0, z - 7, 14, 40, 14);
      const y0 = FY - 5 - (i % 3) * 2;
      for (let dz = -5; dz < 5; dz++) for (let dx = -5; dx < 5; dx++) for (let k = 0; k < 5 - Math.max(Math.abs(dx + 0.5), Math.abs(dz + 0.5)) * 0.8; k++) vol.set(x + dx, y0 - k, z + dz, k === 0 ? 0xf4f2ee : jit(0x9a8f80, 0.08, hash(dx, k, dz)));
      if (i % 2 === 0) P.column(vol, x, z, y0, { w: 4, h: 8 + (i % 3) * 3, fluted: true, broken: i % 4 === 0, col: 0xf4f2ee, cap: 0xe6c66a, seed: i });
    });
    decorate(ctx, 30, 10, 'S', (x, z, s, i) => P.cloud(vol, x, FY - 8, z, { R: 4, n: 4, seed: i }));
  },
  kit: [
    { label: 'Floating orb (lamp)', build: (ctx, x, z) => BIOMES[9].lamp(ctx, x, z) },
    { label: 'Gilded column', build: (ctx, x, z, g) => P.column(ctx.vol, x, z, g, { w: 6, h: 14, fluted: true, col: 0xf4f2ee, cap: 0xe6c66a }) },
    { label: 'Cloud', build: (ctx, x, z, g) => P.cloud(ctx.vol, x, g + 4, z, { R: 5, n: 5 }) },
    { label: 'Banner', build: (ctx, x, z, g) => P.banner(ctx.vol, x, z, g, { col: 0x3a6ab8, trim: 0xe6c66a }) },
  ],
  spill(ctx, x, z, d) { return -1; },
});
const cloudCol = (fromTop) => fromTop === 0 ? 0xfbfbff : fromTop === 1 ? 0xf0eefa : fromTop < 4 ? 0xe2dcf0 : 0xcfc6e2;
const SKY_VOID = pit({ level: -1, floor: FY - 7, slope: 1.2,
  wall: (ctx, x, y, z) => jit(y > FY - 4 ? 0xc8c2b4 : 0x9a8f80, 0.06, hash(x >> 1, y, z >> 1)),
  lip: (ctx, x, z) => jit(0xe6e2da, 0.04, hash(x, 1, z)),
  liquid: null });

// ---------------------------------------------------------------- 10 Minotaur's Sanctum
// Round 3: the board stands on a thin ledge over an abyss. Far below is a sea of blood-red
// magma; black spires rise out of it. Iron spike fences, rune obelisks and cages on the ledge.
const SANCTUM_MAGMA = (x, z, seed) => {
  const f = fbm(x * 1.2, z, 9, seed + 3);
  return f > 0.7 && hash(x, 2, z) < 0.55 ? [0xff2a10, 1] : [jit(f > 0.5 ? 0x7a0c06 : 0x4a0604, 0.08, hash(x, 1, z)), 2];
};
BIOMES.push({
  id: 'sanctum', name: "Minotaur's Sanctum", blurb: 'The final remix: a black altar of a maze on a ledge over a blood-red abyss.', unlocks: 'Remix',
  wall: 0xbfb2a0, cap: 0xe2d8c6, post: 0xb0a290, floorA: 0x4e3e3c, floorB: 0x3e302e, under: 0x221818, plinth: 0x1c1414, path: 0x3a2a2a, doorGlow: 0xff3a1a,
  bg: 0x060101, vignette: 'rgba(10,0,0,0.95)', sun: { color: 0xd8c8e0, intensity: 1.25, dir: [-0.5, 1.4, -0.3] }, hemi: [0xa86058, 0x200404, 1.0],
  level: { W: 7, H: 7, seed: 1111, entrance: { side: 'W', idx: 5 }, exit: { side: 'N', idx: 3 }, blocked: [[3, 3], [6, 0], [6, 1]], features: { '^': 3, c: 1, o: 2 }, gates: 1, medusa: 1, groove: [1, 4, 3], loops: 0.45 },
  floorDetail(ctx, x, z, lx, lz, col) { return Math.abs(fbm(x, z, 7, ctx.seed + 5) - 0.5) < 0.018 ? 0x8a1a10 : col; },
  terrain(ctx) {
    const { vol, seed } = ctx;
    forMargin(ctx, (x, z, d) => {
      const ledge = d < 4 + vnoise(x, z, 5, seed) * 6;
      if (ledge) {
        const top = FY - 3 + Math.round(vnoise(x, z, 4, seed + 2) * 1.5);
        for (let y = 0; y <= top; y++) vol.set(x, y, z, jit(y === top ? 0x2a1e1e : shade(0x1c1414, 0.5 + y / (FY * 2)), 0.12, hash(x >> 1, y, z >> 1, seed)));
        if (hash(x, 5, z, seed) < 0.02) vol.set(x, top, z, 0xd8301a, 1);
        return;
      }
      const [c, em] = SANCTUM_MAGMA(x, z, seed); vol.set(x, 0, z, c, em, 5);
      const sp = fbm(x, z, 6, seed + 9);
      if (sp > 0.7) { const h = Math.round((sp - 0.7) * 40); for (let y = 1; y <= h; y++) vol.set(x, y, z, jit(0x141010, 0.15, hash(x, y, z))); }
    });
  },
  blocker(ctx, x, z, d) { SANCTUM_PIT(ctx, x, z, d); },
  blockerProps(ctx, tiles) {
    for (const t of tiles) {
      ctx.lights.push({ x: t.x + 8, y: 3, z: t.z + 8, color: 0xff2a10, intensity: 14, dist: 40 });
      if (t.alone) for (const [ox, oz] of [[4, 4], [11, 4], [4, 11], [11, 11]]) P.shard(ctx.vol, t.x + ox, t.z + oz, 1, { h: 9, w: 2, col: 0x141010, edge: 0x3a2a2a });
    }
  },
  lamp(ctx, cx, cz) {
    const { vol } = ctx;
    P.lampPedestal(ctx, cx, cz, 6, 0x1c1414);
    for (const [dx, dz] of [[-2, -2], [1, -2], [-1, 1]]) for (let k = 0; k < 10; k++) vol.set(cx + dx + Math.round((dx < 0 ? 1 : -1) * k / 6), FY + 1 + k, cz + dz + Math.round((dz < 0 ? 1 : -1) * k / 6), 0x2a2a30);
    for (const [dx, dz] of [[-4, -4], [3, -4], [-4, 3], [3, 3]]) vol.box(cx + dx, FY + 1, cz + dz, 1, 3, 1, 0x8a8f98);
    P.fireBowl(vol, cx, cz, FY + 11, { w: 6, fire: [0xffd8b8, 0xff3a1a, 0x8a0a04], bowl: 0x1a1a1e });
    ctx.lights.push({ x: cx, y: FY + 15, z: cz, color: 0xff3a1a, intensity: 26, dist: 80 });
  },
  decor(ctx) {
    const { vol } = ctx;
    const onLedge = (x, z) => ctx.ground(x, z) >= FY - 4;
    decorate(ctx, 22, 7, 'N', (x, z, s, i, g) => { if (!onLedge(x, z)) return; i % 3 === 0 ? P.obelisk(vol, x, z, g, { h: 16, col: 0x1e1818, rune: 0xff2a10 }) : i % 3 === 1 ? P.cage(vol, x, z, g) : P.hornTotem(vol, x, z, g); });
    decorate(ctx, 20, 7, 'WE', (x, z, s, i, g) => { if (onLedge(x, z)) i % 2 ? P.spikeFence(vol, x, z, g, { L: 10 }) : P.chainPost(vol, x, z, g); });
    decorate(ctx, 18, 6, 'S', (x, z, s, i, g) => { if (onLedge(x, z)) P.spikeFence(vol, x, z, g, { L: 12 }); });
  },
  kit: [
    { label: 'Spiked tripod brazier (lamp)', build: (ctx, x, z) => BIOMES[10].lamp(ctx, x, z) },
    { label: 'Rune obelisk', build: (ctx, x, z, g) => P.obelisk(ctx.vol, x, z, g, { h: 16, col: 0x1e1818, rune: 0xff2a10 }) },
    { label: 'Horned totem', build: (ctx, x, z, g) => P.hornTotem(ctx.vol, x, z, g) },
    { label: 'Hanging cage', build: (ctx, x, z, g) => P.cage(ctx.vol, x - 3, z, g) },
  ],
  spill(ctx, x, z, d) { const n = vnoise(x, z, 3, ctx.seed + 4); return n > 0.64 + d * 0.05 ? (hash(x, 3, z) < 0.1 ? 0x8a1a10 : jit(0x1c1414, 0.12, hash(x, 4, z))) : -1; },
});
const SANCTUM_PIT = pit({ tag: 5, level: 0, slope: 2.8,
  wall: (ctx, x, y, z) => jit(shade(0x3a2020, 0.2 + 0.8 * Math.pow(y / FY, 1.5)), 0.1, hash(x >> 1, y >> 1, z >> 1, ctx.seed)),
  lip: (ctx, x, z) => jit(0x3a2e2e, 0.06, hash(x, 1, z)),
  liquid: (ctx, x, z) => SANCTUM_MAGMA(x, z, ctx.seed) });

// ---------------------------------------------------------------- door study scenes use the Stone Labyrinth look
export const DOOR_STUDIES = [
  { title: 'Entrance, gate open', note: 'A flat corridor at board height, gateposts with cyan lantern caps, and the portcullis sunk in slots in the floor.', side: 'W', gate: 'open' },
  { title: 'Entrance, gate closed', note: 'Once Theseus is on the board, spiked bars rise out of the slots behind him and stay up for the rest of the level.', side: 'W', gate: 'closed' },
  { title: 'Entrance, animated', note: 'Theseus hops in from off screen, then the bars shoot up out of the floor behind him.', side: 'E', anim: 'enter' },
  { title: 'Exit, finish line', note: 'A faint checkerboard on the exit tile and gold lanterns on the gateposts. No glow on the floor.', side: 'E', exit: true },
  { title: 'Exit, animated', note: 'Theseus hops onto the finish tile, then scoots off along the corridor and out of frame.', side: 'E', exit: true, anim: 'exit' },
];

// ---------------------------------------------------------------- round 3 props
// More props per biome, shown on each biome's prop shelf with the round 2 kit.
const it = (label, build) => ({ label, build });
export const EXTRA_PROPS = {
  shore: [
    it('Wrecked rowboat', (c, x, z, g) => P.boat(c.vol, x, z, g, { broken: true, oar: true })),
    it('Anchor and rope', (c, x, z, g) => P.anchor(c.vol, x, z, g)),
    it('Broken mast', (c, x, z, g) => P.mast(c.vol, x, z, g)),
    it('Shells and starfish', (c, x, z, g) => P.shells(c.vol, x, z, g)),
    it('Fishing net', (c, x, z, g) => P.netPost(c.vol, x, z, g)),
    it('Barnacled rock', (c, x, z, g) => P.boulder(c.vol, x, z, g, { R: 4, col: 0x5a5650, top: 0xe8e0d0 })),
  ],
  stone: [
    it('Well', (c, x, z, g) => P.well(c.vol, x, z, g)),
    it('Obelisk', (c, x, z, g) => P.obelisk(c.vol, x, z, g, { h: 15 })),
    it('Stone bench', (c, x, z, g) => P.bench(c.vol, x, z, g)),
    it('Urns', (c, x, z, g) => P.urns(c.vol, x, z, g)),
    it('Broken arch', (c, x, z, g) => P.arch(c.vol, x, z, g, { col: 0x9a9488, broken: true })),
  ],
  forest: [
    it('Fallen log', (c, x, z, g) => P.log(c.vol, x, z, g)),
    it('Mossy boulder', (c, x, z, g) => P.boulder(c.vol, x, z, g, { R: 4, col: 0x6a6a62, top: 0x5f8a3e })),
    it('Berry bush', (c, x, z, g) => P.berryBush(c.vol, x, z, g)),
    it('Fairy ring', (c, x, z, g) => P.fairyRing(c.vol, x, z, g)),
    it('Dead tree', (c, x, z, g) => P.deadTree(c.vol, x, z, g, { col: 0x3a3028 })),
  ],
  temple: [
    it('Stepping stones', (c, x, z, g) => P.steppingStones(c.vol, x, z, g)),
    it('Sunken capital', (c, x, z, g) => P.capital(c.vol, x, z, g)),
    it('Lotus', (c, x, z, g) => P.lotus(c.vol, x, z, g)),
    it('Mossy arch', (c, x, z, g) => P.arch(c.vol, x, z, g, { col: 0xa9b39c })),
  ],
  volcano: [
    it('Magma rock', (c, x, z, g) => P.magmaRock(c.vol, x, z, g)),
    it('Sulfur crystals', (c, x, z, g) => P.sulfur(c.vol, x, z, g)),
    it('Ash mound', (c, x, z, g) => P.ashMound(c.vol, x, z, g)),
    it('Burnt tree', (c, x, z, g) => P.deadTree(c.vol, x, z, g, { col: 0x1a1616 })),
    it('Fire geyser', (c, x, z, g) => { P.geyser(c.vol, x, z, g); dyn(c, { kind: 'burst', x, y: g + 3, z, every: 1.6 }); }),
  ],
  frozen: [
    it('Frozen tree', (c, x, z, g) => P.frozenTree(c.vol, x, z, g)),
    it('Icicle rock', (c, x, z, g) => P.icicleRock(c.vol, x, z, g)),
    it('Snow drift and stakes', (c, x, z, g) => P.drift(c.vol, x, z, g)),
    it('Ice arch', (c, x, z, g) => P.arch(c.vol, x, z, g, { col: 0x9fdcf5 })),
    it('Ice boulder', (c, x, z, g) => P.boulder(c.vol, x, z, g, { R: 4, col: 0x8fc6e0, top: 0xf2f6fc })),
  ],
  workshop: [
    it('Furnace', (c, x, z, g) => { P.furnace(c.vol, x, z, g); dyn(c, { kind: 'smoke', x: x - 1, y: g + 18, z: z - 1 }); dyn(c, { kind: 'sparks', x, y: g + 4, z: z + 5 }); }),
    it('Workbench', (c, x, z, g) => P.workbench(c.vol, x, z, g)),
    it('Chain hoist', (c, x, z, g) => P.hoist(c.vol, x, z, g)),
    it('Gear pile', (c, x, z, g) => P.gearPile(c.vol, x, z, g)),
    it('Barrel', (c, x, z, g) => P.barrel(c.vol, x, z, g, { col: 0x7a5a3a })),
  ],
  marble: [
    it('Fountain', (c, x, z, g) => { P.fountain(c.vol, x, z, g); dyn(c, { kind: 'spray', x, y: g + 9, z }); }),
    it('Marble bench', (c, x, z, g) => P.bench(c.vol, x, z, g, { col: 0xf0ece4 })),
    it('Laurel hedge', (c, x, z, g) => P.hedge(c.vol, x, z, g)),
    it('Broken pediment', (c, x, z, g) => P.pediment(c.vol, x, z, g)),
    it('Painted vase', (c, x, z, g) => P.vase(c.vol, x, z, g)),
  ],
  underworld: [
    it("Ferryman's boat", (c, x, z, g) => P.boat(c.vol, x, z, g, { col: 0x2a2a30, rim: 0x1a1a1e })),
    it('Soul wisps', (c, x, z, g) => P.wisps(c.vol, x, z, g)),
    it('Black tree', (c, x, z, g) => P.blackTree(c.vol, x, z, g)),
    it('Chained posts', (c, x, z, g) => P.chainPost(c.vol, x, z, g)),
  ],
  sky: [
    it('Floating islet', (c, x, z, g) => P.islet(c.vol, x, g + 9, z, { tree: true })),
    it('Sundial', (c, x, z, g) => P.sundial(c.vol, x, z, g)),
    it('Marble arch', (c, x, z, g) => P.arch(c.vol, x, z, g, { col: 0xf4f2ee })),
    it('Gold urn', (c, x, z, g) => P.amphora(c.vol, x, z, g, { col: 0xe6c66a, band: 0xf4f2ee })),
  ],
  sanctum: [
    it('Spike fence', (c, x, z, g) => P.spikeFence(c.vol, x, z, g)),
    it('Chained posts', (c, x, z, g) => P.chainPost(c.vol, x, z, g)),
    it('Blood basin', (c, x, z, g) => P.bloodBasin(c.vol, x, z, g)),
    it('War banner', (c, x, z, g) => P.banner(c.vol, x, z, g, { col: 0x6a0a06, trim: 0x2a2a30, emblem: 0xb8a890 })),
    it('Black spire', (c, x, z, g) => P.shard(c.vol, x, z, g, { h: 16, w: 4, col: 0x141010, edge: 0x3a2a2a })),
  ],
};
