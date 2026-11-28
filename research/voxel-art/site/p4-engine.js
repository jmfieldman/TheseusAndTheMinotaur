// Page 4 voxel engine: volume, mesher, maze generator and board builder.
// Page 1 is frozen in page-1.js; later pages should copy these files rather than edit them.
import * as THREE from 'three';

export const T = 16;            // voxels per tile
export const FY = 12;           // walking surface height (top floor voxel is FY-1)
export const WALL_H = 6, OUTER_H = 8;

// ---------- noise + color ----------
export function hash(a, b, c, s = 0) {
  let h = Math.imul(a | 0, 374761393) ^ Math.imul(b | 0, 668265263) ^ Math.imul(c | 0, 1440662683) ^ Math.imul((s | 0) + 1, 2246822519);
  h = Math.imul(h ^ (h >>> 13), 1274126177); h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}
export function rng(seed) {
  let a = seed | 0;
  return () => { a = (a + 0x6D2B79F5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
export function vnoise(x, z, scale, seed) {
  const fx = x / scale, fz = z / scale, x0 = Math.floor(fx), z0 = Math.floor(fz);
  const tx = fx - x0, tz = fz - z0, sx = tx * tx * (3 - 2 * tx), sz = tz * tz * (3 - 2 * tz);
  const a = hash(x0, 7, z0, seed), b = hash(x0 + 1, 7, z0, seed), c = hash(x0, 7, z0 + 1, seed), d = hash(x0 + 1, 7, z0 + 1, seed);
  const top = a + (b - a) * sx, bot = c + (d - c) * sx;
  return top + (bot - top) * sz;
}
export function fbm(x, z, scale, seed) { return vnoise(x, z, scale, seed) * 0.65 + vnoise(x, z, scale / 2.3, seed + 11) * 0.35; }
const clamp255 = v => v < 0 ? 0 : v > 255 ? 255 : Math.round(v);
export function shade(hex, f) { return (clamp255(((hex >> 16) & 255) * f) << 16) | (clamp255(((hex >> 8) & 255) * f) << 8) | clamp255((hex & 255) * f); }
export function jit(hex, amt, h) { return shade(hex, 1 + (h - 0.5) * 2 * amt); }
export function mix(a, b, t) {
  const ar = (a >> 16) & 255, ag = (a >> 8) & 255, ab = a & 255, br = (b >> 16) & 255, bg = (b >> 8) & 255, bb = b & 255;
  return (clamp255(ar + (br - ar) * t) << 16) | (clamp255(ag + (bg - ag) * t) << 8) | clamp255(ab + (bb - ab) * t);
}
export const pick = (arr, h) => arr[Math.min(arr.length - 1, Math.floor(h * arr.length))];

// ---------- volume ----------
export class Volume {
  constructor(X, Y, Z) { this.X = X; this.Y = Y; this.Z = Z; this.c = new Int32Array(X * Y * Z).fill(-1); this.e = new Uint8Array(X * Y * Z); this.t = new Uint8Array(X * Y * Z); }
  in(x, y, z) { return x >= 0 && y >= 0 && z >= 0 && x < this.X && y < this.Y && z < this.Z; }
  idx(x, y, z) { return (y * this.Z + z) * this.X + x; }
  set(x, y, z, col, em = 0, tag = 0) { if (!this.in(x, y, z)) return; const i = this.idx(x, y, z); this.c[i] = col; this.e[i] = em; this.t[i] = tag; }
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

export const TAGS = { SURF: 1, CALM: 2, LAVA: 3, STYX: 4, MAGMA: 5, ICEWATER: 6 };
export function meshVolume(vol, useAO) {
  const out = Array.from({ length: 9 }, () => ({ p: [], c: [], n: [], i: [] }));
  const { X, Y, Z, c: C, e: E, t: TG } = vol;
  let faces = 0, voxels = 0;
  for (let y = 0; y < Y; y++) for (let z = 0; z < Z; z++) for (let x = 0; x < X; x++) {
    const i = (y * Z + z) * X + x, col = C[i];
    if (col < 0) continue;
    voxels++;
    const em = E[i], tg = TG[i], B = tg ? out[2 + tg] : em ? out[1] : out[0];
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
        if (useAO && !em && !tg) {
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
  return { lit: geos[0], glow: geos[1], liquids: geos.slice(2), faces, voxels };
}

// ---------- maps ----------
export const isWall = t => t === '-' || t === '|' || t === 'm';
const doorTile = (d, W, H) => d.side === 'N' ? [0, d.idx] : d.side === 'S' ? [H - 1, d.idx] : d.side === 'W' ? [d.idx, 0] : [d.idx, W - 1];

// A seeded maze: depth-first carve from the entrance, then knock out extra walls for loops.
// It is for looks only; the levels are not checked for solvability.
export function genMap(spec) {
  const { W, H, seed } = spec, rnd = rng(seed);
  const cells = Array.from({ length: H }, () => Array(W).fill('.'));
  const hE = Array.from({ length: H + 1 }, () => Array(W).fill('-'));
  const vE = Array.from({ length: H }, () => Array(W + 1).fill('|'));
  for (const [r, c] of spec.blocked || []) cells[r][c] = '#';
  const open = (r, c, dr, dc) => { if (dr === 1) hE[r + 1][c] = ' '; else if (dr === -1) hE[r][c] = ' '; else if (dc === 1) vE[r][c + 1] = ' '; else vE[r][c] = ' '; };
  const free = (r, c) => r >= 0 && c >= 0 && r < H && c < W && cells[r][c] !== '#';
  const seen = cells.map(row => row.map(ch => ch === '#'));
  const ent = doorTile(spec.entrance, W, H), ext = doorTile(spec.exit, W, H);
  const stack = [ent]; seen[ent[0]][ent[1]] = true;
  while (stack.length) {
    const [r, c] = stack[stack.length - 1];
    const nb = [[1, 0], [-1, 0], [0, 1], [0, -1]].filter(([dr, dc]) => free(r + dr, c + dc) && !seen[r + dr][c + dc]);
    if (!nb.length) { stack.pop(); continue; }
    const [dr, dc] = nb[Math.floor(rnd() * nb.length)];
    open(r, c, dr, dc); seen[r + dr][c + dc] = true; stack.push([r + dr, c + dc]);
  }
  const loops = spec.loops ?? 0.5;
  for (let r = 1; r < H; r++) for (let c = 0; c < W; c++) if (free(r - 1, c) && free(r, c) && rnd() < loops) hE[r][c] = ' ';
  for (let r = 0; r < H; r++) for (let c = 1; c < W; c++) if (free(r, c - 1) && free(r, c) && rnd() < loops) vE[r][c] = ' ';
  const setDoor = (d, ch) => { if (d.side === 'N') hE[0][d.idx] = ch; else if (d.side === 'S') hE[H][d.idx] = ch; else if (d.side === 'W') vE[d.idx][0] = ch; else vE[d.idx][W] = ch; };
  setDoor(spec.entrance, 'S'); setDoor(spec.exit, 'E');
  // groove: a straight run in one row, walls between removed
  if (spec.groove) {
    const [r, c0, len] = spec.groove;
    for (let c = c0; c < c0 + len; c++) { cells[r][c] = '='; if (c > c0) vE[r][c] = ' '; }
    cells[r][c0 + Math.floor(len / 2)] = 'b';
  }
  if (spec.iceRun) { const [r, c0, len] = spec.iceRun; for (let c = c0; c < c0 + len; c++) { cells[r][c] = 'i'; if (c > c0) vE[r][c] = ' '; } }
  cells[ent[0]][ent[1]] = 'T';
  cells[ext[0]][ext[1]] = 'X';
  // Minotaur: far from Theseus by breadth-first distance
  const dist = cells.map(row => row.map(() => -1)); dist[ent[0]][ent[1]] = 0;
  const q = [ent];
  const passable = (r, c, dr, dc) => dr === 1 ? !isWall(hE[r + 1][c]) : dr === -1 ? !isWall(hE[r][c]) : dc === 1 ? !isWall(vE[r][c + 1]) : !isWall(vE[r][c]);
  while (q.length) {
    const [r, c] = q.shift();
    for (const [dr, dc] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      const rr = r + dr, cc = c + dc;
      if (free(rr, cc) && dist[rr][cc] < 0 && passable(r, c, dr, dc)) { dist[rr][cc] = dist[r][c] + 1; q.push([rr, cc]); }
    }
  }
  const empties = [];
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) if (cells[r][c] === '.') empties.push([r, c, dist[r][c]]);
  empties.sort((a, b) => b[2] - a[2]);
  const mPick = empties.splice(Math.min(empties.length - 1, Math.floor(rnd() * 3)), 1)[0];
  if (mPick) cells[mPick[0]][mPick[1]] = 'M';
  const shuffled = empties.map(e => [e, rnd()]).sort((a, b) => a[1] - b[1]).map(e => e[0]);
  for (const [ch, n] of Object.entries(spec.features || {})) for (let k = 0; k < n && shuffled.length; k++) { const [r, c] = shuffled.pop(); cells[r][c] = ch; }
  // gates sit in open passages, Medusa faces on horizontal interior walls
  const openEdges = [], hWalls = [];
  for (let r = 1; r < H; r++) for (let c = 0; c < W; c++) if (free(r - 1, c) && free(r, c)) { if (hE[r][c] === ' ') openEdges.push(['h', r, c]); else if (hE[r][c] === '-') hWalls.push([r, c]); }
  for (let r = 0; r < H; r++) for (let c = 1; c < W; c++) if (free(r, c - 1) && free(r, c) && vE[r][c] === ' ') openEdges.push(['v', r, c]);
  for (let k = 0; k < (spec.gates || 0) && openEdges.length; k++) { const [o, r, c] = openEdges.splice(Math.floor(rnd() * openEdges.length), 1)[0]; if (o === 'h') hE[r][c] = 'g'; else vE[r][c] = 'g'; }
  for (let k = 0; k < (spec.medusa || 0) && hWalls.length; k++) { const [r, c] = hWalls.splice(Math.floor(rnd() * hWalls.length), 1)[0]; hE[r][c] = 'm'; }
  // a tile walled on all four sides can never be entered: treat it as blocked
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++)
    if (cells[r][c] === '.' && isWall(hE[r][c]) && isWall(hE[r + 1][c]) && isWall(vE[r][c]) && isWall(vE[r][c + 1])) cells[r][c] = '#';
  return { W, H, cells, hE, vE, entrance: spec.entrance, exit: spec.exit };
}

// Blocked tiles: drop walls between two blocked tiles, open the boundary next to them,
// and (unless walls are wanted) drop walls between a blocked tile and a walkable one.
export function applyBlockers(g, keepWalls) {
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

// ---------- board builder ----------
// def: { biome, map() -> g, seed, entranceStyle, margins, kit }
export function buildLevel(def, opts, B) {
  const g = def.map(); const { W, H } = g;
  applyBlockers(g, opts.wallBlockers);
  const mg = Object.assign({ n: 26, s: 26, e: 26, w: 26 }, def.margins || {});
  const X = W * T + mg.w + mg.e, Z = H * T + mg.n + mg.s, Y = 84;
  const vol = new Volume(X, Y, Z);
  const tx = c => mg.w + c * T, tz = r => mg.n + r * T;
  const px0 = tx(0) - 4, px1 = tx(W) + 4, pz0 = tz(0) - 4, pz1 = tz(H) + 4;
  const ctx = {
    vol, g, B, W, H, X, Y, Z, seed: def.seed, opts, def, lights: [], dyn: [], lip: [], tx, tz, px0, px1, pz0, pz1, rnd: rng(def.seed * 7 + 3),
    inPlinth: (x, z) => x >= px0 && x < px1 && z >= pz0 && z < pz1,
    distPlinth: (x, z) => Math.max(px0 - x, x - (px1 - 1), pz0 - z, z - (pz1 - 1), 0),
    entranceStyle: def.entranceStyle || 'arch',
  };
  ctx.doors = [];
  const addDoor = (kind, side, idx) => {
    const horiz = side === 'N' || side === 'S';
    const span0 = horiz ? tx(idx) + 1 : tz(idx) + 1;
    const line = side === 'N' ? tz(0) : side === 'S' ? tz(H) : side === 'W' ? tx(0) : tx(W);
    ctx.doors.push({ kind, side, idx, span0, span1: span0 + T - 2, line, horiz });
  };
  for (let c = 0; c < W; c++) { if ('SE'.includes(g.hE[0][c])) addDoor(g.hE[0][c], 'N', c); if ('SE'.includes(g.hE[H][c])) addDoor(g.hE[H][c], 'S', c); }
  for (let r = 0; r < H; r++) { if ('SE'.includes(g.vE[r][0])) addDoor(g.vE[r][0], 'W', r); if ('SE'.includes(g.vE[r][W])) addDoor(g.vE[r][W], 'E', r); }
  // is (x, z) in a door's corridor band (outside the board), padded?
  ctx.nearDoor = (x, z, pad = 4) => ctx.doors.some(d => {
    const a = d.horiz ? x : z, out = d.side === 'N' ? z < pz0 + 4 : d.side === 'S' ? z >= pz1 - 4 : d.side === 'W' ? x < px0 + 4 : x >= px1 - 4;
    return out && a >= d.span0 - 2 - pad && a < d.span1 + 2 + pad;
  });
  ctx.lampSpots = [[px0 - 9, pz0 - 9], [px1 + 3, pz0 - 9], [px0 - 9, pz1 + 3], [px1 + 3, pz1 + 3]].map(([x, z]) => [x + 3, z + 3]);
  // places around the board for props: [x, z, side]; south (camera side) spots are for low props only
  ctx.spots = (step, dist, sides = 'NWES') => {
    const pts = [], r = ctx.rnd;
    const push = (x, z, s) => {
      if (x < 4 || z < 4 || x > X - 5 || z > Z - 5) return;
      if (ctx.nearDoor(x, z, 6)) return;
      if (ctx.lampSpots.some(([lx, lz]) => Math.abs(lx - x) < 11 && Math.abs(lz - z) < 11)) return;
      pts.push([x, z, s]);
    };
    if (sides.includes('N')) for (let x = px0 + 4; x < px1 - 4; x += step) push(x + Math.floor(r() * step * 0.5), pz0 - dist - Math.floor(r() * 4), 'N');
    if (sides.includes('S')) for (let x = px0 + 4; x < px1 - 4; x += step) push(x + Math.floor(r() * step * 0.5), pz1 + dist + Math.floor(r() * 4), 'S');
    if (sides.includes('W')) for (let z = pz0 + 4; z < pz1 - 4; z += step) push(px0 - dist - Math.floor(r() * 4), z + Math.floor(r() * step * 0.5), 'W');
    if (sides.includes('E')) for (let z = pz0 + 4; z < pz1 - 4; z += step) push(px1 + dist + Math.floor(r() * 4), z + Math.floor(r() * step * 0.5), 'E');
    return pts;
  };
  ctx.ground = (x, z) => Math.max(0, vol.top(x, z));

  B.terrain(ctx);
  buildPlinth(ctx);
  buildFloor(ctx);
  buildFeatures(ctx);
  buildBlockers(ctx);
  buildWalls(ctx);
  buildDoors(ctx);
  buildActors(ctx);
  buildSpill(ctx);
  for (const [lx, lz] of ctx.lampSpots) B.lamp(ctx, lx, lz);
  if (def.kit) placeKit(ctx, def.kit); else if (B.decor && !def.noDecor) B.decor(ctx);
  return ctx;
}

function buildPlinth(ctx) {
  const { vol, B, px0, px1, pz0, pz1, seed } = ctx;
  const y0 = B.plinthBottom ?? 0;
  for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) for (let y = y0; y < FY; y++) {
    const course = Math.floor(y / 3), brick = Math.floor((x + z + (course % 2) * 3) / 6);
    let col = jit(jit(B.plinth, 0.1, hash(brick, course, 5, seed)), 0.03, hash(x, y, z));
    if (B.plinthTint) col = B.plinthTint(ctx, x, y, z, col);
    vol.set(x, y, z, col);
  }
  if (B.underside) B.underside(ctx);
}

function buildFloor(ctx) {
  const { vol, B, W, H, tx, tz, seed, opts } = ctx;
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
      if (B.floorDetail) col = B.floorDetail(ctx, x, z, lx, lz, col);
      if (opts.grout === 'bevel') { if (nw && !se) col = shade(col, 1.08); else if (se) col = shade(col, 0.9); }
      else if (opts.grout === 'hairline' && nw) col = shade(col, 0.86);
      else if (opts.grout === 'dark' && ring) col = jit(shade(base, 0.8), 0.03, hash(x, 1, z));
      vol.set(x, FY - 1, z, col);
    }
  }
}

function buildFeatures(ctx) {
  const { vol, g, W, H, seed, opts, tx, tz } = ctx;
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) {
    const k = g.cells[r][c], x0 = tx(c), z0 = tz(r), cx = x0 + 7.5, cz = z0 + 7.5;
    const inner = (f) => { for (let lz = 1; lz < T - 1; lz++) for (let lx = 1; lx < T - 1; lx++) f(x0 + lx, z0 + lz, lx, lz); };
    if (k === '^') {
      inner((x, z, lx, lz) => { if (lx >= 2 && lx <= 13 && lz >= 2 && lz <= 13) vol.set(x, FY - 1, z, (lx === 2 || lx === 13 || lz === 2 || lz === 13) ? 0x3a3d42 : jit(0x5b6067, 0.05, hash(x, 0, z))); });
      for (const [ox, oz] of [[3, 3], [11, 3], [7, 7], [3, 11], [11, 11]]) {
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
      });
      // the grout ring takes a slightly deeper ice tone instead of the floor's grout
      for (let a = 0; a < T; a++) for (const [lx, lz] of [[a, 0], [a, T - 1], [0, a], [T - 1, a]]) vol.set(x0 + lx, FY - 1, z0 + lz, jit(lx === 0 || lz === 0 ? 0xadd8ea : 0xb6deee, 0.02, hash(lx, lz, c)));
    } else if (k === 'X') {
      for (let lz = 1; lz < T - 1; lz++) for (let lx = 1; lx < T - 1; lx++) {
        const x = x0 + lx, z = z0 + lz, light = ((lx >> 1) + (lz >> 1)) % 2 === 0;
        vol.set(x, FY - 1, z, mix(vol.get(x, FY - 1, z), light ? 0xf4f2ec : 0x1c1c20, light ? 0.42 : 0.32));
      }
    } else if (k === '=' || k === 'b') {
      const isG = (rr, cc) => rr >= 0 && cc >= 0 && rr < H && cc < W && '=b'.includes(g.cells[rr][cc]);
      const a0 = isG(r, c - 1) ? 0 : 3, a1 = isG(r, c + 1) ? T : T - 3;
      for (let a = a0; a < a1; a++) for (let b = 3; b <= 12; b++) {
        const x = x0 + a, z = z0 + b, fc = vol.get(x, FY - 1, z);
        vol.clear(x, FY - 1, z);
        vol.set(x, FY - 2, z, jit(shade(fc < 0 ? ctx.B.floorB : fc, 0.7), 0.04, hash(x, 6, z)));
      }
      if (k === 'b') {
        const bx = x0 + 3, bz = z0 + 3, by = FY - 1, bh = 10;
        vol.box(bx, by, bz, 10, bh, 10, (x, y, z) => {
          const ex = x === bx || x === bx + 9, ey = y === by || y === by + bh - 1, ez = z === bz || z === bz + 9;
          if ((ex && ey) || (ex && ez) || (ey && ez)) return 0x7a4314;
          if (y === by + bh - 1) return jit(0xe39a44, 0.05, hash(x, y, z));
          return (y - by) % 3 === 2 ? 0xb4641c : jit(0xd9842d, 0.05, hash(Math.floor(x / 4), y, z));
        });
      }
    }
  }
}

