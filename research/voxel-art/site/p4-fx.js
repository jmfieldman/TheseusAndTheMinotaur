// Page 4: moving elements. Liquids get animated shaders; everything else is small voxel
// particles (instanced cubes), simple flapping creatures, rotating gears and drifting clouds.
// Each effect is { update(t, dt) } and only touches its own meshes, so the static board mesh
// never rebuilds.
import * as THREE from 'three';
import { FY, Volume, meshVolume, TAGS } from './p4-engine.js';
import * as P from './p4-props.js';

// ---------- liquid materials ----------
export const uTime = { value: 0 };
const NOISE = `
float h21(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
  return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y); }
float fbm2(vec2 p){ return vn(p) * 0.6 + vn(p * 2.1 + 3.7) * 0.3 + vn(p * 4.3 + 1.3) * 0.1; }
`;
// Shading is sampled per voxel column (floor of the world position), so the motion stays blocky.
const LIQUID = {
  // surf: crests roll in toward the board (from +x/+z), with foam on the crest
  [TAGS.SURF]: `{ vec2 p = floor(vWP.xz) + 0.5; float n = fbm2(p * 0.12 + vec2(uTime * 0.2, uTime * 0.15));
    float band = sin(dot(p, normalize(vec2(-1.0, -0.8))) * 0.3 - uTime * 1.7 + n * 2.5) * 0.5 + 0.5;
    float crest = smoothstep(0.86, 0.97, band);
    diffuseColor.rgb = mix(diffuseColor.rgb * (0.88 + 0.24 * n), vec3(0.93, 0.98, 1.0), crest * 0.8); }`,
  // calm water: slow drifting light
  [TAGS.CALM]: `{ vec2 p = floor(vWP.xz) + 0.5; float n = fbm2(p * 0.15 + vec2(uTime * 0.08, -uTime * 0.06));
    diffuseColor.rgb *= 0.86 + 0.3 * n; diffuseColor.rgb += vec3(0.05, 0.09, 0.08) * smoothstep(0.7, 0.85, n); }`,
  [TAGS.LAVA]: `{ vec2 p = floor(vWP.xz) + 0.5; float n = fbm2(p * 0.07 + vec2(uTime * 0.07, -uTime * 0.05));
    float h = fbm2(p * 0.16 - vec2(uTime * 0.12, uTime * 0.08));
    diffuseColor.rgb = diffuseColor.rgb * (0.42 + 0.62 * n) + vec3(0.75, 0.42, 0.1) * smoothstep(0.7, 0.86, h); }`,
  [TAGS.STYX]: `{ vec2 p = floor(vWP.xz) + 0.5; float n = fbm2(p * 0.09 + vec2(uTime * 0.04, uTime * 0.05));
    float h = fbm2(p * 0.2 + vec2(-uTime * 0.09, uTime * 0.06));
    diffuseColor.rgb = diffuseColor.rgb * (0.6 + 0.7 * n) + vec3(0.25, 1.1, 0.95) * smoothstep(0.7, 0.86, h); }`,
  [TAGS.MAGMA]: `{ vec2 p = floor(vWP.xz) + 0.5; float n = fbm2(p * 0.06 + vec2(uTime * 0.05, uTime * 0.03));
    float h = fbm2(p * 0.14 - vec2(uTime * 0.08, -uTime * 0.1));
    diffuseColor.rgb = diffuseColor.rgb * (0.45 + 0.7 * n) + vec3(0.8, 0.12, 0.04) * smoothstep(0.7, 0.86, h); }`,
  [TAGS.ICEWATER]: `{ vec2 p = floor(vWP.xz) + 0.5; float n = fbm2(p * 0.2 + vec2(uTime * 0.1, uTime * 0.05));
    diffuseColor.rgb *= 0.85 + 0.3 * n; }`,
};
const GLOWING = new Set([TAGS.LAVA, TAGS.STYX, TAGS.MAGMA]);
export const liquidMats = {};
for (const [tag, code] of Object.entries(LIQUID)) {
  const m = GLOWING.has(+tag) ? new THREE.MeshBasicMaterial({ vertexColors: true }) : new THREE.MeshLambertMaterial({ vertexColors: true });
  m.onBeforeCompile = (sh) => {
    sh.uniforms.uTime = uTime;
    sh.vertexShader = sh.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vWP;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvWP = (modelMatrix * vec4(transformed, 1.0)).xyz;');
    sh.fragmentShader = sh.fragmentShader.replace('#include <common>', '#include <common>\nvarying vec3 vWP;\nuniform float uTime;\n' + NOISE)
      .replace('#include <color_fragment>', '#include <color_fragment>\n' + code);
  };
  m.customProgramCacheKey = () => 'liquid-' + tag;
  liquidMats[tag] = m;
}

