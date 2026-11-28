// Page 4 prop library. Every prop is built from unit voxels; (cx, cz) is a footprint center,
// g is the ground height the prop stands on (its first voxel goes at g + 1).
import { FY, hash, fbm, shade, jit, pick, rng } from './p4-engine.js';

const disc = (r, f) => { const R = Math.ceil(r) + 1; for (let dz = -R; dz < R; dz++) for (let dx = -R; dx < R; dx++) { const fx = dx + 0.5, fz = dz + 0.5; if (fx * fx + fz * fz <= r * r) f(dx, dz, Math.hypot(fx, fz)); } };

export function column(vol, cx, cz, g, o = {}) {
  const w = o.w ?? 6, h = o.h ?? 14, r0 = w / 2, seed = o.seed ?? 1;
  const shaft = o.col ?? 0xd8d2c4, cap = o.cap ?? shade(shaft, 1.06), base = o.base ?? shade(shaft, 0.9);
  for (let y = 1; y <= h; y++) {
    const yy = g + y, isBase = y <= 2, isCap = !o.broken && y > h - 2;
    for (let dz = -r0 - 1; dz < r0 + 1; dz++) for (let dx = -r0 - 1; dx < r0 + 1; dx++) {
      const fx = dx + 0.5, fz = dz + 0.5;
      if (!(isBase || isCap) && fx * fx + fz * fz > r0 * r0 + 0.6) continue;
      const x = cx + dx, z = cz + dz;
      if (o.broken && y > h - 4 && hash(x, yy, z, seed) < (y - (h - 4)) * 0.3) continue;
      let col = isBase ? base : isCap ? cap : shaft;
      if (!isBase && !isCap && o.fluted && Math.floor((Math.atan2(fz, fx) + Math.PI) / (Math.PI / 6)) % 2) col = shade(col, 0.86);
      if (o.moss && hash(x, yy, z, seed + 1) < 0.22 * (1 - y / h) + (y < 4 ? 0.25 : 0)) col = jit(0x5f8a3e, 0.12, hash(x, yy, z));
      if (o.snow && (y === h || (isCap && y === h))) col = 0xf2f6fc;
      vol.set(x, yy, z, jit(col, 0.04, hash(x, yy, z, seed)));
    }
  }
  return g + h;
}

// a column lying on its side
export function drum(vol, x0, z0, g, o = {}) {
  const r = o.r ?? 3, len = o.len ?? 10, col = o.col ?? 0xd8d2c4, axis = o.axis ?? 'x', seed = o.seed ?? 1;
  for (let a = 0; a < len; a++) for (let dy = -r; dy < r; dy++) for (let dk = -r; dk < r; dk++) {
    const fy = dy + 0.5, fk = dk + 0.5;
    if (fy * fy + fk * fk > r * r + 0.5) continue;
    if ((a === 0 || a === len - 1) && hash(a, dy, dk, seed) < 0.25) continue;
    const x = axis === 'x' ? x0 + a : x0 + dk, z = axis === 'x' ? z0 + dk : z0 + a, y = g + 1 + dy + r;
    let c = col;
    if (o.fluted && Math.floor((Math.atan2(fy, fk) + Math.PI) / (Math.PI / 6)) % 2) c = shade(c, 0.86);
    if (a === 0 || a === len - 1) c = shade(c, 1.05);
    if (o.moss && fy > r * 0.4 && hash(x, y, z, seed) < 0.35) c = jit(0x6a9a42, 0.12, hash(x, y, z));
    vol.set(x, y, z, jit(c, 0.04, hash(x, y, z, seed)));
  }
}

export function amphora(vol, cx, cz, g, o = {}) {
  const prof = o.prof ?? [1.5, 2.3, 2.9, 3.1, 2.9, 2.4, 1.6, 1.1, 1.1, 1.7];
  const col = o.col ?? 0xb8643a, band = o.band ?? 0x2b1a12;
  prof.forEach((r, i) => disc(r, (dx, dz) => {
    const y = g + 1 + i, isBand = i === 4 || (i === 2 && (dx + dz) % 2 === 0);
    vol.set(cx + dx, y, cz + dz, isBand ? band : jit(col, 0.05, hash(dx, y, dz)));
  }));
  for (const s of [-1, 1]) { vol.set(cx + (s > 0 ? 2 : -3), g + 8, cz, col); vol.set(cx + (s > 0 ? 2 : -3), g + 7, cz, col); }
  if (o.tipped) { /* reserved */ }
}

export function rubble(vol, cx, cz, o = {}) {
  const r = rng(o.seed ?? 5), n = o.n ?? 6, R = o.R ?? 5, pal = o.pal ?? [0x8a8478, 0x6d685f, 0xb7ad97];
  for (let i = 0; i < n; i++) {
    const s = (o.min ?? 2) + Math.floor(r() * ((o.max ?? 4) - (o.min ?? 2) + 1));
    const x = Math.round(cx + (r() - 0.5) * 2 * R), z = Math.round(cz + (r() - 0.5) * 2 * R);
    const y = vol.top(x + (s >> 1), z + (s >> 1)) + 1;
    const c = pick(pal, r());
    vol.box(x, y, z, s, Math.max(1, s - 1 - Math.floor(r() * 2)), s, (xx, yy, zz) => jit(c, 0.06, hash(xx, yy, zz)));
  }
}

// a deciduous tree: trunk with root flare and a canopy of overlapping blobs, lit from above
export function tree(vol, cx, cz, g, o = {}) {
  const th = o.trunkH ?? 8, tw = o.trunkW ?? 2, seed = o.seed ?? 1, R = o.R ?? 6;
  const trunk = o.trunk ?? 0x5b3d24, leaves = o.leaves ?? [0x24501f, 0x346c29, 0x4f8c36, 0x6aa848];
  const x0 = cx - (tw >> 1), z0 = cz - (tw >> 1);
  vol.box(x0, g + 1, z0, tw, th, tw, (x, y, z) => jit(trunk, 0.1, hash(x >> 1, y, z, seed)));
  for (const [dx, dz] of [[-1, 0], [tw, 0], [0, -1], [0, tw], [-1, tw - 1], [tw, tw - 1]]) if (hash(dx, dz, 3, seed) > 0.35) vol.set(x0 + dx, g + 1, z0 + dz, shade(trunk, 0.85));
  const top = g + 1 + th;
  const blobs = o.blobs ?? [[0, 0, 0, R], [R * 0.55, -1.5, R * 0.2, R * 0.72], [-R * 0.55, -1.2, -R * 0.1, R * 0.7], [R * 0.1, -1, R * 0.55, R * 0.66], [0, 1.6, -R * 0.2, R * 0.6]];
  for (const [bx, by, bz, br] of blobs) {
    const ccx = cx + bx, ccy = top + R * 0.45 + by, ccz = cz + bz, B = Math.ceil(br) + 1;
    for (let y = Math.floor(ccy - B); y <= ccy + B; y++) for (let z = Math.floor(ccz - B); z <= ccz + B; z++) for (let x = Math.floor(ccx - B); x <= ccx + B; x++) {
      const dx = x + 0.5 - ccx, dy = (y + 0.5 - ccy) * 1.3, dz = z + 0.5 - ccz;
      const r = Math.sqrt(dx * dx + dy * dy + dz * dz);
      if (r > br - hash(x, y, z, seed) * 1.4) continue;
      const t = (dy / 1.3) / br + (hash(x >> 1, y >> 1, z >> 1, seed + 4) - 0.5) * 0.5;
      const c = t > 0.45 ? leaves[3] : t > 0.05 ? leaves[2] : t > -0.4 ? leaves[1] : leaves[0];
      vol.set(x, y, z, jit(c, 0.06, hash(x, y, z, seed + 9)));
    }
  }
  if (o.fruit) for (let k = 0; k < 6; k++) { const a = hash(k, 1, seed) * 6.28; vol.set(Math.round(cx + Math.cos(a) * R * 0.8), Math.round(top + R * 0.3), Math.round(cz + Math.sin(a) * R * 0.8), o.fruit); }
}