// Blocked tiles become biome scenery. `d` is the distance (in voxels) to the nearest walkable
// floor voxel; `dOut` is the distance to the plinth's outer edge.
function buildBlockers(ctx) {
  const { vol, g, W, H, tx, tz, px0, px1, pz0, pz1, B } = ctx;
  const nx = px1 - px0, nz = pz1 - pz0, INF = 1e9;
  const mask = new Uint8Array(nx * nz), dist = new Float32Array(nx * nz).fill(INF);
  const alone = new Uint8Array(nx * nz);
  const isAlone = (r, c) => ![[r - 1, c], [r + 1, c], [r, c - 1], [r, c + 1]].some(([a, b]) => g.blocked(a, b));
  let any = false;
  for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) {
    const c = Math.min(W - 1, Math.max(0, Math.floor((x - tx(0)) / T))), r = Math.min(H - 1, Math.max(0, Math.floor((z - tz(0)) / T)));
    const i = (z - pz0) * nx + (x - px0);
    const inBoard = x >= tx(0) && x < tx(W) && z >= tz(0) && z < tz(H);
    if (g.blocked(r, c)) { mask[i] = 1; any = true; alone[i] = isAlone(r, c) ? 1 : 0; }
    else if (inBoard) dist[i] = 0;
  }
  if (!any) { ctx.distAt = () => 0; return; }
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
  const at = (x, z) => (x >= px0 && x < px1 && z >= pz0 && z < pz1) ? (z - pz0) * nx + (x - px0) : -1;
  ctx.distAt = (x, z) => { const i = at(x, z); return i >= 0 && mask[i] ? dist[i] : 0; };
  ctx.inBlock = (x, z) => { const i = at(x, z); return i >= 0 && mask[i] === 1; };
  ctx.aloneAt = (x, z) => { const i = at(x, z); return i >= 0 && alone[i] === 1; };
  for (let z = pz0; z < pz1; z++) for (let x = px0; x < px1; x++) {
    const i = (z - pz0) * nx + (x - px0);
    if (!mask[i]) continue;
    for (let y = 0; y < vol.Y; y++) vol.clear(x, y, z);
    const dOut = Math.min(x - px0, px1 - 1 - x, z - pz0, pz1 - 1 - z);
    B.blocker(ctx, x, z, dist[i], dOut, alone[i] === 1);
    if (dist[i] > 1 && dist[i] < 3 && hash(x, 77, z) < 0.12) ctx.lip.push([x, z]);   // pit edges, for falling debris
  }
  const tiles = [];
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) if (g.blocked(r, c)) tiles.push({ r, c, x: tx(c), z: tz(r), alone: isAlone(r, c) });
  if (B.blockerProps) B.blockerProps(ctx, tiles);
}