// ---------- instanced voxel particles ----------
const CUBE = new THREE.BoxGeometry(1, 1, 1);
const partLit = new THREE.MeshLambertMaterial();
const partGlow = new THREE.MeshBasicMaterial();
const dummy = new THREE.Object3D(), tmpC = new THREE.Color();

// A pool of n particles. spawn(q, t) fills a dead particle and returns true to bring it to
// life; step(q, dt, t) moves it and sets q.dead when done. q.col is [r, g, b] (can exceed 1 to glow).
function particles(scene, n, glow, spawn, step) {
  const mesh = new THREE.InstancedMesh(CUBE, glow ? partGlow : partLit, n);
  mesh.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
  mesh.castShadow = !glow; mesh.frustumCulled = false;
  for (let i = 0; i < n; i++) mesh.setColorAt(i, tmpC.setRGB(1, 1, 1));
  scene.add(mesh);
  const pool = Array.from({ length: n }, () => ({ dead: true }));
  return {
    update(t, dt) {
      for (let i = 0; i < n; i++) {
        const q = pool[i];
        if (q.dead) { q.rx = q.ry = q.rz = 0; q.sx = q.sy = q.sz = undefined; q.s = 1; q.dead = !spawn(q, t); if (q.dead) { dummy.scale.set(0, 0, 0); dummy.position.set(0, -99, 0); dummy.updateMatrix(); mesh.setMatrixAt(i, dummy.matrix); continue; } q.age = 0; }
        q.age += dt; step(q, dt, t);
        if (q.dead) { dummy.scale.set(0, 0, 0); dummy.updateMatrix(); mesh.setMatrixAt(i, dummy.matrix); continue; }
        dummy.position.set(q.x, q.y, q.z);
        dummy.rotation.set(q.rx || 0, q.ry || 0, q.rz || 0);
        dummy.scale.set(q.sx ?? q.s ?? 1, q.sy ?? q.s ?? 1, q.sz ?? q.s ?? 1);
        dummy.updateMatrix(); mesh.setMatrixAt(i, dummy.matrix);
        mesh.setColorAt(i, tmpC.setRGB(q.col[0], q.col[1], q.col[2]));
      }
      mesh.instanceMatrix.needsUpdate = true; mesh.instanceColor.needsUpdate = true;
    },
  };
}
const R = Math.random, between = (a, b) => a + R() * (b - a), pickOne = a => a[Math.floor(R() * a.length)];
const hexRGB = (h, k = 1) => [((h >> 16) & 255) / 255 * k, ((h >> 8) & 255) / 255 * k, (h & 255) / 255 * k];
const lerp3 = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
// a rate in events per second, turned into a chance for this frame
const chance = (rate, dt) => R() < rate * dt;