export function pine(vol, cx, cz, g, o = {}) {
  const tiers = o.tiers ?? 4, R = o.R ?? 6, seed = o.seed ?? 1, col = o.col ?? 0x24462a, col2 = o.col2 ?? 0x31593a;
  vol.box(cx - 1, g + 1, cz - 1, 2, 4, 2, 0x4a3322);
  let y = g + 4;
  for (let i = 0; i < tiers; i++) {
    const r0 = R * (1 - i / (tiers + 0.5)) + 0.5;
    for (let ty = 0; ty < 4; ty++) {
      const rr = r0 * (1 - ty / 4.6);
      disc(rr, (dx, dz, d) => {
        const x = cx + dx, z = cz + dz, edge = d > rr - 1.2;
        let c = jit(edge ? col2 : col, 0.07, hash(x, y + ty, z, seed));
        if (o.snow && ty >= 2 && (hash(x, y + ty, z, seed + 2) < 0.75)) c = jit(0xf2f6fc, 0.02, hash(x, y, z));
        vol.set(x, y + ty, z, c);
      });
    }
    y += 3;
  }
  vol.box(cx - 1, y, cz - 1, 2, 2, 2, o.snow ? 0xf2f6fc : col2);
}

export function olive(vol, cx, cz, g, o = {}) {
  const seed = o.seed ?? 1;
  let x = cx, z = cz;
  for (let y = g + 1; y < g + 8; y++) {
    vol.box(x - 1, y, z - 1, 2, 1, 2, jit(0x6b5a48, 0.12, hash(x, y, z, seed)));
    if (hash(y, 1, seed) > 0.6) x += hash(y, 2, seed) > 0.5 ? 1 : -1;
    if (hash(y, 3, seed) > 0.65) z += hash(y, 4, seed) > 0.5 ? 1 : -1;
  }
  tree(vol, x, z, g + 4, { trunkH: 2, trunkW: 2, R: o.R ?? 5.5, seed, trunk: 0x6b5a48, leaves: [0x4f5f3a, 0x6b7d4c, 0x8a9a62, 0xa9b884],
    blobs: [[0, 0, 0, 5.5], [3.5, -1, 1, 4], [-3.5, -1, -1, 4], [0, -0.5, 3, 3.8], [0, -0.5, -3, 3.8]] });
}

export function cypress(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 20, seed = o.seed ?? 1;
  vol.box(cx - 1, g + 1, cz - 1, 2, 2, 2, 0x4a3322);
  for (let y = 0; y < h; y++) {
    const t = y / h, rr = 3.2 * Math.sin(Math.PI * Math.min(1, 0.15 + t * 0.95)) + 0.4;
    disc(rr, (dx, dz, d) => vol.set(cx + dx, g + 3 + y, cz + dz, jit(d > rr - 1 ? 0x2f5a33 : 0x22452a, 0.08, hash(dx, y, dz, seed))));
  }
}

export function palm(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 14, seed = o.seed ?? 1, lx = o.lean?.[0] ?? 1, lz = o.lean?.[1] ?? 0;
  let x = cx, z = cz;
  for (let i = 0; i < h; i++) {
    x = cx + Math.round(lx * Math.pow(i / h, 2) * 5); z = cz + Math.round(lz * Math.pow(i / h, 2) * 5);
    vol.box(x - 1, g + 1 + i, z - 1, 2, 1, 2, i % 2 ? 0x8a6a46 : 0x7a5c3c);
  }
  const ty = g + h;
  vol.box(x - 1, ty - 1, z - 1, 2, 2, 2, 0x5a3c22);
  const dirs = [[1, 0], [-1, 0], [0, 1], [0, -1], [0.7, 0.7], [-0.7, 0.7], [0.7, -0.7], [-0.7, -0.7]];
  dirs.forEach(([dx, dz], k) => {
    const L = 6 + Math.floor(hash(k, 1, seed) * 3);
    for (let s = 1; s <= L; s++) {
      const t = s / L, px = Math.round(x - 0.5 + dx * s), pz = Math.round(z - 0.5 + dz * s), py = ty + 1 - Math.round(t * t * 5) + (s < 3 ? 1 : 0);
      const c = jit(t > 0.6 ? 0x6aa040 : 0x4c8a34, 0.08, hash(px, py, pz));
      vol.set(px, py, pz, c);
      if (s > 1 && s < L - 1) { vol.set(px + (dz !== 0 ? 1 : 0), py, pz + (dx !== 0 ? 1 : 0), shade(c, 0.9)); }
    }
  });
}

export function deadTree(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 12, col = o.col ?? 0x4a4038, seed = o.seed ?? 1;
  vol.box(cx - 1, g + 1, cz - 1, 2, h, 2, (x, y, z) => jit(col, 0.1, hash(x, y, z)));
  for (let k = 0; k < 4; k++) {
    const a = hash(k, 2, seed) * 6.28, y0 = g + 5 + k * 2, L = 3 + Math.floor(hash(k, 3, seed) * 3);
    for (let s = 1; s <= L; s++) vol.set(cx + Math.round(Math.cos(a) * s), y0 + Math.floor(s / 2), cz + Math.round(Math.sin(a) * s), col);
  }
}

export function stump(vol, cx, cz, g, o = {}) {
  disc(o.r ?? 2.6, (dx, dz, d) => { for (let y = 1; y <= (o.h ?? 3); y++) vol.set(cx + dx, g + y, cz + dz, y === (o.h ?? 3) ? (Math.round(d) % 2 ? 0xc49a68 : 0xa87c4c) : jit(0x5b3d24, 0.1, hash(dx, y, dz))); });
}