function brickColor(ctx, x, y, z, along, line, h, base) {
  const course = Math.floor((y - FY) / 2), brick = Math.floor((along + (course % 2) * 2) / 4);
  const top = y === FY + h - 1;
  let col = top ? jit(ctx.B.cap, 0.04, hash(x, y, z)) : jit(jit(base, 0.07, hash(brick, course, line, ctx.seed)), 0.025, hash(x, y, z));
  if (ctx.B.wallTint) col = ctx.B.wallTint(ctx, x, y, z, top, col);
  return col;
}

const MEDUSA_FACE = [
  ' ssssssss ', 'ssFFFFFFss', 'sFFFFFFFFs', 'FFEEFFEEFF', 'FFFFNNFFFF', 'FFMMMMMMFF', ' FFFFFFFF ', '  FFFFFF  '];

function buildWalls(ctx) {
  const { vol, g, W, H, tx, tz, B } = ctx;
  const heightOf = (t, boundary) => t === 'm' ? 10 : boundary ? OUTER_H : WALL_H;
  for (let r = 0; r <= H; r++) for (let c = 0; c < W; c++) {
    const t = g.hE[r][c], L = tz(r), boundary = r === 0 || r === H;
    const zr = r === 0 ? [L - 3, L + 1] : r === H ? [L - 1, L + 3] : [L - 1, L + 1];
    if (isWall(t)) {
      const h = heightOf(t, boundary), base = t === 'm' ? 0x8d9a7c : B.wall;
      for (let y = FY; y < FY + h; y++) for (let z = zr[0]; z < zr[1]; z++) for (let x = tx(c) + 1; x < tx(c) + T - 1; x++)
        vol.set(x, y, z, brickColor(ctx, x, y, z, x - tx(c), L, h, base));
      if (t === 'm') medusaFace(ctx, tx(c) + 3, L + 1);
    } else if (t === 'g') gate(ctx, tx(c), L, 'x');
  }
  for (let r = 0; r < H; r++) for (let c = 0; c <= W; c++) {
    const t = g.vE[r][c], L = tx(c), boundary = c === 0 || c === W;
    const xr = c === 0 ? [L - 3, L + 1] : c === W ? [L - 1, L + 3] : [L - 1, L + 1];
    if (isWall(t)) {
      const h = heightOf(t, boundary), base = t === 'm' ? 0x8d9a7c : B.wall;
      for (let y = FY; y < FY + h; y++) for (let z = tz(r) + 1; z < tz(r) + T - 1; z++) for (let x = xr[0]; x < xr[1]; x++)
        vol.set(x, y, z, brickColor(ctx, x, y, z, z - tz(r), L + 1000, h, base));
    } else if (t === 'g') gate(ctx, L, tz(r), 'z');
  }
  // joints: flush with the walls that meet there
  for (let r = 0; r <= H; r++) for (let c = 0; c <= W; c++) {
    const inc = [r < H ? g.vE[r][c] : null, r > 0 ? g.vE[r - 1][c] : null, c < W ? g.hE[r][c] : null, c > 0 ? g.hE[r][c - 1] : null];
    let h = 0;
    const boundary = r === 0 || r === H || c === 0 || c === W;
    for (const t of inc) { if (!t || t === ' ') continue; h = Math.max(h, t === 'm' ? 10 : boundary ? OUTER_H : WALL_H); }
    if (!h) continue;
    const L = tx(c), N = tz(r);
    const xr = c === 0 ? [L - 3, L + 1] : c === W ? [L - 1, L + 3] : [L - 1, L + 1];
    const zr = r === 0 ? [N - 3, N + 1] : r === H ? [N - 1, N + 3] : [N - 1, N + 1];
    for (let y = FY; y < FY + h; y++) for (let z = zr[0]; z < zr[1]; z++) for (let x = xr[0]; x < xr[1]; x++) {
      const top = y === FY + h - 1;
      let col = top ? jit(B.cap, 0.04, hash(x, y, z)) : jit(jit(B.wall, 0.07, hash(Math.floor((y - FY) / 2), r * 31 + c, 77, ctx.seed)), 0.025, hash(x, y, z));
      if (B.wallTint) col = B.wallTint(ctx, x, y, z, top, col);
      vol.set(x, y, z, col);
    }
  }
}