// ---------- effect library ----------
// Each takes (scene, ctx, opts) and returns { update(t, dt) }.
const FX = {
  // snow drifting down across the whole scene, pushed by a light wind
  snow(scene, ctx, o = {}) {
    const top = FY + 40;
    return particles(scene, o.n ?? 420, false, (q) => {
      q.x = between(-10, ctx.X + 10); q.z = between(-10, ctx.Z + 10); q.y = q.first === undefined ? between(0, top) : top; q.first = 1;
      q.vy = -between(5, 9); q.ph = R() * 6; q.s = between(0.45, 0.8); q.col = [1, 1, 1.05]; return true;
    }, (q, dt, t) => {
      q.y += q.vy * dt; q.x += (2.5 + Math.sin(t * 1.3 + q.ph) * 3) * dt; q.z += Math.cos(t * 0.9 + q.ph) * 1.5 * dt;
      if (q.y < FY - 4) q.dead = true;
    });
  },
  // wind gusts: a burst of pale streaks racing across, then gone
  gusts(scene, ctx, o = {}) {
    let next = 0.5, band = null;
    return particles(scene, o.n ?? 40, false, (q, t) => {
      if (t >= next && !band) { band = { z: between(10, ctx.Z - 10), y: FY + between(2, 12), left: 18 }; next = t + between(o.every?.[0] ?? 2.2, o.every?.[1] ?? 4); }
      if (!band) return false;
      q.x = -between(5, 40); q.z = band.z + between(-10, 10); q.y = band.y + between(-3, 3); q.vx = between(55, 80); q.sx = between(4, 9); q.sy = q.sz = 0.35;
      q.col = o.col ?? [0.93, 0.96, 1.0]; q.ph = R() * 6;
      if (--band.left <= 0) band = null; return true;
    }, (q, dt, t) => {
      q.x += q.vx * dt; q.z += Math.sin(t * 3 + q.ph) * 4 * dt; q.y += Math.cos(t * 2 + q.ph) * 1.5 * dt;
      if (q.x > ctx.X + 10) q.dead = true;
    });
  },
  // leaves or petals spinning down and settling for a moment
  leaves(scene, ctx, o = {}) {
    const pal = (o.pal ?? [0xd88a2a, 0xe8b440, 0xb84a22, 0x6a9a3a]).map(h => hexRGB(h));
    return particles(scene, o.n ?? 70, false, (q) => {
      if (q.first && !chance(o.rate ?? 14, 1 / 30)) return false;
      q.x = between(0, ctx.X); q.z = between(0, ctx.Z); q.y = q.first ? FY + between(18, 30) : between(FY, FY + 30); q.first = 1;
      q.vy = -between(2.5, 4.5); q.ph = R() * 6; q.sw = between(2, 5); q.sx = q.sz = o.size ?? 1; q.sy = 0.3; q.col = pickOne(pal); q.rest = 0; return true;
    }, (q, dt, t) => {
      const ground = Math.max(FY - 1, ctx.vol.top(Math.floor(q.x), Math.floor(q.z))) + 1.2;
      if (q.y > ground) {
        q.y += q.vy * dt; q.x += Math.sin(t * 1.6 + q.ph) * q.sw * dt + 1.2 * dt; q.z += Math.cos(t * 1.1 + q.ph) * q.sw * 0.6 * dt;
        q.rx = Math.sin(t * 3 + q.ph) * 0.9; q.ry += dt * 2; q.rz = Math.cos(t * 2.5 + q.ph) * 0.7;
      } else { q.rx = q.rz = 0; q.rest += dt; if (q.rest > 2) q.dead = true; }
    });
  },
  // blinking glow specks that wander
  fireflies(scene, ctx, o = {}) {
    const c = hexRGB(o.col ?? 0xd8ff6a, 2.4);
    return particles(scene, o.n ?? 36, true, (q) => {
      q.x = between(0, ctx.X); q.z = between(0, ctx.Z); q.y = FY + between(o.low ?? 1, o.high ?? 9); q.ph = R() * 6; q.w = between(1.5, 3); q.s = 0.5; q.col = c; q.life = between(5, 10); return true;
    }, (q, dt, t) => {
      q.x += Math.sin(t * 0.7 + q.ph) * 2 * dt; q.z += Math.cos(t * 0.6 + q.ph * 1.3) * 2 * dt; q.y += Math.sin(t * 1.1 + q.ph) * 0.8 * dt;
      const b = Math.pow(Math.max(0, Math.sin(t * q.w + q.ph)), 3);
      q.col = [c[0] * b, c[1] * b, c[2] * b]; q.s = 0.35 + 0.25 * b;
      if (q.age > q.life) q.dead = true;
    });
  },
  // slow dust motes catching the light
  dust(scene, ctx, o = {}) {
    return particles(scene, o.n ?? 50, true, (q) => {
      q.x = between(ctx.px0 ?? 0, ctx.px1 ?? ctx.X); q.z = between(ctx.pz0 ?? 0, ctx.pz1 ?? ctx.Z); q.y = FY + between(2, 20); q.ph = R() * 6; q.s = 0.3; q.life = between(6, 12); return true;
    }, (q, dt, t) => {
      q.x += Math.sin(t * 0.3 + q.ph) * 0.8 * dt; q.y += Math.sin(t * 0.5 + q.ph) * 0.4 * dt - 0.15 * dt; q.z += Math.cos(t * 0.25 + q.ph) * 0.6 * dt;
      const fade = Math.min(1, q.age / 1.5, (q.life - q.age) / 1.5) * (0.6 + 0.4 * Math.sin(t * 2 + q.ph));
      q.col = [1.1 * fade, 1.0 * fade, 0.8 * fade];
      if (q.age > q.life) q.dead = true;
    });
  },
  // sparks or embers rising from points (fires, lava)
  embers(scene, ctx, o = {}) {
    const pts = o.points; if (!pts.length) return null;
    const hot = hexRGB(o.hot ?? 0xffd060, 2.6), cold = hexRGB(o.cold ?? 0xb83a10, 0.6);
    return particles(scene, o.n ?? 60, true, (q) => {
      if (!chance((o.rate ?? 5) * pts.length, 1 / 30 / 60 * 60)) return false;
      const p = pickOne(pts); q.x = p[0] + between(-2, 2); q.y = p[1]; q.z = p[2] + between(-2, 2);
      q.vy = between(o.vy?.[0] ?? 5, o.vy?.[1] ?? 9); q.ph = R() * 6; q.life = between(1.2, 2.4); q.s = between(0.3, 0.55); return true;
    }, (q, dt, t) => {
      q.y += q.vy * dt; q.x += Math.sin(t * 3 + q.ph) * 2 * dt; q.z += Math.cos(t * 2.6 + q.ph) * 2 * dt;
      q.col = lerp3(hot, cold, Math.min(1, q.age / q.life));
      if (q.age > q.life) q.dead = true;
    });
  },
  // lava (or magma) bursts: blobs thrown up from the surface, falling back
  bursts(scene, ctx, o = {}) {
    const pts = o.points; if (!pts.length) return null;
    const hot = hexRGB(o.hot ?? 0xffe070, 2.8), mid = hexRGB(o.mid ?? 0xff7a1a, 1.8), cold = hexRGB(o.cold ?? 0x5a1a08, 0.8);
    let next = 0, burst = null;
    return particles(scene, o.n ?? 60, true, (q, t) => {
      if (t >= next && !burst) { const p = pickOne(pts); burst = { p, left: Math.floor(between(8, 14)) }; next = t + between(o.every?.[0] ?? 0.4, o.every?.[1] ?? 1.1); }
      if (!burst) return false;
      const a = R() * Math.PI * 2, sp = between(2, 6);
      q.x = burst.p[0]; q.y = burst.p[1] + 0.5; q.z = burst.p[2]; q.y0 = burst.p[1];
      q.vx = Math.cos(a) * sp; q.vz = Math.sin(a) * sp; q.vy = between(o.vy?.[0] ?? 12, o.vy?.[1] ?? 20); q.s = between(0.7, 1.1);
      if (--burst.left <= 0) burst = null; return true;
    }, (q, dt) => {
      q.vy -= 38 * dt; q.x += q.vx * dt; q.y += q.vy * dt; q.z += q.vz * dt;
      const k = Math.min(1, q.age / 1.1);
      q.col = k < 0.4 ? lerp3(hot, mid, k / 0.4) : lerp3(mid, cold, (k - 0.4) / 0.6);
      if (q.y < q.y0 && q.vy < 0) q.dead = true;
    });
  },
  // smoke or steam: rising, growing, fading cubes
  smoke(scene, ctx, o = {}) {
    const pts = o.points; if (!pts.length) return null;
    return particles(scene, o.n ?? 50, false, (q) => {
      if (!chance(3 * pts.length, 1 / 30)) return false;
      const p = pickOne(pts); q.x = p[0] + between(-1, 1); q.y = p[1]; q.z = p[2] + between(-1, 1); q.steam = p[3];
      q.vy = between(3, 5); q.ph = R() * 6; q.life = between(2.2, 3.4); return true;
    }, (q, dt, t) => {
      q.y += q.vy * dt; q.x += (1.2 + Math.sin(t + q.ph)) * dt; q.vy *= 0.995;
      const k = q.age / q.life; q.s = 0.8 + k * 2.4; q.ry += dt * 0.5;
      const g = q.steam ? 0.95 - k * 0.2 : 0.42 - k * 0.15; q.col = [g, g, g * (q.steam ? 1.02 : 0.98)];
      if (k > 1) q.dead = true;
    });
  },
  // bursts of bright sparks that fall with gravity (anvils, furnaces)
  sparks(scene, ctx, o = {}) {
    const pts = o.points; if (!pts.length) return null;
    let next = 0.3, burst = null;
    const hot = hexRGB(0xfff2a0, 3), cold = hexRGB(0xff6a10, 1);
    return particles(scene, o.n ?? 40, true, (q, t) => {
      if (t >= next && !burst) { burst = { p: pickOne(pts), left: 12 }; next = t + between(1.2, 2.6); }
      if (!burst) return false;
      const a = R() * Math.PI * 2, sp = between(4, 10);
      q.x = burst.p[0]; q.y = burst.p[1]; q.z = burst.p[2]; q.vx = Math.cos(a) * sp; q.vz = Math.sin(a) * sp; q.vy = between(4, 12); q.s = 0.3; q.life = between(0.4, 0.8);
      if (--burst.left <= 0) burst = null; return true;
    }, (q, dt) => {
      q.vy -= 30 * dt; q.x += q.vx * dt; q.y += q.vy * dt; q.z += q.vz * dt;
      q.col = lerp3(hot, cold, Math.min(1, q.age / q.life));
      if (q.age > q.life) q.dead = true;
    });
  },
  // fountain spray: droplets up and back into the basin
  spray(scene, ctx, o = {}) {
    const pts = o.points; if (!pts.length) return null;
    return particles(scene, o.n ?? 50, false, (q) => {
      if (!chance(30 * pts.length, 1 / 30)) return false;
      const p = pickOne(pts), a = R() * Math.PI * 2, sp = between(0.8, 2.4);
      q.x = p[0]; q.y = p[1]; q.z = p[2]; q.y0 = p[1] - 6; q.vx = Math.cos(a) * sp; q.vz = Math.sin(a) * sp; q.vy = between(5, 8); q.s = 0.4; q.col = [0.75, 0.9, 1.05]; return true;
    }, (q, dt) => {
      q.vy -= 18 * dt; q.x += q.vx * dt; q.y += q.vy * dt; q.z += q.vz * dt;
      if (q.y < q.y0) q.dead = true;
    });
  },
  // bubbles rising out of still water and popping
  bubbles(scene, ctx, o = {}) {
    const pts = o.points; if (!pts.length) return null;
    return particles(scene, o.n ?? 30, false, (q) => {
      if (!chance(1.2 * Math.min(40, pts.length), 1 / 30)) return false;
      const p = pickOne(pts); q.x = p[0]; q.y = p[1] + 0.6; q.z = p[2]; q.top = p[1] + between(1.2, 3); q.s = 0.4; q.col = [0.85, 0.97, 1.0]; return true;
    }, (q, dt, t) => {
      q.y += 1.6 * dt; q.x += Math.sin(t * 6 + q.z) * 0.3 * dt;
      if (q.y > q.top) q.dead = true;
    });
  },
  // glowing souls rising in slow spirals
  wisps(scene, ctx, o = {}) {
    const pts = o.points?.length ? o.points : [[ctx.X / 2, FY - 6, ctx.Z / 2]];
    const c = hexRGB(o.col ?? 0x8ffff0, 2.2);
    return particles(scene, o.n ?? 40, true, (q) => {
      if (!chance(4, 1 / 30)) return false;
      const p = pickOne(pts); q.cx = p[0]; q.cz = p[2]; q.y = p[1] + 1; q.r = between(0.5, 3); q.ph = R() * 6; q.life = between(4, 7); q.s = 0.5; return true;
    }, (q, dt, t) => {
      q.y += 2.2 * dt; q.x = q.cx + Math.cos(t * 1.2 + q.ph) * q.r; q.z = q.cz + Math.sin(t * 1.2 + q.ph) * q.r; q.r += dt * 0.6;
      const f = Math.min(1, q.age, (q.life - q.age)); q.col = [c[0] * f, c[1] * f, c[2] * f];
      if (q.age > q.life) q.dead = true;
    });
  },
  // debris crumbling off a pit edge and falling into the dark
  debris(scene, ctx, o = {}) {
    const pts = (ctx.lip || []).map(([x, z]) => [x, ctx.vol.top(x, z) + 1, z]);
    if (!pts.length) return null;
    const c = hexRGB(o.col ?? 0x8a8478);
    return particles(scene, o.n ?? 20, false, (q) => {
      if (!chance(1.5, 1 / 30)) return false;
      const p = pickOne(pts); q.x = p[0]; q.y = p[1]; q.z = p[2]; q.vy = 0; q.vx = between(-1, 1); q.vz = between(-1, 1); q.s = between(0.5, 1); q.col = c; return true;
    }, (q, dt) => {
      q.vy -= 30 * dt; q.y += q.vy * dt; q.x += q.vx * dt; q.z += q.vz * dt; q.rx += dt * 4;
      const k = Math.max(0, Math.min(1, q.y / FY)); q.col = [c[0] * k, c[1] * k, c[2] * k];
      if (q.y < 0) q.dead = true;
    });
  },
};