export function fern(vol, cx, cz, g, o = {}) {
  const c = o.col ?? 0x4f8c36;
  for (const [dx, dz] of [[0, 0], [1, 0], [-1, 0], [0, 1], [0, -1], [2, 1], [-2, -1], [1, -2], [-1, 2]]) vol.set(cx + dx, g + 1 + (Math.abs(dx) + Math.abs(dz) < 2 ? 1 : 0), cz + dz, jit(c, 0.12, hash(dx, dz, cx)));
  vol.set(cx, g + 1, cz, shade(c, 0.8));
}

export function mushroom(vol, cx, cz, g, o = {}) {
  const sh = o.stemH ?? 3, R = o.R ?? 2.5, cap = o.cap ?? 0xc8362f, spot = o.spot ?? 0xfaf5ea, em = o.glow ? 1 : 0;
  const sw = o.stemW ?? 2;
  vol.box(cx - (sw >> 1), g + 1, cz - (sw >> 1), sw, sh, sw, o.stem ?? 0xeee6d6);
  const layers = [R, R - 0.7, R - 1.8];
  layers.forEach((rr, i) => disc(Math.max(0.8, rr), (dx, dz, d) => {
    const isSpot = hash(cx + dx, i, cz + dz) < 0.22 && i > 0;
    const rimGlow = o.glow && i === 0 && d > rr - 1;
    vol.set(cx + dx, g + 1 + sh + i, cz + dz, isSpot ? spot : rimGlow ? o.glowCol : jit(cap, 0.05, hash(dx, i, dz)), isSpot || rimGlow ? em : 0);
  }));
}

// crystal / shard: tapering, optionally tilted, optionally glowing
export function shard(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 10, w = o.w ?? 3, tilt = o.tilt ?? [0, 0], col = o.col ?? 0x9fdcf5, edge = o.edge ?? shade(col, 1.25), em = o.em ?? 0;
  for (let y = 0; y < h; y++) {
    const ww = Math.max(1, Math.round(w * (1 - y / h) + 0.4));
    const ox = Math.round(tilt[0] * y), oz = Math.round(tilt[1] * y);
    for (let a = 0; a < ww; a++) for (let b = 0; b < ww; b++) {
      const x = cx - (ww >> 1) + a + ox, z = cz - (ww >> 1) + b + oz, isEdge = a === 0 || b === ww - 1;
      vol.set(x, g + 1 + y, z, jit(isEdge ? edge : col, 0.04, hash(x, y, z)), (o.emEdgeOnly ? isEdge : true) && em ? em : 0);
    }
  }
}

export function gear(vol, cx, cy, cz, o = {}) {
  const R = o.R ?? 6, teeth = o.teeth ?? 10, thick = o.thick ?? 2, col = o.col ?? 0xb08a3e, axis = o.axis ?? 'y', rot = o.rot ?? 0;
  const B = R + 3;
  for (let a = -B; a < B; a++) for (let b = -B; b < B; b++) {
    const fa = a + 0.5, fb = b + 0.5, r = Math.hypot(fa, fb), ang = Math.atan2(fb, fa) + rot;
    const tooth = r > R && r <= R + 2 && Math.floor(((ang + Math.PI * 4) / (2 * Math.PI)) * teeth * 2) % 2 === 0;
    const rim = r <= R && r > R - 2.2, hub = r <= 2.2;
    const spoke = r <= R - 2 && (Math.abs(fa) < 1.1 || Math.abs(fb) < 1.1);
    if (!(tooth || rim || hub || spoke)) continue;
    const c = hub ? shade(col, 0.6) : tooth ? shade(col, 1.08) : spoke ? shade(col, 0.88) : col;
    for (let t = 0; t < thick; t++) {
      const [x, y, z] = axis === 'y' ? [cx + a, cy + t, cz + b] : axis === 'z' ? [cx + a, cy + b, cz + t] : [cx + t, cy + b, cz + a];
      vol.set(x, y, z, jit(c, 0.05, hash(x, y, z)));
    }
  }
}

export function crate(vol, x0, z0, g, o = {}) {
  const s = o.s ?? 8, h = o.h ?? s, col = o.col ?? 0xc98a44, dark = o.dark ?? 0x6e4318;
  vol.box(x0, g + 1, z0, s, h, s, (x, y, z) => {
    const ex = x === x0 || x === x0 + s - 1, ey = y === g + 1 || y === g + h, ez = z === z0 || z === z0 + s - 1;
    if ((ex && ey) || (ex && ez) || (ey && ez)) return dark;
    return (y - g) % 3 === 0 ? shade(col, 0.82) : jit(col, 0.05, hash(x >> 1, y, z));
  });
}

export function barrel(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 7, col = o.col ?? 0x9a6434, hoop = o.hoop ?? 0x3b3a3a;
  for (let y = 0; y < h; y++) {
    const rr = 2.6 + (y > 0 && y < h - 1 ? 0.5 : 0);
    disc(rr, (dx, dz) => vol.set(cx + dx, g + 1 + y, cz + dz, (y === 1 || y === h - 2) ? hoop : y === h - 1 ? shade(col, 1.1) : jit(col, 0.06, hash(dx, y, dz))));
  }
}

// ship ribs: a broken hull, half buried
export function hullRibs(vol, cx, z0, g, o = {}) {
  const n = o.n ?? 5, seed = o.seed ?? 1, wood = o.col ?? 0x6e5236;
  for (let i = 0; i < n; i++) {
    const z = z0 + i * 3, broken = hash(i, 1, seed);
    for (let t = 0; t <= 40; t++) {
      const a = (t / 40) * Math.PI;
      if (broken > 0.5 && a > Math.PI * 0.35 && a < Math.PI * 0.65) continue;
      if (broken < 0.25 && a > Math.PI * 0.55) continue;
      const x = Math.round(cx + Math.cos(a) * 7), y = Math.round(g + Math.sin(a) * 9);
      vol.box(x, y, z, 1, 1, 2, jit(wood, 0.1, hash(x, y, z)));
    }
  }
  vol.box(cx, g, z0 - 2, 1, 2, n * 3 + 3, shade(wood, 0.8));
  for (let z = z0; z < z0 + n * 3; z++) for (const side of [-1, 1]) for (let y = g + 1; y < g + 3; y++) if (hash(z, y, side, seed) > 0.4) vol.set(cx + side * 6, y, z, jit(shade(wood, 0.9), 0.1, hash(z, y, 7)));
}

export function reeds(vol, cx, cz, g, o = {}) {
  const r = rng(o.seed ?? 3), n = o.n ?? 9, R = o.R ?? 3;
  for (let i = 0; i < n; i++) {
    const x = Math.round(cx + (r() - 0.5) * 2 * R), z = Math.round(cz + (r() - 0.5) * 2 * R), h = 3 + Math.floor(r() * 5);
    const base = vol.top(x, z) >= 0 ? Math.max(g, vol.top(x, z)) : g;
    for (let y = 1; y <= h; y++) vol.set(x, base + y, z, y === h ? 0x9a7a3a : jit(o.col ?? 0x6d8f3a, 0.1, hash(x, y, z)));
  }
}