function gate(ctx, x0, z0, axis) {
  const { vol } = ctx;
  for (let a = 1; a < T - 1; a++) for (let y = FY; y < FY + WALL_H; y++) for (let b = -1; b < 1; b++) {
    const rail = y === FY + WALL_H - 1 || y === FY + 3;
    if (!rail && a % 2 !== 0) continue;
    if (rail && b === -1 && y === FY + 3) continue;
    const x = axis === 'x' ? x0 + a : x0 + b, z = axis === 'x' ? z0 + b : z0 + a;
    vol.set(x, y, z, rail ? 0x5d646e : jit(0x454b54, 0.08, hash(x, y, z)));
  }
}

function medusaFace(ctx, x0, z) {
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
  for (let j = 0; j < 12; j++) if (hash(j, 1, x0) > 0.35) vol.set(x0 - 1 + j, FY + 10, z - 1 - (j % 2), jit(0x4f8a3c, 0.12, hash(j, 2, 3)));
  ctx.lights.push({ x: x0 + 5, y: FY + 7, z: z + 3, color: 0x7dff8a, intensity: 4, dist: 22 });
}

// ---------- doors ----------
// The world is flat: entrance and exit corridors stay at floor height and run off the board.
// Both are flanked by gateposts with lantern caps (gold at the exit). The entrance has a
// portcullis: raised while Theseus walks in, dropped behind him once he's on the board.
// The exit tile carries a faint checkerboard (built in buildFeatures), not a glow.
export function doorFrame(ctx, d) {
  const { vol, X, Z } = ctx;
  const { side, span0, span1, line, horiz } = d;
  const dir = side === 'N' || side === 'W' ? -1 : 1;
  const far = dir < 0 ? 0 : (horiz ? Z : X);
  return {
    dir, len: Math.abs(far - line),
    A: s => dir > 0 ? line + s : line - 1 - s,      // s = voxels outside the board edge
    put: (v, a, k, y, col, em = 0) => horiz ? v.set(k, y, a, col, em) : v.set(a, y, k, col, em),
    clr: (a, k, y) => horiz ? vol.clear(k, y, a) : vol.clear(a, y, k),
    pos: (a, k) => horiz ? [k, a] : [a, k],
  };
}
export const GATE_TOP = FY + OUTER_H + 8;
// The portcullis rises out of slots in the corridor floor behind Theseus. Open, only the
// slots show; closed, a two-deep row of spiked iron bars blocks the gap. (A gate hanging
// from above read as a thin line on side walls, which the camera sees edge-on.)
export const GATE_H = OUTER_H;
export function portcullis(ctx, d, v, open) {
  if (open) return;
  const f = doorFrame(ctx, d), { span0, span1 } = d;
  for (let s = 0; s < 3; s++) for (let k = span0 - 1; k < span1 + 1; k++) {
    const bar = (k - span0) % 2 === 1;
    for (let y = FY; y < FY + GATE_H; y++) {
      const rail = y === FY + 2 || y >= FY + GATE_H - 2;
      if (bar || rail) f.put(v, f.A(s), k, y, rail ? (y === FY + GATE_H - 1 ? 0x22262c : 0x3a3f46) : jit(0x30353c, 0.08, hash(k, y, s)));
    }
    if (bar && s === 1) { f.put(v, f.A(s), k, FY + GATE_H, 0xb8bec6); f.put(v, f.A(s), k, FY + GATE_H + 1, 0xe6e9ee); }   // spikes
  }
}
function gateSlots(ctx, d) {
  const f = doorFrame(ctx, d);
  for (let k = d.span0; k < d.span1; k++) f.put(ctx.vol, f.A(1), k, FY - 1, (k - d.span0) % 2 === 1 ? 0x1a1c1e : shade(ctx.B.path ?? ctx.B.floorB, 0.7));
}