// ---------- flapping creatures: gulls, bats, butterflies ----------
function flock(scene, ctx, o) {
  const n = o.n ?? 5, birds = [];
  const body = new THREE.MeshLambertMaterial({ color: o.body }), wing = new THREE.MeshLambertMaterial({ color: o.wing ?? o.body }), head = new THREE.MeshLambertMaterial({ color: o.head ?? o.body });
  const sc = o.scale ?? 1;
  const perches = (o.perches || []).slice();
  for (let i = 0; i < n; i++) {
    const g = new THREE.Group();
    const b = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 3), body); g.add(b);
    const h = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), head); h.position.set(0, 0.4, 1.8); g.add(h);
    if (o.beak) { const k = new THREE.Mesh(new THREE.BoxGeometry(0.5, 0.4, 0.8), new THREE.MeshLambertMaterial({ color: o.beak })); k.position.set(0, 0.3, 2.6); g.add(k); }
    const wings = [-1, 1].map(s => { const p = new THREE.Group(); p.position.set(s * 0.5, 0.3, 0); const m = new THREE.Mesh(new THREE.BoxGeometry(3, 0.3, 1.6), wing); m.position.set(s * 1.5, 0, 0); p.add(m); g.add(p); return p; });
    g.scale.setScalar(sc); g.traverse(m => { if (m.isMesh) m.castShadow = true; });
    scene.add(g);
    birds.push({ g, wings, ph: R() * 6, cx: between(ctx.X * 0.3, ctx.X * 0.7), cz: between(ctx.Z * 0.3, ctx.Z * 0.7), r: between(o.radius?.[0] ?? 25, o.radius?.[1] ?? 45), h: FY + between(o.height?.[0] ?? 18, o.height?.[1] ?? 30), sp: between(0.25, 0.45) * (R() < 0.5 ? -1 : 1), mode: 'fly', until: between(3, 9), x: 0, y: 0, z: 0 });
  }
  return {
    update(t, dt) {
      for (const b of birds) {
        let tx, ty, tz, flap = true;
        if (b.mode === 'fly') {
          const a = t * b.sp + b.ph;
          tx = b.cx + Math.cos(a) * b.r; tz = b.cz + Math.sin(a) * b.r * 0.7; ty = b.h + Math.sin(t * 0.7 + b.ph) * 2;
          if (o.erratic) { tx += Math.sin(t * 5 + b.ph) * 3; ty += Math.sin(t * 7 + b.ph) * 2; }
          if (t > b.until && perches.length) { b.mode = 'land'; b.perch = pickOne(perches); b.from = [b.x, b.y, b.z]; b.t0 = t; }
        } else if (b.mode === 'land') {
          const u = Math.min(1, (t - b.t0) / 2.5), e = u * u * (3 - 2 * u);
          tx = b.from[0] + (b.perch[0] - b.from[0]) * e; tz = b.from[2] + (b.perch[2] - b.from[2]) * e; ty = b.from[1] + (b.perch[1] - b.from[1]) * e + Math.sin(u * Math.PI) * 4;
          if (u >= 1) { b.mode = 'sit'; b.until = t + between(2.5, 6); }
        } else if (b.mode === 'sit') {
          [tx, ty, tz] = b.perch; flap = false;
          if (t > b.until) { b.mode = 'fly'; b.until = t + between(6, 14); }
        }
        if (b.x === 0 && b.y === 0) { b.x = tx; b.y = ty; b.z = tz; }
        const k = b.mode === 'fly' ? Math.min(1, dt * 3) : 1;
        const dx = tx - b.x, dz = tz - b.z;
        b.x += dx * k; b.y += (ty - b.y) * k; b.z += dz * k;
        b.g.position.set(b.x, b.y, b.z);
        if (Math.abs(dx) + Math.abs(dz) > 0.01) b.g.rotation.y = Math.atan2(dx, dz);
        const f = flap ? Math.sin(t * (o.flapRate ?? 9) + b.ph) * 0.8 : 1.35;
        b.wings[0].rotation.z = f; b.wings[1].rotation.z = -f;
      }
    },
  };
}