export function lily(vol, cx, y, cz, o = {}) {
  disc(o.r ?? 2.2, (dx, dz) => { if (!(dx === 0 && dz < 0 && dz > -3)) vol.set(cx + dx, y, cz + dz, jit(0x4f8a3c, 0.08, hash(dx, dz, cx))); });
  if (o.flower) { vol.set(cx, y + 1, cz, 0xf3b6c8); vol.set(cx - 1, y + 1, cz, 0xf7d2dc); }
}

export function stalagmite(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 10, col = o.col ?? 0x3b3940;
  for (let y = 0; y < h; y++) {
    const rr = (o.r ?? 2.4) * (1 - y / h) + 0.5;
    disc(rr, (dx, dz) => vol.set(cx + dx, g + 1 + y, cz + dz, jit(col, 0.08, hash(dx, y, dz, cx))));
  }
}

export function cloud(vol, cx, cy, cz, o = {}) {
  const r = rng(o.seed ?? 4), n = o.n ?? 5, R = o.R ?? 5;
  for (let i = 0; i < n; i++) {
    const bx = cx + (r() - 0.5) * R * 2.2, bz = cz + (r() - 0.5) * R * 1.4, br = R * (0.5 + r() * 0.5), by = cy + r() * 2;
    const Bb = Math.ceil(br) + 1;
    for (let y = Math.floor(by - Bb); y <= by + Bb; y++) for (let z = Math.floor(bz - Bb); z <= bz + Bb; z++) for (let x = Math.floor(bx - Bb); x <= bx + Bb; x++) {
      const dx = x + 0.5 - bx, dy = (y + 0.5 - by) * 1.8, dz = z + 0.5 - bz;
      if (dx * dx + dy * dy + dz * dz > br * br) continue;
      vol.set(x, y, z, y > by ? 0xfbfbff : y > by - 1.5 ? 0xe9e6f6 : 0xd5cde8);
    }
  }
}

export function banner(vol, x, z, g, o = {}) {
  const h = o.h ?? 16, col = o.col ?? 0xa8322a, trim = o.trim ?? 0xe0b54a;
  vol.box(x, g + 1, z, 1, h, 1, 0x3a2a1e);
  vol.box(x - 4, g + h - 1, z, 9, 1, 1, 0x3a2a1e);
  for (let y = 0; y < 10; y++) for (let a = -3; a <= 3; a++) {
    if (y === 9 && Math.abs(a) < 2) continue;
    if (y === 8 && a === 0) continue;
    const edge = Math.abs(a) === 3 || y === 0;
    const emblem = (a === 0 && y > 1 && y < 7) || (Math.abs(a) === 1 && (y === 3 || y === 2));
    vol.set(x + a, g + h - 2 - y, z + 1, edge ? trim : emblem ? (o.emblem ?? trim) : jit(col, 0.04, hash(a, y, x)));
  }
}

export function pipes(vol, x0, z0, g, o = {}) {
  const L = o.L ?? 12, col = o.col ?? 0xb8743a;
  for (let a = 0; a < L; a++) vol.box(x0 + a, g + 2, z0, 1, 2, 2, a % 5 === 0 ? shade(col, 0.7) : jit(col, 0.05, hash(a, 1, z0)));
  for (let y = g + 2; y < g + 9; y++) vol.box(x0 + L, y, z0, 2, 1, 2, (y - g) % 5 === 0 ? shade(col, 0.7) : jit(col, 0.05, hash(y, 2, z0)));
  vol.box(x0 + L - 1, g + 9, z0 - 1, 4, 1, 4, shade(col, 0.7));
  vol.box(x0 - 1, g + 1, z0 - 1, 3, 4, 4, shade(col, 0.6));
}

export function anvil(vol, cx, cz, g) {
  vol.box(cx - 2, g + 1, cz - 2, 4, 2, 4, 0x4a3a2a);
  vol.box(cx - 1, g + 3, cz - 1, 2, 2, 2, 0x3a3d42);
  vol.box(cx - 4, g + 5, cz - 1, 8, 2, 3, (x, y) => y === g + 6 ? 0x8a9098 : 0x5a5f66);
  vol.box(cx + 4, g + 6, cz, 2, 1, 1, 0x5a5f66);
}

export function basaltCols(vol, cx, cz, g, o = {}) {
  const r = rng(o.seed ?? 7), n = o.n ?? 6;
  for (let i = 0; i < n; i++) {
    const x = cx + Math.floor((r() - 0.5) * 8), z = cz + Math.floor((r() - 0.5) * 8), h = 3 + Math.floor(r() * (o.h ?? 10));
    const gg = Math.max(g, vol.top(x + 1, z + 1));
    vol.box(x, gg + 1, z, 3, h, 3, (xx, yy) => yy === gg + h ? 0x4a4442 : jit(0x2e2a29, 0.1, hash(xx, yy, z)));
  }
}

export function vent(vol, cx, cz, g, o = {}) {
  disc(3.2, (dx, dz, d) => {
    if (d > 1.6) { vol.set(cx + dx, g + 1, cz + dz, jit(0x2e2a29, 0.12, hash(dx, dz, 1))); if (d > 2.4 && hash(dx, dz, 2) > 0.5) vol.set(cx + dx, g + 2, cz + dz, 0x3a3533); }
    else vol.set(cx + dx, g, cz + dz, 0xff7a2a, 1);
  });
  for (let k = 0; k < 18; k++) { const y = g + 3 + Math.floor(hash(k, 1, cx) * 12); const s = (y - g) * 0.25; vol.set(cx + Math.round((hash(k, 2, cx) - 0.5) * s * 2), y, cz + Math.round((hash(k, 3, cx) - 0.5) * s * 2), shade(0x8a8480, 1 - (y - g) / 24)); }
}

export function flowers(vol, cx, cz, g, o = {}) {
  const r = rng(o.seed ?? 9), pal = o.pal ?? [0xd8342c, 0xf2efe6, 0x9a6ad0, 0xe8c840];
  disc(o.R ?? 4, (dx, dz) => {
    const x = cx + dx, z = cz + dz, gy = Math.max(g, vol.top(x, z));
    if (r() < 0.5) vol.set(x, gy + 1, z, jit(0x4d7c33, 0.1, hash(x, 1, z)));
    if (r() < 0.35) vol.set(x, gy + 2, z, pick(pal, r()));
  });
}