function buildDoors(ctx) {
  const { vol, B } = ctx;
  for (const d of ctx.doors) {
    const { kind, span0, span1, horiz } = d;
    const f = doorFrame(ctx, d), { A, put, len } = f;
    const base = B.plinthBottom ?? 0, exit = kind === 'E';
    for (let s = 0; s < len; s++) for (let k = span0 - 6; k < span1 + 6; k++) for (let y = base; y < vol.Y; y++) f.clr(A(s), k, y);
    // flat corridor floor at board height, fading into the distance
    for (let s = 0; s < len; s++) for (let k = span0 - 6; k < span1 + 6; k++) {
      const inPath = k >= span0 && k < span1, edge = k >= span0 - 2 && k < span1 + 2;
      if (B.corridorBase) B.corridorBase(ctx, f, d, A(s), k, s);
      else if (inPath || edge) for (let y = base; y < FY - 1; y++) put(vol, A(s), k, y, B.plinth);
      if (inPath) {
        const fade = Math.max(0.5, 1 - s / (len * 1.6));
        put(vol, A(s), k, FY - 1, jit(shade(B.path ?? B.floorB, fade * ((s >> 2) % 2 ? 0.96 : 1)), 0.04, hash(s, k, 3)));
      } else if (edge) {
        const h = s < 8 ? OUTER_H - 2 : 2;
        for (let y = FY - 1; y < FY + h; y++) put(vol, A(s), k, y, y === FY + h - 1 ? jit(B.cap, 0.04, hash(s, y, k)) : y < FY ? B.plinth : brickColor(ctx, A(s), y, k, s, k, 99, B.wall));
      }
    }
    // gateposts with lantern caps
    const glow = exit ? 0xffd27a : (B.doorGlow ?? 0x6fe3ef);
    for (const k0 of [span0 - 4, span1]) {
      for (let s = -1; s < 3; s++) for (let k = k0; k < k0 + 4; k++) for (let y = FY; y < GATE_TOP; y++)
        put(vol, A(s), k, y, y === GATE_TOP - 1 ? jit(B.cap, 0.04, hash(s, y, k)) : jit(shade(B.post, (Math.floor((y - FY) / 3) % 2) ? 0.92 : 1), 0.04, hash(s, y, k)));
      for (let s = 0; s < 2; s++) for (let k = k0 + 1; k < k0 + 3; k++) { put(vol, A(s), k, GATE_TOP, glow, 1); put(vol, A(s), k, GATE_TOP + 1, 0x2a2d33); }
      const [lx, lz] = f.pos(A(1), k0 + 2);
      ctx.lights.push({ x: lx, y: GATE_TOP + 2, z: lz, color: glow, intensity: exit ? 5 : 6, dist: 30 });
    }
    if (!exit) { gateSlots(ctx, d); if (!ctx.def.animGate) portcullis(ctx, d, vol, ctx.def.gateOpen); }
  }
}