// ---------- rotating gears and drifting clouds (their own meshes) ----------
function voxelMesh(vol, mats) {
  const { lit, glow } = meshVolume(vol, true);
  const g = new THREE.Group();
  const m = new THREE.Mesh(lit, mats.lit); m.castShadow = true; m.receiveShadow = true;
  g.add(m, new THREE.Mesh(glow, mats.glow));
  return g;
}
function gears(scene, ctx, mats) {
  const list = (ctx.dyn || []).filter(d => d.kind === 'gear');
  if (!list.length) return null;
  const items = list.map(d => {
    const B = d.R + 3, S = 2 * B + 2, v = new Volume(S, S, S);
    P.gear(v, B, B, B, { ...d, axis: d.axis ?? 'y' });
    const mesh = voxelMesh(v, mats);
    const pivot = new THREE.Group(); pivot.add(mesh); mesh.position.set(-B, -B, -B);
    pivot.position.set(d.cx, d.cy + (d.axis === 'z' ? 0 : 0), d.cz);
    scene.add(pivot);
    return { pivot, d };
  });
  return { update(t) { for (const { pivot, d } of items) { const a = t * d.speed; if ((d.axis ?? 'y') === 'y') pivot.rotation.y = a; else if (d.axis === 'z') pivot.rotation.z = a; else pivot.rotation.x = a; } } };
}
function clouds(scene, ctx, mats, o = {}) {
  const puffs = [];
  for (let i = 0; i < (o.n ?? 7); i++) {
    const v = new Volume(30, 14, 22); P.cloud(v, 15, 5, 11, { R: between(4, 6), n: 5, seed: i + 3 });
    const m = voxelMesh(v, mats);
    m.children.forEach(c => { c.castShadow = false; });
    scene.add(m);
    // lanes north and south of the terrace, so puffs never pass through the floating island
    const north = i % 2 === 0, z0 = ctx.pz0 ?? ctx.Z * 0.3, z1 = ctx.pz1 ?? ctx.Z * 0.7;
    const z = north ? between(-12, Math.max(-11, z0 - 26)) : between(z1 - 6, Math.max(z1 - 5, ctx.Z - 16));
    puffs.push({ m, x: between(-30, ctx.X), y: between(o.y?.[0] ?? 3, o.y?.[1] ?? 7), z, sp: between(2.5, 5) });
  }
  return { update(t, dt) { for (const p of puffs) { p.x += p.sp * dt; if (p.x > ctx.X + 5) p.x = -35; p.m.position.set(p.x, p.y + Math.sin(t * 0.4 + p.z) * 0.5, p.z); } } };
}