// ---------- lamps ----------
export function lampPedestal(ctx, cx, cz, w, col) {
  const { vol, B } = ctx, base = B.plinthBottom ?? 0;
  vol.clearBox(cx - (w >> 1) - 2, base, cz - (w >> 1) - 2, w + 4, 50, w + 4);
  vol.box(cx - (w >> 1), base, cz - (w >> 1), w, FY + 1 - base, w, (x, y, z) => y === FY ? jit(shade(col, 1.15), 0.04, hash(x, y, z)) : jit(col, 0.08, hash(Math.floor(y / 3), x >> 1, z)));
  return FY;
}
export function lanternHead(vol, x0, y0, z0, s, frame, glow) {
  for (let y = y0; y < y0 + s; y++) for (let z = z0; z < z0 + s; z++) for (let x = x0; x < x0 + s; x++) {
    const ex = x === x0 || x === x0 + s - 1, ey = y === y0 || y === y0 + s - 1, ez = z === z0 || z === z0 + s - 1;
    if ((ex ? 1 : 0) + (ey ? 1 : 0) + (ez ? 1 : 0) >= 2) vol.set(x, y, z, frame);
    else if (ey) vol.set(x, y, z, shade(frame, 1.2));
    else vol.set(x, y, z, (ex || ez) ? glow : shade(glow, 1.3), 1);
  }
}
export function fireBowl(vol, cx, cz, y0, o = {}) {
  const w = o.w ?? 8, seed = o.seed ?? 1, fire = o.fire ?? [0xfff1a8, 0xffa42a, 0xff5a14], bowl = o.bowl ?? 0x55493f;
  const bx = cx - (w >> 1), bz = cz - (w >> 1);
  for (let y = y0; y < y0 + 2; y++) for (let z = bz; z < bz + w; z++) for (let x = bx; x < bx + w; x++) {
    const rim = x === bx || x === bx + w - 1 || z === bz || z === bz + w - 1;
    if (rim) vol.set(x, y, z, jit(bowl, 0.08, hash(x, y, z))); else if (y === y0) vol.set(x, y, z, 0x2a120a);
  }
  const c0 = (w - 1) / 2;
  for (let z = bz + 1; z < bz + w - 1; z++) for (let x = bx + 1; x < bx + w - 1; x++) {
    const d = Math.hypot(x - (bx + c0), z - (bz + c0));
    const h = Math.max(1, Math.round((w / 2.2 - d) * 1.7 + hash(x, 1, z, seed) * 2));
    for (let k = 0; k < h; k++) {
      const t = k / Math.max(1, h - 1);
      vol.set(x, y0 + 1 + k, z, d < 1.3 && k < h - 1 ? fire[0] : t > 0.7 ? fire[2] : fire[1], 1);
    }
  }
}

// ---------- round 3 props ----------
const ell = (rx, rz, f) => { for (let dz = -Math.ceil(rz); dz < Math.ceil(rz); dz++) for (let dx = -Math.ceil(rx); dx < Math.ceil(rx); dx++) { const fx = (dx + 0.5) / rx, fz = (dz + 0.5) / rz, d = fx * fx + fz * fz; if (d <= 1) f(dx, dz, d); } };