function buildActors(ctx) {
  const { vol, g, W, H, tx, tz } = ctx;
  for (let r = 0; r < H; r++) for (let c = 0; c < W; c++) {
    const k = g.cells[r][c], x0 = tx(c), z0 = tz(r);
    if (k === 'T') theseus(vol, x0 + 4, z0 + 4, FY);
    else if (k === 'M') minotaur(vol, x0 + 2, z0 + 2, FY);
  }
}
export function theseus(vol, bx, bz, y0) {
  vol.box(bx, y0, bz, 8, 8, 8, (x, y, z) => y < y0 + 2 ? 0x2d6db6 : y === y0 + 7 ? jit(0x86c6ff, 0.03, hash(x, y, z)) : jit(0x50a8fb, 0.03, hash(x, y, z)));
  for (const ex of [bx + 2, bx + 5]) { vol.set(ex, y0 + 4, bz + 7, 0x0e1a2a); vol.set(ex, y0 + 5, bz + 7, 0xffffff); }
}
export function minotaur(vol, bx, bz, y0) {
  const top = y0 + 10;
  vol.box(bx, y0, bz, 12, 10, 12, (x, y, z) => y < y0 + 2 ? 0xa31414 : y === top - 1 ? jit(0xff4b3e, 0.03, hash(x, y, z)) : jit(0xef2222, 0.035, hash(x, y, z)));
  vol.box(bx + 3, y0 + 1, bz + 12, 6, 4, 1, (x, y, z) => jit(0xc81a1a, 0.03, hash(x, y, z)));
  vol.set(bx + 4, y0 + 3, bz + 12, 0x2a0606); vol.set(bx + 7, y0 + 3, bz + 12, 0x2a0606);
  for (const yy of [y0 + 1, y0 + 2]) { vol.set(bx + 5, yy, bz + 13, 0xf2c544); vol.set(bx + 6, yy, bz + 13, 0xf2c544); }
  for (const [ex, dir] of [[bx + 2, 1], [bx + 8, -1]]) {
    vol.set(ex, y0 + 6, bz + 11, 0x1a0505); vol.set(ex + 1, y0 + 6, bz + 11, 0x1a0505);
    vol.set(dir > 0 ? ex + 1 : ex, y0 + 6, bz + 11, 0xfff6d0);
    vol.set(ex, y0 + 7 + (dir > 0 ? 0 : 1), bz + 11, 0x7a0d0d); vol.set(ex + 1, y0 + 7 + (dir > 0 ? 1 : 0), bz + 11, 0x7a0d0d);
  }
  for (const [hx, out] of [[bx, -1], [bx + 10, 1]]) {
    const hz = bz + 5, horn = 0xf1e9d6;
    vol.box(hx, top, hz, 2, 1, 2, horn);
    vol.box(hx + out, top + 1, hz, 2, 1, 2, horn);
    const tx = hx + out * 2 + (out > 0 ? 0 : 1);
    vol.box(tx, top + 2, hz, 1, 2, 2, horn);
    vol.set(tx, top + 4, hz, 0xffffff); vol.set(tx, top + 4, hz + 1, 0xffffff);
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

// Kit: props laid out left to right along the south margin.
function placeKit(ctx, kit) {
  const { vol, tx, W, pz1 } = ctx;
  const z = pz1 + 18;
  let x = tx(0) - 2;
  const span = (tx(W) + 2) - x;
  const step = span / kit.length;
  // a flat display strip so props don't sink into water or bushes (sky keeps its clouds)
  if (!ctx.B.kitKeepGround) {
    const gy = FY - 4, top = shade(ctx.B.floorB, 0.78);
    for (let zz = z - 10; zz < z + 11; zz++) for (let xx = x - 2; xx < x + span + 2; xx++) {
      for (let y = gy + 1; y < vol.Y; y++) vol.clear(xx, y, zz);
      for (let y = 0; y < gy; y++) if (!vol.solid(xx, y, zz)) vol.set(xx, y, zz, ctx.B.plinth);
      vol.set(xx, gy, zz, (zz === z - 10 || zz === z + 10) ? shade(top, 0.85) : jit(top, 0.05, hash(xx >> 2, 1, zz >> 2)));
    }
  }
  kit.forEach((item, i) => {
    const cx = Math.round(x + step * (i + 0.5)), g = ctx.ground(cx, z);
    vol.clearBox(cx - 9, g + 1, z - 9, 18, 40, 18);
    item.build(ctx, cx, z, g);
  });
}