// ---------- per-biome recipes ----------
// Which effects each biome runs. `pts` collects emitter positions from the scene.
export function buildFx(scene, ctx, B, mats, lightsList) {
  const fx = [];
  const add = f => { if (f) fx.push(f); };
  const dynPts = kind => (ctx.dyn || []).filter(d => d.kind === kind).map(d => [d.x, d.y, d.z, d.steam]);
  const liquid = (tag, max = 160) => {
    const pts = [], vol = ctx.vol, { X, Y, Z } = vol;
    for (let k = 0; k < 6000 && pts.length < max; k++) {
      const x = Math.floor(R() * X), z = Math.floor(R() * Z), y = vol.top(x, z);
      if (y >= 0 && vol.t[vol.idx(x, y, z)] === tag) pts.push([x + 0.5, y + 1, z + 0.5]);
    }
    return pts;
  };
  const firePts = lightsList.filter(l => l.fire).map(l => [l.x, l.y - 2, l.z]);
  const groundSpots = (minY, n = 14) => { const out = []; for (let k = 0; k < 2000 && out.length < n; k++) { const x = Math.floor(R() * ctx.X), z = Math.floor(R() * ctx.Z); if (ctx.inPlinth?.(x, z)) continue; const y = ctx.vol.top(x, z); if (y >= minY && ctx.vol.t[ctx.vol.idx(x, y, z)] === 0) out.push([x + 0.5, y + 1.6, z + 0.5]); } return out; };
  switch (B.id) {
    case 'shore':
      add(flock(scene, ctx, { n: 5, body: 0xf4f4f0, wing: 0xd8dade, head: 0xf8f8f8, beak: 0xe8a030, perches: groundSpots(FY - 6), scale: 0.9 }));
      add(FX.spray(scene, ctx, { points: dynPts('spray') }));
      break;
    case 'stone':
      add(FX.dust(scene, ctx, { n: 45 }));
      add(FX.debris(scene, ctx, {}));
      break;
    case 'forest':
      add(FX.leaves(scene, ctx, { n: 70 }));
      add(FX.fireflies(scene, ctx, { n: 30 }));
      break;
    case 'temple':
      add(FX.bubbles(scene, ctx, { points: liquid(TAGS.CALM) }));
      add(FX.fireflies(scene, ctx, { n: 18, col: 0x8fffc8, low: 0, high: 5 }));
      add(FX.embers(scene, ctx, { points: firePts, n: 30, hot: 0xd8fff0, cold: 0x1fb88a, rate: 3 }));
      break;
    case 'volcano': {
      const lava = liquid(TAGS.LAVA);
      add(FX.bursts(scene, ctx, { points: lava.concat(dynPts('burst')) }));
      add(FX.embers(scene, ctx, { points: lava.concat(firePts), n: 70, rate: 0.2 }));
      add(FX.smoke(scene, ctx, { points: dynPts('smoke') }));
      break;
    }
    case 'frozen':
      add(FX.snow(scene, ctx, { n: 420 }));
      add(FX.gusts(scene, ctx, {}));
      break;
    case 'workshop':
      add(gears(scene, ctx, mats));
      add(FX.smoke(scene, ctx, { points: dynPts('smoke') }));
      add(FX.sparks(scene, ctx, { points: dynPts('sparks') }));
      add(FX.embers(scene, ctx, { points: firePts, n: 30, rate: 2 }));
      break;
    case 'marble':
      add(FX.leaves(scene, ctx, { n: 40, pal: [0xf7d2dc, 0xf3b6c8, 0xfbf6f0, 0xe8c840], size: 0.7, rate: 8 }));
      add(flock(scene, ctx, { n: 4, body: 0x3a2a20, wing: 0xe87a2a, scale: 0.35, height: [2, 7], radius: [8, 20], erratic: true, flapRate: 22, perches: groundSpots(FY - 4, 10) }));
      add(FX.spray(scene, ctx, { points: dynPts('spray') }));
      break;
    case 'underworld':
      add(FX.wisps(scene, ctx, { points: liquid(TAGS.STYX, 60) }));
      add(FX.embers(scene, ctx, { points: firePts, n: 30, hot: 0xd8fff8, cold: 0x0f9a8a, rate: 3 }));
      break;
    case 'sky':
      add(clouds(scene, ctx, mats, { n: 8 }));
      add(FX.gusts(scene, ctx, { n: 24, every: [3, 6], col: [1.0, 1.0, 1.05] }));
      add(flock(scene, ctx, { n: 3, body: 0xf8f8f8, wing: 0xe8e8ee, scale: 0.7, height: [14, 26] }));
      break;
    case 'sanctum': {
      const magma = liquid(TAGS.MAGMA);
      add(FX.bursts(scene, ctx, { points: magma, hot: 0xff8060, mid: 0xd81a08, cold: 0x3a0402, vy: [14, 24], every: [0.6, 1.4] }));
      add(FX.embers(scene, ctx, { points: magma.concat(firePts), n: 70, hot: 0xff6a3a, cold: 0x5a0a04, vy: [6, 12], rate: 0.25 }));
      add(flock(scene, ctx, { n: 6, body: 0x1a1414, wing: 0x2a2020, scale: 0.6, height: [16, 30], erratic: true, flapRate: 16 }));
      break;
    }
  }
  return fx;
}