export function boat(vol, cx, cz, g, o = {}) {
  const L = o.L ?? 7, W = o.W ?? 3.4, wood = o.col ?? 0x7a5636, rim = o.rim ?? 0x5a3c22;
  ell(W, L, (dx, dz, d) => {
    vol.set(cx + dx, g + 1, cz + dz, jit(shade(wood, 0.8), 0.06, hash(dx, 1, dz)));
    if (d > 0.62) for (let y = 2; y <= 3; y++) vol.set(cx + dx, g + y, cz + dz, y === 3 ? rim : jit(wood, 0.06, hash(dx, y, dz)));
    else if (o.broken && hash(dx, dz, 7) < 0.15) vol.clear(cx + dx, g + 1, cz + dz);
  });
  for (const dz of [-2, 2]) vol.box(cx - Math.floor(W) + 1, g + 2, cz + dz, Math.floor(W) * 2 - 2, 1, 1, rim);
  if (o.oar) for (let k = 0; k < 9; k++) vol.set(cx + 3 + Math.floor(k / 3), g + 2, cz - 4 + k, 0x9a7a52);
}
export function anchor(vol, cx, cz, g) {
  const c = 0x4a4c52;
  vol.box(cx, g + 1, cz, 1, 9, 1, c);
  vol.box(cx - 2, g + 8, cz, 5, 1, 1, c);
  for (const s of [-1, 1]) { vol.set(cx + s * 2, g + 2, cz, c); vol.set(cx + s * 3, g + 3, cz, c); vol.set(cx + s * 3, g + 4, cz, c); vol.set(cx + s, g + 1, cz, c); }
  vol.set(cx, g + 10, cz, 0x6a6c72); vol.set(cx - 1, g + 10, cz, 0x6a6c72); vol.set(cx + 1, g + 10, cz, 0x6a6c72);
  for (let k = 0; k < 7; k++) vol.set(cx + 1 + k, g + 1, cz + (k % 2), 0xb89c6a);   // rope trailing in the sand
}
export function mast(vol, cx, cz, g) {
  for (let y = 1; y <= 13; y++) vol.box(cx, g + y, cz, 2, 1, 2, jit(0x6e5236, 0.08, hash(y, 1, cx)));
  vol.box(cx - 5, g + 11, cz, 12, 1, 1, 0x5a3c22);
  for (let y = 0; y < 7; y++) for (let x = -4; x <= 5; x++) if (hash(x, y, cx) > (y > 4 ? 0.55 : 0.15)) vol.set(cx + x, g + 10 - y, cz + 1, jit(0xe8dcc0, 0.05, hash(x, y, 3)));
}
export function shells(vol, cx, cz, g) {
  for (let k = 0; k < 9; k++) { const x = cx + Math.round((hash(k, 1, cz) - 0.5) * 9), z = cz + Math.round((hash(k, 2, cz) - 0.5) * 9); vol.set(x, Math.max(g, vol.top(x, z)) + 1, z, pick([0xf4e9e0, 0xe8a6a0, 0xf0c98a, 0xd8705a], hash(k, 3, cz))); }
  for (const [dx, dz] of [[0, 0], [1, 0], [-1, 0], [0, 1], [0, -1], [2, 0], [-2, 0], [0, 2], [0, -2]]) vol.set(cx + dx + 2, g + 1, cz + dz - 2, 0xe8763a);
}
export function netPost(vol, cx, cz, g) {
  for (const dx of [-5, 5]) vol.box(cx + dx, g + 1, cz, 1, 8, 1, 0x6e5236);
  for (let x = -4; x <= 4; x++) for (let y = 0; y < 6; y++) if ((x + y) % 2 === 0) vol.set(cx + x, g + 7 - y - (Math.abs(x) < 3 ? 1 : 0), cz, 0xc8b890);
}
export function well(vol, cx, cz, g, o = {}) {
  const col = o.col ?? 0x8a8478;
  disc(4.2, (dx, dz, d) => { for (let y = 1; y <= 4; y++) if (d > 2.6) vol.set(cx + dx, g + y, cz + dz, jit(col, 0.08, hash(dx, y >> 1, dz))); else if (y === 1) vol.set(cx + dx, g + y, cz + dz, 0x0e1418); });
  for (const s of [-4, 3]) vol.box(cx + s, g + 5, cz, 1, 6, 1, 0x5a3c22);
  vol.box(cx - 4, g + 11, cz, 8, 1, 1, 0x5a3c22);
  vol.box(cx - 1, g + 7, cz, 1, 4, 1, 0x9a8a6a);
  vol.box(cx - 2, g + 5, cz - 1, 2, 2, 2, 0x6e5236);
}
export function obelisk(vol, cx, cz, g, o = {}) {
  const h = o.h ?? 16, col = o.col ?? 0x8a8478;
  vol.box(cx - 3, g + 1, cz - 3, 6, 2, 6, shade(col, 0.85));
  for (let y = 0; y < h; y++) { const w = y > h - 3 ? 2 - (y > h - 2 ? 1 : 0) : 4 - Math.floor(y / (h / 2)); vol.box(cx - (w >> 1) - (w === 1 ? 0 : 0), g + 3 + y, cz - (w >> 1), w, 1, w, (x, yy, z) => o.rune && (y % 4 === 1) && hash(x, yy, z) < 0.5 ? o.rune : jit(col, 0.05, hash(x >> 1, yy, z))); }
  if (o.rune) for (let y = 2; y < h - 3; y += 4) vol.set(cx, g + 3 + y, cz + 2 - (y > h / 2 ? 1 : 0), o.rune, 1);
}
export function bench(vol, cx, cz, g, o = {}) {
  const col = o.col ?? 0x8a8478;
  for (const dx of [-4, 3]) vol.box(cx + dx, g + 1, cz - 1, 1, 2, 3, shade(col, 0.85));
  vol.box(cx - 5, g + 3, cz - 1, 10, 1, 3, jit(col, 0.04, cx));
}
export function urns(vol, cx, cz, g) {
  amphora(vol, cx - 3, cz, g, { prof: [1, 1.6, 2, 2, 1.6, 1, 0.8, 1.2], col: 0xb8643a });
  amphora(vol, cx + 3, cz + 1, g, { prof: [1.2, 1.8, 2.2, 2.2, 1.8, 1.2, 1, 1, 1.4], col: 0xa8583a });
  amphora(vol, cx, cz - 4, g, { prof: [1, 1.4, 1.6, 1.3, 0.9], col: 0xc8784a });
}
export function arch(vol, cx, cz, g, o = {}) {
  const w = o.w ?? 12, h = o.h ?? 14, col = o.col ?? 0xd8d2c4, seed = o.seed ?? 1;
  for (const s of [-1, 1]) vol.box(cx + (s < 0 ? -w / 2 - 1 : w / 2 - 2), g + 1, cz - 1, 3, h - 4, 3, (x, y, z) => jit(col, 0.05, hash(x, y >> 1, z, seed)));
  for (let t = 0; t <= 24; t++) {
    const a = Math.PI * t / 24, x = Math.round(cx - 0.5 + Math.cos(a) * (w / 2)), y = Math.round(g + h - 4 + Math.sin(a) * 4);
    if (o.broken && t > 14) continue;
    vol.box(x - 1, y, cz - 1, 2, 2, 3, (xx, yy, zz) => jit(col, 0.05, hash(xx, yy, zz, seed)));
  }
}
export function log(vol, cx, cz, g, o = {}) {
  const L = o.L ?? 12, r = 2;
  for (let a = 0; a < L; a++) for (let dy = -r; dy < r; dy++) for (let dz = -r; dz < r; dz++) {
    if ((dy + 0.5) ** 2 + (dz + 0.5) ** 2 > r * r + 0.3) continue;
    const end = a === 0 || a === L - 1, top = dy >= 1;
    vol.set(cx - (L >> 1) + a, g + 1 + dy + r, cz + dz, end ? 0xc49a68 : top && hash(a, dz, 3) < 0.35 ? 0x5f8a3e : jit(0x5b3d24, 0.1, hash(a, dy, dz)));
  }
  mushroom(vol, cx + 2, cz + 2, g + 3, { stemH: 1, R: 1.4, cap: 0xd8a040, stemW: 1 });
}
export function boulder(vol, cx, cz, g, o = {}) {
  const R = o.R ?? 4, col = o.col ?? 0x7a7a72, top = o.top ?? null, seed = o.seed ?? 1;
  for (let y = 0; y < R * 1.6; y++) ell(R - y * 0.35 + 0.5, R - y * 0.3 + 0.5, (dx, dz) => {
    if (hash(dx, y, dz, seed) < 0.08) return;
    const up = y >= R * 1.6 - 2;
    vol.set(cx + dx, g + 1 + y, cz + dz, up && top ? jit(top, 0.08, hash(dx, y, dz)) : jit(col, 0.08, hash(dx >> 1, y >> 1, dz >> 1, seed)));
  });
}
export function berryBush(vol, cx, cz, g) {
  ell(3.6, 3.2, (dx, dz, d) => { const h = Math.round(4 - d * 2.5); for (let y = 1; y <= h; y++) vol.set(cx + dx, g + y, cz + dz, y === h && hash(dx, dz, 5) < 0.25 ? 0xb8283a : jit(y === h ? 0x4f8c36 : 0x346c29, 0.08, hash(dx, y, dz))); });
}
export function fairyRing(vol, cx, cz, g) {
  for (let k = 0; k < 9; k++) { const a = (k / 9) * Math.PI * 2; mushroom(vol, Math.round(cx + Math.cos(a) * 5), Math.round(cz + Math.sin(a) * 5), g, { stemH: 1 + (k % 2), R: 1.3, stemW: 1, cap: k % 3 ? 0xe8e0d0 : 0xc8362f }); }
}
export function steppingStones(vol, cx, cz, g, o = {}) {
  for (let k = 0; k < 4; k++) disc(1.8, (dx, dz) => vol.set(cx - 6 + k * 4 + dx, g + 1, cz + (k % 2 ? 2 : -2) + dz, jit(o.col ?? 0x8a978a, 0.06, hash(dx, k, dz))));
}
export function capital(vol, cx, cz, g, o = {}) {
  const col = o.col ?? 0xb8c0aa;
  vol.box(cx - 5, g + 1, cz - 5, 10, 2, 10, (x, y, z) => hash(x, y, z) < 0.25 ? 0x5f8a3e : jit(col, 0.05, hash(x, y, z)));
  for (const [dx, dz] of [[-5, -5], [4, -5], [-5, 4], [4, 4]]) vol.box(cx + dx, g + 1, cz + dz, 1, 3, 1, shade(col, 0.9));
  disc(3, (dx, dz) => vol.set(cx + dx, g + 3, cz + dz, jit(col, 0.05, hash(dx, 3, dz))));
}
export function lotus(vol, cx, cz, g) {
  for (let k = 0; k < 4; k++) { const x = cx + Math.round((hash(k, 1, cx) - 0.5) * 8), z = cz + Math.round((hash(k, 2, cx) - 0.5) * 8); lily(vol, x, g + 1, z, { r: 1.8 }); vol.set(x, g + 2, z, 0xf7d2dc); vol.set(x + 1, g + 2, z, 0xf3b6c8); vol.set(x, g + 3, z, 0xfbe6ec); }
}
export function magmaRock(vol, cx, cz, g) {
  for (let y = 0; y < 6; y++) ell(4.5 - y * 0.6, 3.8 - y * 0.5, (dx, dz) => {
    const crack = (Math.abs(dx - dz) < 1 || Math.abs(dx + dz + 1) < 1) && hash(dx, y, dz) < 0.7;
    vol.set(cx + dx, g + 1 + y, cz + dz, crack ? 0xff6a14 : jit(0x2a2422, 0.12, hash(dx, y, dz)), crack ? 1 : 0);
  });
}
export function sulfur(vol, cx, cz, g) {
  for (let k = 0; k < 6; k++) shard(vol, cx + Math.round((hash(k, 1, cz) - 0.5) * 8), cz + Math.round((hash(k, 2, cz) - 0.5) * 8), g, { h: 3 + Math.floor(hash(k, 3, cz) * 5), w: 2, col: 0xe8d040, edge: 0xfff28a, tilt: [(hash(k, 4, cz) - 0.5) * 0.4, 0] });
}
export function ashMound(vol, cx, cz, g) {
  ell(5, 4, (dx, dz, d) => { const h = Math.round(3 - d * 3); for (let y = 1; y <= h; y++) vol.set(cx + dx, g + y, cz + dz, jit(0x5a5452, 0.1, hash(dx, y, dz))); if (h > 0 && hash(dx, dz, 9) < 0.06) vol.set(cx + dx, g + h, cz + dz, 0xff7a2a, 1); });
}
export function geyser(vol, cx, cz, g) {
  disc(3.4, (dx, dz, d) => { if (d > 1.5) vol.box(cx + dx, g + 1, cz + dz, 1, 2 + (d < 2.5 ? 1 : 0), 1, jit(0x3a3331, 0.1, hash(dx, dz, 1))); });
  for (let y = 1; y < 14; y++) { const w = y > 10 ? 3 : 1 + (y > 5 ? 1 : 0); for (let a = 0; a < w; a++) for (let b = 0; b < w; b++) if (hash(a, y, b, cx) > 0.25) vol.set(cx - (w >> 1) + a, g + 1 + y, cz - (w >> 1) + b, y < 4 ? 0xffd25a : y < 9 ? 0xff8a24 : 0xff5a14, 1); }
}
export function frozenTree(vol, cx, cz, g) {
  deadTree(vol, cx, cz, g, { h: 12, col: 0x5a6476 });
  for (let k = 0; k < 14; k++) { const x = cx + Math.round((hash(k, 1, cx) - 0.5) * 9), z = cz + Math.round((hash(k, 2, cx) - 0.5) * 9); const t = vol.top(x, z); if (t > g + 4) { vol.set(x, t + 1, z, 0xf2f6fc); vol.set(x, t - 1, z, 0xbfeaff); } }
}
export function icicleRock(vol, cx, cz, g) {
  boulder(vol, cx, cz, g, { R: 4, col: 0x5a6476, top: 0xf2f6fc });
  for (let k = 0; k < 5; k++) shard(vol, cx - 4 + k * 2, cz + 4, g, { h: 2 + (k % 3), w: 1, col: 0xbfeaff, edge: 0xe3f7ff });
}
export function drift(vol, cx, cz, g) {
  ell(6, 3.5, (dx, dz, d) => { const h = Math.round(3.5 * (1 - d) + (dx > 0 ? 1 : 0)); for (let y = 1; y <= h; y++) vol.set(cx + dx, g + y, cz + dz, y === h ? 0xf4f8fe : 0xe3ebf6); });
  for (const dx of [-3, 0, 3]) vol.box(cx + dx, g + 1, cz - 3, 1, 6, 1, dx === 0 ? 0xb83a2a : 0x6e5236);
}
export function furnace(vol, cx, cz, g) {
  vol.box(cx - 5, g + 1, cz - 4, 10, 8, 8, (x, y, z) => jit(0x5a4a40, 0.08, hash(x >> 1, y >> 1, z)));
  vol.box(cx - 3, g + 2, cz + 4, 6, 4, 1, (x, y) => y === g + 2 ? 0xffd25a : 0xff7a24, 1);
  vol.box(cx - 2, g + 9, cz - 2, 3, 8, 3, 0x3a3532);
  for (let k = 0; k < 8; k++) vol.set(cx - 1 + Math.round((hash(k, 1, cx) - 0.5) * 3), g + 18 + k, cz - 1 + Math.round((hash(k, 2, cx) - 0.5) * 3), shade(0x8a8480, 1 - k / 10));
}
export function workbench(vol, cx, cz, g) {
  for (const [dx, dz] of [[-6, -2], [5, -2], [-6, 2], [5, 2]]) vol.box(cx + dx, g + 1, cz + dz, 1, 4, 1, 0x5a3c22);
  vol.box(cx - 7, g + 5, cz - 3, 14, 1, 7, (x) => jit(0x9a6a3a, 0.05, hash(x >> 1, 1, cz)));
  vol.box(cx - 4, g + 6, cz - 1, 3, 1, 1, 0x8a9098); vol.box(cx + 1, g + 6, cz, 2, 2, 2, 0xb08a3e); vol.set(cx + 4, g + 6, cz - 2, 0xc9a35a);
}
export function hoist(vol, cx, cz, g) {
  for (const dx of [-6, 5]) vol.box(cx + dx, g + 1, cz, 1, 16, 1, 0x5a4a3a);
  vol.box(cx - 6, g + 16, cz, 12, 1, 1, 0x5a4a3a);
  for (let y = g + 8; y < g + 16; y++) vol.set(cx, y, cz, (y % 2) ? 0x8a9098 : 0x6a7078);
  vol.box(cx - 2, g + 5, cz - 2, 4, 3, 4, (x, y, z) => jit(0xc98a44, 0.05, hash(x, y, z)));
}
export function gearPile(vol, cx, cz, g) {
  gear(vol, cx - 2, g + 1, cz, { R: 4, teeth: 8, thick: 1, col: 0xb08a3e });
  gear(vol, cx + 3, g + 2, cz + 2, { R: 3, teeth: 7, thick: 1, col: 0x9a7432, rot: 0.3 });
  gear(vol, cx, g + 3, cz - 2, { R: 2, teeth: 6, thick: 1, col: 0xc9a35a, rot: 0.6 });
}
export function fountain(vol, cx, cz, g, o = {}) {
  const col = o.col ?? 0xf0ece4;
  disc(6.2, (dx, dz, d) => { if (d > 5) vol.box(cx + dx, g + 1, cz + dz, 1, 3, 1, jit(col, 0.04, hash(dx, dz, 1))); else vol.set(cx + dx, g + 2, cz + dz, jit(0x5aa8c8, 0.05, hash(dx, dz, 2))); });
  column(vol, cx, cz, g + 2, { w: 2, h: 5, col });
  disc(2.6, (dx, dz) => vol.set(cx + dx, g + 8, cz + dz, col));
  vol.set(cx, g + 9, cz, 0x8fd0ea); vol.set(cx - 1, g + 9, cz, 0x8fd0ea);
}
export function hedge(vol, cx, cz, g) {
  vol.box(cx - 7, g + 1, cz - 2, 14, 5, 4, (x, y, z) => jit(y === g + 5 ? 0x4f7a34 : 0x3a6428, 0.1, hash(x, y, z)));
  for (let k = 0; k < 6; k++) vol.set(cx - 6 + k * 2, g + 6, cz - 1 + (k % 2), 0xf2efe6);
}
export function pediment(vol, cx, cz, g, o = {}) {
  const col = o.col ?? 0xf0ece4;
  vol.box(cx - 7, g + 1, cz - 1, 14, 2, 3, col);
  for (let y = 0; y < 5; y++) for (let x = -6 + y; x <= 5 - y; x++) if (!(x > 2 && y > 1)) vol.set(cx + x, g + 3 + y, cz, jit(col, 0.04, hash(x, y, 3)));
}
export function vase(vol, cx, cz, g) {
  amphora(vol, cx, cz, g, { prof: [1.6, 1.2, 1.4, 2.2, 2.8, 3, 2.6, 2.2], col: 0xf0ece4, band: 0x3a6ab8 });
  flowers(vol, cx, cz, g + 8, { R: 2.4, pal: [0xd8342c, 0xe8c840] });
}
export function wisps(vol, cx, cz, g) {
  for (let k = 0; k < 7; k++) { const x = cx + Math.round((hash(k, 1, cz) - 0.5) * 10), z = cz + Math.round((hash(k, 2, cz) - 0.5) * 8), y = g + 4 + Math.floor(hash(k, 3, cz) * 8); vol.set(x, y, z, 0xb8fff4, 1); if (k % 2) vol.set(x, y - 1, z, 0x4ff0d8, 1); }
}
export function blackTree(vol, cx, cz, g) {
  deadTree(vol, cx, cz, g, { h: 13, col: 0x1a1a1e });
  for (let k = 0; k < 10; k++) { const x = cx + Math.round((hash(k, 1, cx) - 0.5) * 8), z = cz + Math.round((hash(k, 2, cx) - 0.5) * 8), t = vol.top(x, z); if (t > g + 5) vol.set(x, t + 1, z, 0x2fe0c8, 1); }
}
export function chainPost(vol, cx, cz, g, o = {}) {
  const c = o.col ?? 0x2e3036;
  for (const dx of [-6, 6]) vol.box(cx + dx, g + 1, cz, 2, 9, 2, c);
  for (let x = -5; x <= 6; x++) { const sag = Math.round(3 * (1 - ((x - 0.5) / 6) ** 2)); vol.set(cx + x, g + 8 - sag, cz, x % 2 ? 0x6a7078 : 0x4a4f56); }
}
export function spikeFence(vol, cx, cz, g, o = {}) {
  const L = o.L ?? 14;
  for (let a = 0; a < L; a++) { vol.set(cx - (L >> 1) + a, g + 3, cz, 0x2a2a30); if (a % 2 === 0) { vol.box(cx - (L >> 1) + a, g + 1, cz, 1, 6, 1, 0x2a2a30); vol.set(cx - (L >> 1) + a, g + 7, cz, 0x8a8f98); } }
  vol.box(cx - (L >> 1), g + 5, cz, L, 1, 1, 0x2a2a30);
}
export function cage(vol, cx, cz, g) {
  vol.box(cx - 1, g + 1, cz - 1, 2, 16, 2, 0x2a2a30);
  vol.box(cx - 1, g + 16, cz - 1, 7, 1, 2, 0x2a2a30);
  vol.set(cx + 4, g + 15, cz, 0x6a7078);
  for (let y = 0; y < 7; y++) for (let a = 0; a < 5; a++) for (let b = 0; b < 5; b++) {
    const edge = a === 0 || a === 4 || b === 0 || b === 4;
    if (!edge && y !== 0 && y !== 6) continue;
    if (edge && y > 0 && y < 6 && (a + b) % 2) continue;
    vol.set(cx + 2 + a, g + 7 + y, cz - 2 + b, 0x3a3a42);
  }
}
export function bloodBasin(vol, cx, cz, g) {
  disc(5, (dx, dz, d) => { if (d > 3.8) vol.box(cx + dx, g + 1, cz + dz, 1, 3, 1, jit(0x2e1a18, 0.1, hash(dx, dz, 1))); else vol.set(cx + dx, g + 2, cz + dz, hash(dx, dz, 3) < 0.12 ? 0xff2a10 : 0x6a0a06, hash(dx, dz, 3) < 0.12 ? 1 : 2); });
}
export function hornTotem(vol, cx, cz, g) {
  vol.box(cx - 1, g + 1, cz - 1, 3, 12, 3, (x, y, z) => jit(0x3a2622, 0.1, hash(x, y >> 1, z)));
  vol.box(cx - 2, g + 11, cz - 2, 5, 4, 5, 0x4a2e28);
  vol.set(cx - 1, g + 13, cz + 3, 0xff2a10, 1); vol.set(cx + 1, g + 13, cz + 3, 0xff2a10, 1);
  for (const s of [-1, 1]) for (let k = 0; k < 6; k++) vol.set(cx + s * (3 + Math.min(k, 3)), g + 13 + Math.max(0, k - 2), cz, k > 4 ? 0xfffaf0 : 0xe8dcc8);
}
export function islet(vol, cx, cy, cz, o = {}) {
  ell(6, 5, (dx, dz, d) => { const depth = Math.round((1 - d) * 7) + 1; for (let k = 0; k < depth; k++) vol.set(cx + dx, cy - k, cz + dz, k === 0 ? jit(0x6f9a48, 0.08, hash(dx, 1, dz)) : jit(k < 2 ? 0x9a8f80 : 0x7a6f62, 0.08, hash(dx, k, dz))); });
  if (o.tree) tree(vol, cx, cz, cy, { trunkH: 4, R: 3.5, leaves: [0x3a6a2c, 0x4d7c33, 0x6aa043, 0x8ac060] });
}
export function sundial(vol, cx, cz, g) {
  disc(4.2, (dx, dz) => vol.box(cx + dx, g + 1, cz + dz, 1, 2, 1, 0xf4f2ee));
  for (let k = 0; k < 12; k++) { const a = k / 12 * Math.PI * 2; vol.set(Math.round(cx - 0.5 + Math.cos(a) * 3.4), g + 3, Math.round(cz - 0.5 + Math.sin(a) * 3.4), 0xe6c66a); }
  for (let k = 0; k < 4; k++) vol.box(cx - 1 + k, g + 3, cz, 1, 4 - k, 1, 0xd8b04a);
}
