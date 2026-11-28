//
//  PropLibrary.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// Boxes clipped to the volume like the research's `Volume.box`, which
/// skips out-of-range voxels one by one. ``VoxelVolume/box(_:_:_:_:_:_:_:_:)``
/// traps on a box wholly outside the volume (its clamped ranges invert), and
/// props near the margin's far edge draw such boxes.
extension VoxelVolume {
    func overlaps(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int) -> Bool {
        x0 < origin.x + sizeX && x0 + w > origin.x && y0 < origin.y + sizeY && y0 + h > origin.y && z0 < origin.z + sizeZ && z0 + d > origin.z
    }

    mutating func fitBox(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int, _ color: Int, _ glow: VoxelGlow = .off) {
        if overlaps(x0, y0, z0, w, h, d) {
            box(x0, y0, z0, w, h, d, color, glow)
        }
    }

    mutating func fitBox(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int, _ glow: VoxelGlow = .off, _ color: (Int, Int, Int) -> Int) {
        if overlaps(x0, y0, z0, w, h, d) {
            box(x0, y0, z0, w, h, d, glow, color)
        }
    }

    mutating func fitClearBox(_ x0: Int, _ y0: Int, _ z0: Int, _ w: Int, _ h: Int, _ d: Int) {
        if overlaps(x0, y0, z0, w, h, d) {
            clearBox(x0, y0, z0, w, h, d)
        }
    }
}

/// The rest of the research prop kit (`research/voxel-art/site/p3-props.js`),
/// ported line for line. As in ``Props``, `(cx, cz)` is a footprint center
/// and `g` the ground height a prop stands on; options keep the research's
/// names and defaults.
///
/// Motion the research doesn't have: foliage (leaves, fronds, reeds, ferns,
/// flowers) is stamped ``VoxelChannel/sway`` and flames
/// ``VoxelChannel/flicker``. Trunks, stems and stone stay still.
public extension Props {
    /// Calls `body(dx, dz, d)` for each cell of an ellipse with radii
    /// `rx`, `rz`; `d` is the squared normalized distance (`ell`).
    static func ell(_ rx: Double, _ rz: Double, _ body: (Int, Int, Double) -> Void) {
        let bx = Int(rx.rounded(.up)), bz = Int(rz.rounded(.up))
        for dz in -bz ..< bz {
            for dx in -bx ..< bx {
                let fx = (Double(dx) + 0.5) / rx, fz = (Double(dz) + 0.5) / rz, d = fx * fx + fz * fz
                if d <= 1 {
                    body(dx, dz, d)
                }
            }
        }
    }

    // MARK: Trees and plants

    /// A deciduous tree: a trunk with root flare and a canopy of
    /// overlapping blobs, lit from above. `blobs` are `[x, y, z, radius]`.
    static func tree(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, trunkH: Int = 8, trunkW: Int = 2, seed: Int = 1, R: Double = 6, trunk: Int = 0x5B3D24, leaves: [Int] = [0x24501F, 0x346C29, 0x4F8C36, 0x6AA848], blobs: [[Double]]? = nil, fruit: Int? = nil) {
        let th = trunkH, tw = trunkW
        let x0 = cx - (tw >> 1), z0 = cz - (tw >> 1)
        v.fitBox(x0, g + 1, z0, tw, th, tw) { x, y, z in jit(trunk, 0.1, hash(x >> 1, y, z, seed)) }
        for (dx, dz) in [(-1, 0), (tw, 0), (0, -1), (0, tw), (-1, tw - 1), (tw, tw - 1)] where hash(dx, dz, 3, seed) > 0.35 {
            v.set(x0 + dx, g + 1, z0 + dz, shade(trunk, 0.85))
        }
        let top = g + 1 + th
        let blobs = blobs ?? [[0, 0, 0, R], [R * 0.55, -1.5, R * 0.2, R * 0.72], [-R * 0.55, -1.2, -R * 0.1, R * 0.7], [R * 0.1, -1, R * 0.55, R * 0.66], [0, 1.6, -R * 0.2, R * 0.6]]
        for blob in blobs {
            let br = blob[3]
            let ccx = Double(cx) + blob[0], ccy = Double(top) + R * 0.45 + blob[1], ccz = Double(cz) + blob[2]
            let B = br.rounded(.up) + 1
            var y = jsFloor(ccy - B)
            while Double(y) <= ccy + B {
                var z = jsFloor(ccz - B)
                while Double(z) <= ccz + B {
                    var x = jsFloor(ccx - B)
                    while Double(x) <= ccx + B {
                        defer { x += 1 }
                        let dx = Double(x) + 0.5 - ccx, dy = (Double(y) + 0.5 - ccy) * 1.3, dz = Double(z) + 0.5 - ccz
                        let r = (dx * dx + dy * dy + dz * dz).squareRoot()
                        if r > br - hash(x, y, z, seed) * 1.4 {
                            continue
                        }

                        let t = (dy / 1.3) / br + (hash(x >> 1, y >> 1, z >> 1, seed + 4) - 0.5) * 0.5
                        let c = t > 0.45 ? leaves[3] : t > 0.05 ? leaves[2] : t > -0.4 ? leaves[1] : leaves[0]
                        v.set(x, y, z, jit(c, 0.06, hash(x, y, z, seed + 9)), channel: .sway)
                    }
                    z += 1
                }
                y += 1
            }
        }
        if let fruit {
            for k in 0 ..< 6 {
                let a = hash(k, 1, seed) * 6.28
                v.set(jsRound(Double(cx) + cos(a) * R * 0.8), jsRound(Double(top) + R * 0.3), jsRound(Double(cz) + sin(a) * R * 0.8), fruit, channel: .sway)
            }
        }
    }

    static func pine(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, tiers: Int = 4, R: Double = 6, seed: Int = 1, col: Int = 0x24462A, col2: Int = 0x31593A, snow: Bool = false) {
        v.fitBox(cx - 1, g + 1, cz - 1, 2, 4, 2, 0x4A3322)
        var y = g + 4
        for i in 0 ..< tiers {
            let r0 = R * (1 - Double(i) / (Double(tiers) + 0.5)) + 0.5
            for ty in 0 ..< 4 {
                let rr = r0 * (1 - Double(ty) / 4.6)
                disc(rr) { dx, dz, d in
                    let x = cx + dx, z = cz + dz, edge = d > rr - 1.2
                    var c = jit(edge ? col2 : col, 0.07, hash(x, y + ty, z, seed))
                    if snow, ty >= 2, hash(x, y + ty, z, seed + 2) < 0.75 {
                        c = jit(0xF2F6FC, 0.02, hash(x, y, z))
                    }
                    v.set(x, y + ty, z, c, channel: .sway)
                }
            }
            y += 3
        }
        v.painting(.sway) { v in
            v.fitBox(cx - 1, y, cz - 1, 2, 2, 2, snow ? 0xF2F6FC : col2)
        }
    }

    static func olive(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, seed: Int = 1, R: Double = 5.5) {
        var x = cx, z = cz
        for y in g + 1 ..< g + 8 {
            v.fitBox(x - 1, y, z - 1, 2, 1, 2, jit(0x6B5A48, 0.12, hash(x, y, z, seed)))
            if hash(y, 1, seed) > 0.6 {
                x += hash(y, 2, seed) > 0.5 ? 1 : -1
            }
            if hash(y, 3, seed) > 0.65 {
                z += hash(y, 4, seed) > 0.5 ? 1 : -1
            }
        }
        tree(
            &v,
            x,
            z,
            g + 4,
            trunkH: 2,
            trunkW: 2,
            seed: seed,
            R: R,
            trunk: 0x6B5A48,
            leaves: [0x4F5F3A, 0x6B7D4C, 0x8A9A62, 0xA9B884],
            blobs: [[0, 0, 0, 5.5], [3.5, -1, 1, 4], [-3.5, -1, -1, 4], [0, -0.5, 3, 3.8], [0, -0.5, -3, 3.8]],
        )
    }

    static func cypress(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 20, seed: Int = 1) {
        v.fitBox(cx - 1, g + 1, cz - 1, 2, 2, 2, 0x4A3322)
        for y in 0 ..< h {
            let t = Double(y) / Double(h), rr = 3.2 * sin(Double.pi * min(1, 0.15 + t * 0.95)) + 0.4
            disc(rr) { dx, dz, d in
                v.set(cx + dx, g + 3 + y, cz + dz, jit(d > rr - 1 ? 0x2F5A33 : 0x22452A, 0.08, hash(dx, y, dz, seed)), channel: .sway)
            }
        }
    }

    /// A palm; `lean` is `[x, z]`.
    static func palm(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 14, seed: Int = 1, lean: [Double] = [1, 0]) {
        let lx = lean[0], lz = lean[1]
        var x = cx, z = cz
        for i in 0 ..< h {
            let t = Foundation.pow(Double(i) / Double(h), 2)
            x = cx + jsRound(lx * t * 5)
            z = cz + jsRound(lz * t * 5)
            v.fitBox(x - 1, g + 1 + i, z - 1, 2, 1, 2, i % 2 != 0 ? 0x8A6A46 : 0x7A5C3C)
        }
        let ty = g + h
        v.fitBox(x - 1, ty - 1, z - 1, 2, 2, 2, 0x5A3C22)
        let dirs: [(Double, Double)] = [(1, 0), (-1, 0), (0, 1), (0, -1), (0.7, 0.7), (-0.7, 0.7), (0.7, -0.7), (-0.7, -0.7)]
        for (k, (dx, dz)) in dirs.enumerated() {
            let L = 6 + Int(hash(k, 1, seed) * 3)
            for s in 1 ... L {
                let t = Double(s) / Double(L)
                let px = jsRound(Double(x) - 0.5 + dx * Double(s)), pz = jsRound(Double(z) - 0.5 + dz * Double(s))
                let py = ty + 1 - jsRound(t * t * 5) + (s < 3 ? 1 : 0)
                let c = jit(t > 0.6 ? 0x6AA040 : 0x4C8A34, 0.08, hash(px, py, pz))
                v.set(px, py, pz, c, channel: .sway)
                if s > 1, s < L - 1 {
                    v.set(px + (dz != 0 ? 1 : 0), py, pz + (dx != 0 ? 1 : 0), shade(c, 0.9), channel: .sway)
                }
            }
        }
    }

    static func deadTree(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 12, col: Int = 0x4A4038, seed: Int = 1) {
        v.fitBox(cx - 1, g + 1, cz - 1, 2, h, 2) { x, y, z in jit(col, 0.1, hash(x, y, z)) }
        for k in 0 ..< 4 {
            let a = hash(k, 2, seed) * 6.28, y0 = g + 5 + k * 2, L = 3 + Int(hash(k, 3, seed) * 3)
            for s in 1 ... L {
                v.set(cx + jsRound(cos(a) * Double(s)), y0 + s / 2, cz + jsRound(sin(a) * Double(s)), col)
            }
        }
    }

    static func stump(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, r: Double = 2.6, h: Int = 3) {
        guard h >= 1 else {
            return
        }

        disc(r) { dx, dz, d in
            for y in 1 ... h {
                v.set(cx + dx, g + y, cz + dz, y == h ? (jsRound(d) % 2 != 0 ? 0xC49A68 : 0xA87C4C) : jit(0x5B3D24, 0.1, hash(dx, y, dz)))
            }
        }
    }

    static func fern(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0x4F8C36) {
        for (dx, dz) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (2, 1), (-2, -1), (1, -2), (-1, 2)] {
            v.set(cx + dx, g + 1 + (abs(dx) + abs(dz) < 2 ? 1 : 0), cz + dz, jit(col, 0.12, hash(dx, dz, cx)), channel: .sway)
        }
        v.set(cx, g + 1, cz, shade(col, 0.8))
    }

    static func mushroom(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, stemH: Int = 3, R: Double = 2.5, cap: Int = 0xC8362F, spot: Int = 0xFAF5EA, glow: Bool = false, glowCol: Int? = nil, stemW: Int = 2, stem: Int = 0xEEE6D6) {
        let sh = stemH, sw = stemW, em: VoxelGlow = glow ? .bright : .off
        v.fitBox(cx - (sw >> 1), g + 1, cz - (sw >> 1), sw, sh, sw, stem)
        for (i, rr) in [R, R - 0.7, R - 1.8].enumerated() {
            disc(max(0.8, rr)) { dx, dz, d in
                let isSpot = hash(cx + dx, i, cz + dz) < 0.22 && i > 0
                let rimGlow = glow && i == 0 && d > rr - 1
                let c = isSpot ? spot : rimGlow ? (glowCol ?? 0) : jit(cap, 0.05, hash(dx, i, dz))
                v.set(cx + dx, g + 1 + sh + i, cz + dz, c, isSpot || rimGlow ? em : .off)
            }
        }
    }

    /// A crystal or shard: tapering, optionally tilted (`tilt` is `[x, z]`
    /// voxels per voxel up), optionally glowing.
    static func shard(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 10, w: Int = 3, tilt: [Double] = [0, 0], col: Int = 0x9FDCF5, edge: Int? = nil, em: VoxelGlow = .off, emEdgeOnly: Bool = false) {
        let edgeColor = edge ?? shade(col, 1.25)
        for y in 0 ..< h {
            let ww = max(1, jsRound(Double(w) * (1 - Double(y) / Double(h)) + 0.4))
            let ox = jsRound(tilt[0] * Double(y)), oz = jsRound(tilt[1] * Double(y))
            for a in 0 ..< ww {
                for b in 0 ..< ww {
                    let x = cx - (ww >> 1) + a + ox, z = cz - (ww >> 1) + b + oz, isEdge = a == 0 || b == ww - 1
                    let glows = (emEdgeOnly ? isEdge : true) && em != .off
                    v.set(x, g + 1 + y, z, jit(isEdge ? edgeColor : col, 0.04, hash(x, y, z)), glows ? em : .off)
                }
            }
        }
    }

    /// A gear in the plane across `axis` ("x", "y" or "z"), centered on the
    /// voxel corner `(cx, cz)` (y axis), `thick` voxels deep from `cy`.
    static func gear(_ v: inout VoxelVolume, _ cx: Int, _ cy: Int, _ cz: Int, R: Int = 6, teeth: Int = 10, thick: Int = 2, col: Int = 0xB08A3E, axis: Character = "y", rot: Double = 0) {
        let B = R + 3, rd = Double(R)
        for a in -B ..< B {
            for b in -B ..< B {
                let fa = Double(a) + 0.5, fb = Double(b) + 0.5, r = (fa * fa + fb * fb).squareRoot(), ang = atan2(fb, fa) + rot
                let tooth = r > rd && r <= rd + 2 && Int((((ang + Double.pi * 4) / (2 * Double.pi)) * Double(teeth) * 2).rounded(.down)) % 2 == 0
                let rim = r <= rd && r > rd - 2.2, hub = r <= 2.2
                let spoke = r <= rd - 2 && (abs(fa) < 1.1 || abs(fb) < 1.1)
                if !(tooth || rim || hub || spoke) {
                    continue
                }

                let c = hub ? shade(col, 0.6) : tooth ? shade(col, 1.08) : spoke ? shade(col, 0.88) : col
                for t in 0 ..< thick {
                    let (x, y, z) = axis == "y" ? (cx + a, cy + t, cz + b) : axis == "z" ? (cx + a, cy + b, cz + t) : (cx + t, cy + b, cz + a)
                    v.set(x, y, z, jit(c, 0.05, hash(x, y, z)))
                }
            }
        }
    }

    // MARK: Cargo and wrecks

    static func crate(_ v: inout VoxelVolume, _ x0: Int, _ z0: Int, _ g: Int, s: Int = 8, h: Int? = nil, col: Int = 0xC98A44, dark: Int = 0x6E4318) {
        let h = h ?? s
        v.fitBox(x0, g + 1, z0, s, h, s) { x, y, z in
            let ex = x == x0 || x == x0 + s - 1, ey = y == g + 1 || y == g + h, ez = z == z0 || z == z0 + s - 1
            if (ex && ey) || (ex && ez) || (ey && ez) {
                return dark
            }
            return (y - g) % 3 == 0 ? shade(col, 0.82) : jit(col, 0.05, hash(x >> 1, y, z))
        }
    }

    static func barrel(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 7, col: Int = 0x9A6434, hoop: Int = 0x3B3A3A) {
        for y in 0 ..< h {
            let rr = 2.6 + (y > 0 && y < h - 1 ? 0.5 : 0)
            disc(rr) { dx, dz, _ in
                v.set(cx + dx, g + 1 + y, cz + dz, y == 1 || y == h - 2 ? hoop : y == h - 1 ? shade(col, 1.1) : jit(col, 0.06, hash(dx, y, dz)))
            }
        }
    }

    /// Ship ribs: a broken hull, half buried.
    static func hullRibs(_ v: inout VoxelVolume, _ cx: Int, _ z0: Int, _ g: Int, n: Int = 5, seed: Int = 1, col: Int = 0x6E5236) {
        let wood = col
        for i in 0 ..< n {
            let z = z0 + i * 3, broken = hash(i, 1, seed)
            for t in 0 ... 40 {
                let a = Double(t) / 40 * Double.pi
                if broken > 0.5, a > Double.pi * 0.35, a < Double.pi * 0.65 {
                    continue
                }
                if broken < 0.25, a > Double.pi * 0.55 {
                    continue
                }

                let x = jsRound(Double(cx) + cos(a) * 7), y = jsRound(Double(g) + sin(a) * 9)
                v.fitBox(x, y, z, 1, 1, 2, jit(wood, 0.1, hash(x, y, z)))
            }
        }
        v.fitBox(cx, g, z0 - 2, 1, 2, n * 3 + 3, shade(wood, 0.8))
        for z in z0 ..< z0 + n * 3 {
            for side in [-1, 1] {
                for y in g + 1 ..< g + 3 where hash(z, y, side, seed) > 0.4 {
                    v.set(cx + side * 6, y, z, jit(shade(wood, 0.9), 0.1, hash(z, y, 7)))
                }
            }
        }
    }

    static func reeds(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, seed: Int = 3, n: Int = 9, R: Double = 3, col: Int = 0x6D8F3A) {
        var r = VoxelRandom(seed: seed)
        for _ in 0 ..< n {
            let x = jsRound(Double(cx) + (r.next() - 0.5) * 2 * R)
            let z = jsRound(Double(cz) + (r.next() - 0.5) * 2 * R)
            let h = 3 + Int(r.next() * 5)
            let top = v.top(x, z)
            let base = top >= 0 ? max(g, top) : g
            for y in 1 ... h {
                v.set(x, base + y, z, y == h ? 0x9A7A3A : jit(col, 0.1, hash(x, y, z)), channel: .sway)
            }
        }
    }

    /// A lily pad at height `y` (not standing on a ground height).
    static func lily(_ v: inout VoxelVolume, _ cx: Int, _ y: Int, _ cz: Int, r: Double = 2.2, flower: Bool = false) {
        disc(r) { dx, dz, _ in
            if !(dx == 0 && dz < 0 && dz > -3) {
                v.set(cx + dx, y, cz + dz, jit(0x4F8A3C, 0.08, hash(dx, dz, cx)))
            }
        }
        if flower {
            v.set(cx, y + 1, cz, 0xF3B6C8)
            v.set(cx - 1, y + 1, cz, 0xF7D2DC)
        }
    }

    static func stalagmite(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 10, r: Double = 2.4, col: Int = 0x3B3940) {
        for y in 0 ..< h {
            let rr = r * (1 - Double(y) / Double(h)) + 0.5
            disc(rr) { dx, dz, _ in
                v.set(cx + dx, g + 1 + y, cz + dz, jit(col, 0.08, hash(dx, y, dz, cx)))
            }
        }
    }

    /// A cloud of `n` flattened blobs around `(cx, cy, cz)`.
    static func cloud(_ v: inout VoxelVolume, _ cx: Int, _ cy: Int, _ cz: Int, seed: Int = 4, n: Int = 5, R: Double = 5) {
        var r = VoxelRandom(seed: seed)
        for _ in 0 ..< n {
            let bx = Double(cx) + (r.next() - 0.5) * R * 2.2
            let bz = Double(cz) + (r.next() - 0.5) * R * 1.4
            let br = R * (0.5 + r.next() * 0.5)
            let by = Double(cy) + r.next() * 2
            let Bb = br.rounded(.up) + 1
            var y = jsFloor(by - Bb)
            while Double(y) <= by + Bb {
                var z = jsFloor(bz - Bb)
                while Double(z) <= bz + Bb {
                    var x = jsFloor(bx - Bb)
                    while Double(x) <= bx + Bb {
                        let dx = Double(x) + 0.5 - bx, dy = (Double(y) + 0.5 - by) * 1.8, dz = Double(z) + 0.5 - bz
                        if dx * dx + dy * dy + dz * dz <= br * br {
                            v.set(x, y, z, Double(y) > by ? 0xFBFBFF : Double(y) > by - 1.5 ? 0xE9E6F6 : 0xD5CDE8)
                        }
                        x += 1
                    }
                    z += 1
                }
                y += 1
            }
        }
    }

    static func banner(_ v: inout VoxelVolume, _ x: Int, _ z: Int, _ g: Int, h: Int = 16, col: Int = 0xA8322A, trim: Int = 0xE0B54A, emblem: Int? = nil) {
        v.fitBox(x, g + 1, z, 1, h, 1, 0x3A2A1E)
        v.fitBox(x - 4, g + h - 1, z, 9, 1, 1, 0x3A2A1E)
        for y in 0 ..< 10 {
            for a in -3 ... 3 {
                if y == 9, abs(a) < 2 {
                    continue
                }
                if y == 8, a == 0 {
                    continue
                }

                let edge = abs(a) == 3 || y == 0
                let isEmblem = (a == 0 && y > 1 && y < 7) || (abs(a) == 1 && (y == 3 || y == 2))
                v.set(x + a, g + h - 2 - y, z + 1, edge ? trim : isEmblem ? (emblem ?? trim) : jit(col, 0.04, hash(a, y, x)))
            }
        }
    }

    // MARK: Workshop

    static func pipes(_ v: inout VoxelVolume, _ x0: Int, _ z0: Int, _ g: Int, L: Int = 12, col: Int = 0xB8743A) {
        for a in 0 ..< L {
            v.fitBox(x0 + a, g + 2, z0, 1, 2, 2, a % 5 == 0 ? shade(col, 0.7) : jit(col, 0.05, hash(a, 1, z0)))
        }
        for y in g + 2 ..< g + 9 {
            v.fitBox(x0 + L, y, z0, 2, 1, 2, (y - g) % 5 == 0 ? shade(col, 0.7) : jit(col, 0.05, hash(y, 2, z0)))
        }
        v.fitBox(x0 + L - 1, g + 9, z0 - 1, 4, 1, 4, shade(col, 0.7))
        v.fitBox(x0 - 1, g + 1, z0 - 1, 3, 4, 4, shade(col, 0.6))
    }

    static func anvil(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        v.fitBox(cx - 2, g + 1, cz - 2, 4, 2, 4, 0x4A3A2A)
        v.fitBox(cx - 1, g + 3, cz - 1, 2, 2, 2, 0x3A3D42)
        v.fitBox(cx - 4, g + 5, cz - 1, 8, 2, 3) { _, y, _ in y == g + 6 ? 0x8A9098 : 0x5A5F66 }
        v.fitBox(cx + 4, g + 6, cz, 2, 1, 1, 0x5A5F66)
    }

    static func furnace(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        v.fitBox(cx - 5, g + 1, cz - 4, 10, 8, 8) { x, y, z in jit(0x5A4A40, 0.08, hash(x >> 1, y >> 1, z)) }
        v.painting(.flicker) { v in
            v.fitBox(cx - 3, g + 2, cz + 4, 6, 4, 1, .bright) { _, y, _ in y == g + 2 ? 0xFFD25A : 0xFF7A24 }
        }
        v.fitBox(cx - 2, g + 9, cz - 2, 3, 8, 3, 0x3A3532)
        for k in 0 ..< 8 {
            v.set(cx - 1 + jsRound((hash(k, 1, cx) - 0.5) * 3), g + 18 + k, cz - 1 + jsRound((hash(k, 2, cx) - 0.5) * 3), shade(0x8A8480, 1 - Double(k) / 10))
        }
    }

    static func workbench(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for (dx, dz) in [(-6, -2), (5, -2), (-6, 2), (5, 2)] {
            v.fitBox(cx + dx, g + 1, cz + dz, 1, 4, 1, 0x5A3C22)
        }
        v.fitBox(cx - 7, g + 5, cz - 3, 14, 1, 7) { x, _, _ in jit(0x9A6A3A, 0.05, hash(x >> 1, 1, cz)) }
        v.fitBox(cx - 4, g + 6, cz - 1, 3, 1, 1, 0x8A9098)
        v.fitBox(cx + 1, g + 6, cz, 2, 2, 2, 0xB08A3E)
        v.set(cx + 4, g + 6, cz - 2, 0xC9A35A)
    }

    static func hoist(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for dx in [-6, 5] {
            v.fitBox(cx + dx, g + 1, cz, 1, 16, 1, 0x5A4A3A)
        }
        v.fitBox(cx - 6, g + 16, cz, 12, 1, 1, 0x5A4A3A)
        for y in g + 8 ..< g + 16 {
            v.set(cx, y, cz, y % 2 != 0 ? 0x8A9098 : 0x6A7078)
        }
        v.fitBox(cx - 2, g + 5, cz - 2, 4, 3, 4) { x, y, z in jit(0xC98A44, 0.05, hash(x, y, z)) }
    }

    static func gearPile(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        gear(&v, cx - 2, g + 1, cz, R: 4, teeth: 8, thick: 1, col: 0xB08A3E)
        gear(&v, cx + 3, g + 2, cz + 2, R: 3, teeth: 7, thick: 1, col: 0x9A7432, rot: 0.3)
        gear(&v, cx, g + 3, cz - 2, R: 2, teeth: 6, thick: 1, col: 0xC9A35A, rot: 0.6)
    }

    // MARK: Volcano

    static func basaltCols(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, seed: Int = 7, n: Int = 6, h: Int = 10) {
        var r = VoxelRandom(seed: seed)
        for _ in 0 ..< n {
            let x = cx + jsFloor((r.next() - 0.5) * 8)
            let z = cz + jsFloor((r.next() - 0.5) * 8)
            let hh = 3 + Int(r.next() * Double(h))
            let gg = max(g, v.top(x + 1, z + 1))
            v.fitBox(x, gg + 1, z, 3, hh, 3) { xx, yy, _ in yy == gg + hh ? 0x4A4442 : jit(0x2E2A29, 0.1, hash(xx, yy, z)) }
        }
    }

    static func vent(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        disc(3.2) { dx, dz, d in
            if d > 1.6 {
                v.set(cx + dx, g + 1, cz + dz, jit(0x2E2A29, 0.12, hash(dx, dz, 1)))
                if d > 2.4, hash(dx, dz, 2) > 0.5 {
                    v.set(cx + dx, g + 2, cz + dz, 0x3A3533)
                }
            } else {
                v.set(cx + dx, g, cz + dz, 0xFF7A2A, .bright, channel: .flicker)
            }
        }
        for k in 0 ..< 18 {
            let y = g + 3 + Int(hash(k, 1, cx) * 12), s = Double(y - g) * 0.25
            v.set(cx + jsRound((hash(k, 2, cx) - 0.5) * s * 2), y, cz + jsRound((hash(k, 3, cx) - 0.5) * s * 2), shade(0x8A8480, 1 - Double(y - g) / 24))
        }
    }

    static func magmaRock(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for y in 0 ..< 6 {
            ell(4.5 - Double(y) * 0.6, 3.8 - Double(y) * 0.5) { dx, dz, _ in
                let crack = (abs(dx - dz) < 1 || abs(dx + dz + 1) < 1) && hash(dx, y, dz) < 0.7
                v.set(cx + dx, g + 1 + y, cz + dz, crack ? 0xFF6A14 : jit(0x2A2422, 0.12, hash(dx, y, dz)), crack ? .bright : .off)
            }
        }
    }

    static func sulfur(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for k in 0 ..< 6 {
            shard(
                &v,
                cx + jsRound((hash(k, 1, cz) - 0.5) * 8),
                cz + jsRound((hash(k, 2, cz) - 0.5) * 8),
                g,
                h: 3 + Int(hash(k, 3, cz) * 5),
                w: 2,
                tilt: [(hash(k, 4, cz) - 0.5) * 0.4, 0],
                col: 0xE8D040,
                edge: 0xFFF28A,
            )
        }
    }

    static func ashMound(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        ell(5, 4) { dx, dz, d in
            let h = jsRound(3 - d * 3)
            if h >= 1 {
                for y in 1 ... h {
                    v.set(cx + dx, g + y, cz + dz, jit(0x5A5452, 0.1, hash(dx, y, dz)))
                }
            }
            if h > 0, hash(dx, dz, 9) < 0.06 {
                v.set(cx + dx, g + h, cz + dz, 0xFF7A2A, .bright, channel: .flicker)
            }
        }
    }

    static func geyser(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        disc(3.4) { dx, dz, d in
            if d > 1.5 {
                v.fitBox(cx + dx, g + 1, cz + dz, 1, 2 + (d < 2.5 ? 1 : 0), 1, jit(0x3A3331, 0.1, hash(dx, dz, 1)))
            }
        }
        for y in 1 ..< 14 {
            let w = y > 10 ? 3 : 1 + (y > 5 ? 1 : 0)
            for a in 0 ..< w {
                for b in 0 ..< w where hash(a, y, b, cx) > 0.25 {
                    v.set(cx - (w >> 1) + a, g + 1 + y, cz - (w >> 1) + b, y < 4 ? 0xFFD25A : y < 9 ? 0xFF8A24 : 0xFF5A14, .bright, channel: .flicker)
                }
            }
        }
    }

    // MARK: Shore

    static func boat(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, L: Double = 7, W: Double = 3.4, col: Int = 0x7A5636, rim: Int = 0x5A3C22, broken: Bool = false, oar: Bool = false) {
        let wood = col
        ell(W, L) { dx, dz, d in
            v.set(cx + dx, g + 1, cz + dz, jit(shade(wood, 0.8), 0.06, hash(dx, 1, dz)))
            if d > 0.62 {
                for y in 2 ... 3 {
                    v.set(cx + dx, g + y, cz + dz, y == 3 ? rim : jit(wood, 0.06, hash(dx, y, dz)))
                }
            } else if broken, hash(dx, dz, 7) < 0.15 {
                v.clear(cx + dx, g + 1, cz + dz)
            }
        }
        let fw = Int(W.rounded(.down))
        for dz in [-2, 2] {
            v.fitBox(cx - fw + 1, g + 2, cz + dz, fw * 2 - 2, 1, 1, rim)
        }
        if oar {
            for k in 0 ..< 9 {
                v.set(cx + 3 + k / 3, g + 2, cz - 4 + k, 0x9A7A52)
            }
        }
    }

    static func anchor(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        let c = 0x4A4C52
        v.fitBox(cx, g + 1, cz, 1, 9, 1, c)
        v.fitBox(cx - 2, g + 8, cz, 5, 1, 1, c)
        for s in [-1, 1] {
            v.set(cx + s * 2, g + 2, cz, c)
            v.set(cx + s * 3, g + 3, cz, c)
            v.set(cx + s * 3, g + 4, cz, c)
            v.set(cx + s, g + 1, cz, c)
        }
        v.set(cx, g + 10, cz, 0x6A6C72)
        v.set(cx - 1, g + 10, cz, 0x6A6C72)
        v.set(cx + 1, g + 10, cz, 0x6A6C72)
        // Rope trailing in the sand.
        for k in 0 ..< 7 {
            v.set(cx + 1 + k, g + 1, cz + k % 2, 0xB89C6A)
        }
    }

    static func mast(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for y in 1 ... 13 {
            v.fitBox(cx, g + y, cz, 2, 1, 2, jit(0x6E5236, 0.08, hash(y, 1, cx)))
        }
        v.fitBox(cx - 5, g + 11, cz, 12, 1, 1, 0x5A3C22)
        for y in 0 ..< 7 {
            for x in -4 ... 5 where hash(x, y, cx) > (y > 4 ? 0.55 : 0.15) {
                v.set(cx + x, g + 10 - y, cz + 1, jit(0xE8DCC0, 0.05, hash(x, y, 3)))
            }
        }
    }

    static func shells(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for k in 0 ..< 9 {
            let x = cx + jsRound((hash(k, 1, cz) - 0.5) * 9), z = cz + jsRound((hash(k, 2, cz) - 0.5) * 9)
            v.set(x, max(g, v.top(x, z)) + 1, z, VoxelColor.pick([0xF4E9E0, 0xE8A6A0, 0xF0C98A, 0xD8705A], hash(k, 3, cz)))
        }
        for (dx, dz) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (2, 0), (-2, 0), (0, 2), (0, -2)] {
            v.set(cx + dx + 2, g + 1, cz + dz - 2, 0xE8763A)
        }
    }

    static func netPost(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for dx in [-5, 5] {
            v.fitBox(cx + dx, g + 1, cz, 1, 8, 1, 0x6E5236)
        }
        for x in -4 ... 4 {
            for y in 0 ..< 6 where (x + y) % 2 == 0 {
                v.set(cx + x, g + 7 - y - (abs(x) < 3 ? 1 : 0), cz, 0xC8B890)
            }
        }
    }

    // MARK: Stone and marble

    static func well(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0x8A8478) {
        disc(4.2) { dx, dz, d in
            for y in 1 ... 4 {
                if d > 2.6 {
                    v.set(cx + dx, g + y, cz + dz, jit(col, 0.08, hash(dx, y >> 1, dz)))
                } else if y == 1 {
                    v.set(cx + dx, g + y, cz + dz, 0x0E1418)
                }
            }
        }
        for s in [-4, 3] {
            v.fitBox(cx + s, g + 5, cz, 1, 6, 1, 0x5A3C22)
        }
        v.fitBox(cx - 4, g + 11, cz, 8, 1, 1, 0x5A3C22)
        v.fitBox(cx - 1, g + 7, cz, 1, 4, 1, 0x9A8A6A)
        v.fitBox(cx - 2, g + 5, cz - 1, 2, 2, 2, 0x6E5236)
    }

    /// An obelisk; `rune` adds glowing runes.
    static func obelisk(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, h: Int = 16, col: Int = 0x8A8478, rune: Int? = nil) {
        v.fitBox(cx - 3, g + 1, cz - 3, 6, 2, 6, shade(col, 0.85))
        for y in 0 ..< h {
            let w = y > h - 3 ? 2 - (y > h - 2 ? 1 : 0) : 4 - jsFloor(Double(y) / (Double(h) / 2))
            v.fitBox(cx - (w >> 1), g + 3 + y, cz - (w >> 1), w, 1, w) { x, yy, z in
                if let rune, y % 4 == 1, hash(x, yy, z) < 0.5 {
                    return rune
                }
                return jit(col, 0.05, hash(x >> 1, yy, z))
            }
        }
        if let rune {
            for y in stride(from: 2, to: h - 3, by: 4) {
                v.set(cx, g + 3 + y, cz + 2 - (Double(y) > Double(h) / 2 ? 1 : 0), rune, .bright)
            }
        }
    }

    static func bench(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0x8A8478) {
        for dx in [-4, 3] {
            v.fitBox(cx + dx, g + 1, cz - 1, 1, 2, 3, shade(col, 0.85))
        }
        // The research jitters by the raw coordinate, not a hash.
        v.fitBox(cx - 5, g + 3, cz - 1, 10, 1, 3, jit(col, 0.04, Double(cx)))
    }

    static func urns(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        amphora(&v, cx - 3, cz, g, profile: [1, 1.6, 2, 2, 1.6, 1, 0.8, 1.2], col: 0xB8643A)
        amphora(&v, cx + 3, cz + 1, g, profile: [1.2, 1.8, 2.2, 2.2, 1.8, 1.2, 1, 1, 1.4], col: 0xA8583A)
        amphora(&v, cx, cz - 4, g, profile: [1, 1.4, 1.6, 1.3, 0.9], col: 0xC8784A)
    }

    /// An arch (`w` even); `broken` drops the right of the span.
    static func arch(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, w: Int = 12, h: Int = 14, col: Int = 0xD8D2C4, seed: Int = 1, broken: Bool = false) {
        for s in [-1, 1] {
            v.fitBox(cx + (s < 0 ? -w / 2 - 1 : w / 2 - 2), g + 1, cz - 1, 3, h - 4, 3) { x, y, z in jit(col, 0.05, hash(x, y >> 1, z, seed)) }
        }
        for t in 0 ... 24 {
            let a = Double.pi * Double(t) / 24
            let x = jsRound(Double(cx) - 0.5 + cos(a) * (Double(w) / 2)), y = jsRound(Double(g + h - 4) + sin(a) * 4)
            if broken, t > 14 {
                continue
            }

            v.fitBox(x - 1, y, cz - 1, 2, 2, 3) { xx, yy, zz in jit(col, 0.05, hash(xx, yy, zz, seed)) }
        }
    }

    static func capital(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0xB8C0AA) {
        v.fitBox(cx - 5, g + 1, cz - 5, 10, 2, 10) { x, y, z in hash(x, y, z) < 0.25 ? 0x5F8A3E : jit(col, 0.05, hash(x, y, z)) }
        for (dx, dz) in [(-5, -5), (4, -5), (-5, 4), (4, 4)] {
            v.fitBox(cx + dx, g + 1, cz + dz, 1, 3, 1, shade(col, 0.9))
        }
        disc(3) { dx, dz, _ in
            v.set(cx + dx, g + 3, cz + dz, jit(col, 0.05, hash(dx, 3, dz)))
        }
    }

    static func fountain(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0xF0ECE4) {
        disc(6.2) { dx, dz, d in
            if d > 5 {
                v.fitBox(cx + dx, g + 1, cz + dz, 1, 3, 1, jit(col, 0.04, hash(dx, dz, 1)))
            } else {
                v.set(cx + dx, g + 2, cz + dz, jit(0x5AA8C8, 0.05, hash(dx, dz, 2)), channel: .ripple)
            }
        }
        column(&v, cx, cz, g + 2, w: 2, h: 5, col: col)
        disc(2.6) { dx, dz, _ in
            v.set(cx + dx, g + 8, cz + dz, col)
        }
        v.set(cx, g + 9, cz, 0x8FD0EA)
        v.set(cx - 1, g + 9, cz, 0x8FD0EA)
    }

    static func hedge(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        v.fitBox(cx - 7, g + 1, cz - 2, 14, 5, 4) { x, y, z in jit(y == g + 5 ? 0x4F7A34 : 0x3A6428, 0.1, hash(x, y, z)) }
        for k in 0 ..< 6 {
            v.set(cx - 6 + k * 2, g + 6, cz - 1 + k % 2, 0xF2EFE6)
        }
    }

    static func pediment(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0xF0ECE4) {
        v.fitBox(cx - 7, g + 1, cz - 1, 14, 2, 3, col)
        for y in 0 ..< 5 {
            for x in (-6 + y) ... (5 - y) where !(x > 2 && y > 1) {
                v.set(cx + x, g + 3 + y, cz, jit(col, 0.04, hash(x, y, 3)))
            }
        }
    }

    static func vase(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        amphora(&v, cx, cz, g, profile: [1.6, 1.2, 1.4, 2.2, 2.8, 3, 2.6, 2.2], col: 0xF0ECE4, band: 0x3A6AB8)
        flowers(&v, cx, cz, g + 8, palette: [0xD8342C, 0xE8C840], R: 2.4)
    }

    static func sundial(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        disc(4.2) { dx, dz, _ in
            v.fitBox(cx + dx, g + 1, cz + dz, 1, 2, 1, 0xF4F2EE)
        }
        for k in 0 ..< 12 {
            let a = Double(k) / 12 * Double.pi * 2
            v.set(jsRound(Double(cx) - 0.5 + cos(a) * 3.4), g + 3, jsRound(Double(cz) - 0.5 + sin(a) * 3.4), 0xE6C66A)
        }
        for k in 0 ..< 4 {
            v.fitBox(cx - 1 + k, g + 3, cz, 1, 4 - k, 1, 0xD8B04A)
        }
    }

    // MARK: Forest and garden

    static func log(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, L: Int = 12) {
        let r = 2
        for a in 0 ..< L {
            for dy in -r ..< r {
                for dz in -r ..< r {
                    let fy = Double(dy) + 0.5, fz = Double(dz) + 0.5
                    if fy * fy + fz * fz > Double(r * r) + 0.3 {
                        continue
                    }

                    let end = a == 0 || a == L - 1, top = dy >= 1
                    v.set(cx - (L >> 1) + a, g + 1 + dy + r, cz + dz, end ? 0xC49A68 : top && hash(a, dz, 3) < 0.35 ? 0x5F8A3E : jit(0x5B3D24, 0.1, hash(a, dy, dz)))
                }
            }
        }
        mushroom(&v, cx + 2, cz + 2, g + 3, stemH: 1, R: 1.4, cap: 0xD8A040, stemW: 1)
    }

    static func boulder(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, R: Double = 4, col: Int = 0x7A7A72, top: Int? = nil, seed: Int = 1) {
        var y = 0
        while Double(y) < R * 1.6 {
            let up = Double(y) >= R * 1.6 - 2
            ell(R - Double(y) * 0.35 + 0.5, R - Double(y) * 0.3 + 0.5) { dx, dz, _ in
                if hash(dx, y, dz, seed) < 0.08 {
                    return
                }

                if up, let top {
                    v.set(cx + dx, g + 1 + y, cz + dz, jit(top, 0.08, hash(dx, y, dz)))
                } else {
                    v.set(cx + dx, g + 1 + y, cz + dz, jit(col, 0.08, hash(dx >> 1, y >> 1, dz >> 1, seed)))
                }
            }
            y += 1
        }
    }

    static func berryBush(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        ell(3.6, 3.2) { dx, dz, d in
            let h = jsRound(4 - d * 2.5)
            guard h >= 1 else {
                return
            }

            for y in 1 ... h {
                v.set(cx + dx, g + y, cz + dz, y == h && hash(dx, dz, 5) < 0.25 ? 0xB8283A : jit(y == h ? 0x4F8C36 : 0x346C29, 0.08, hash(dx, y, dz)), channel: .sway)
            }
        }
    }

    static func fairyRing(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for k in 0 ..< 9 {
            let a = Double(k) / 9 * Double.pi * 2
            mushroom(&v, jsRound(Double(cx) + cos(a) * 5), jsRound(Double(cz) + sin(a) * 5), g, stemH: 1 + k % 2, R: 1.3, cap: k % 3 != 0 ? 0xE8E0D0 : 0xC8362F, stemW: 1)
        }
    }

    static func flowers(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, seed: Int = 9, palette: [Int] = [0xD8342C, 0xF2EFE6, 0x9A6AD0, 0xE8C840], R: Double = 4) {
        var r = VoxelRandom(seed: seed)
        disc(R) { dx, dz, _ in
            let x = cx + dx, z = cz + dz, gy = max(g, v.top(x, z))
            if r.next() < 0.5 {
                v.set(x, gy + 1, z, jit(0x4D7C33, 0.1, hash(x, 1, z)), channel: .sway)
            }
            if r.next() < 0.35 {
                v.set(x, gy + 2, z, VoxelColor.pick(palette, r.next()), channel: .sway)
            }
        }
    }

    // MARK: Water

    static func steppingStones(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0x8A978A) {
        for k in 0 ..< 4 {
            disc(1.8) { dx, dz, _ in
                v.set(cx - 6 + k * 4 + dx, g + 1, cz + (k % 2 != 0 ? 2 : -2) + dz, jit(col, 0.06, hash(dx, k, dz)))
            }
        }
    }

    static func lotus(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for k in 0 ..< 4 {
            let x = cx + jsRound((hash(k, 1, cx) - 0.5) * 8), z = cz + jsRound((hash(k, 2, cx) - 0.5) * 8)
            lily(&v, x, g + 1, z, r: 1.8)
            v.set(x, g + 2, z, 0xF7D2DC)
            v.set(x + 1, g + 2, z, 0xF3B6C8)
            v.set(x, g + 3, z, 0xFBE6EC)
        }
    }

    // MARK: Ice

    static func frozenTree(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        deadTree(&v, cx, cz, g, h: 12, col: 0x5A6476)
        for k in 0 ..< 14 {
            let x = cx + jsRound((hash(k, 1, cx) - 0.5) * 9), z = cz + jsRound((hash(k, 2, cx) - 0.5) * 9)
            let t = v.top(x, z)
            if t > g + 4 {
                v.set(x, t + 1, z, 0xF2F6FC)
                v.set(x, t - 1, z, 0xBFEAFF)
            }
        }
    }

    static func icicleRock(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        boulder(&v, cx, cz, g, R: 4, col: 0x5A6476, top: 0xF2F6FC)
        for k in 0 ..< 5 {
            shard(&v, cx - 4 + k * 2, cz + 4, g, h: 2 + k % 3, w: 1, col: 0xBFEAFF, edge: 0xE3F7FF)
        }
    }

    static func drift(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        ell(6, 3.5) { dx, dz, d in
            let h = jsRound(3.5 * (1 - d) + (dx > 0 ? 1 : 0))
            guard h >= 1 else {
                return
            }

            for y in 1 ... h {
                v.set(cx + dx, g + y, cz + dz, y == h ? 0xF4F8FE : 0xE3EBF6)
            }
        }
        for dx in [-3, 0, 3] {
            v.fitBox(cx + dx, g + 1, cz - 3, 1, 6, 1, dx == 0 ? 0xB83A2A : 0x6E5236)
        }
    }

    // MARK: Underworld and sanctum

    static func wisps(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        for k in 0 ..< 7 {
            let x = cx + jsRound((hash(k, 1, cz) - 0.5) * 10), z = cz + jsRound((hash(k, 2, cz) - 0.5) * 8)
            let y = g + 4 + Int(hash(k, 3, cz) * 8)
            v.set(x, y, z, 0xB8FFF4, .bright, channel: .flicker)
            if k % 2 != 0 {
                v.set(x, y - 1, z, 0x4FF0D8, .bright, channel: .flicker)
            }
        }
    }

    static func blackTree(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        deadTree(&v, cx, cz, g, h: 13, col: 0x1A1A1E)
        for k in 0 ..< 10 {
            let x = cx + jsRound((hash(k, 1, cx) - 0.5) * 8), z = cz + jsRound((hash(k, 2, cx) - 0.5) * 8), t = v.top(x, z)
            if t > g + 5 {
                v.set(x, t + 1, z, 0x2FE0C8, .bright)
            }
        }
    }

    static func chainPost(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, col: Int = 0x2E3036) {
        for dx in [-6, 6] {
            v.fitBox(cx + dx, g + 1, cz, 2, 9, 2, col)
        }
        for x in -5 ... 6 {
            let u = (Double(x) - 0.5) / 6
            let sag = jsRound(3 * (1 - u * u))
            v.set(cx + x, g + 8 - sag, cz, x % 2 != 0 ? 0x6A7078 : 0x4A4F56)
        }
    }

    static func spikeFence(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, L: Int = 14) {
        for a in 0 ..< L {
            v.set(cx - (L >> 1) + a, g + 3, cz, 0x2A2A30)
            if a % 2 == 0 {
                v.fitBox(cx - (L >> 1) + a, g + 1, cz, 1, 6, 1, 0x2A2A30)
                v.set(cx - (L >> 1) + a, g + 7, cz, 0x8A8F98)
            }
        }
        v.fitBox(cx - (L >> 1), g + 5, cz, L, 1, 1, 0x2A2A30)
    }

    static func cage(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        v.fitBox(cx - 1, g + 1, cz - 1, 2, 16, 2, 0x2A2A30)
        v.fitBox(cx - 1, g + 16, cz - 1, 7, 1, 2, 0x2A2A30)
        v.set(cx + 4, g + 15, cz, 0x6A7078)
        for y in 0 ..< 7 {
            for a in 0 ..< 5 {
                for b in 0 ..< 5 {
                    let edge = a == 0 || a == 4 || b == 0 || b == 4
                    if !edge, y != 0, y != 6 {
                        continue
                    }
                    if edge, y > 0, y < 6, (a + b) % 2 != 0 {
                        continue
                    }

                    v.set(cx + 2 + a, g + 7 + y, cz - 2 + b, 0x3A3A42)
                }
            }
        }
    }

    static func bloodBasin(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        disc(5) { dx, dz, d in
            if d > 3.8 {
                v.fitBox(cx + dx, g + 1, cz + dz, 1, 3, 1, jit(0x2E1A18, 0.1, hash(dx, dz, 1)))
            } else {
                let hot = hash(dx, dz, 3) < 0.12
                v.set(cx + dx, g + 2, cz + dz, hot ? 0xFF2A10 : 0x6A0A06, hot ? .bright : .soft, channel: .churn)
            }
        }
    }

    static func hornTotem(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int) {
        v.fitBox(cx - 1, g + 1, cz - 1, 3, 12, 3) { x, y, z in jit(0x3A2622, 0.1, hash(x, y >> 1, z)) }
        v.fitBox(cx - 2, g + 11, cz - 2, 5, 4, 5, 0x4A2E28)
        v.set(cx - 1, g + 13, cz + 3, 0xFF2A10, .bright)
        v.set(cx + 1, g + 13, cz + 3, 0xFF2A10, .bright)
        for s in [-1, 1] {
            for k in 0 ..< 6 {
                v.set(cx + s * (3 + min(k, 3)), g + 13 + max(0, k - 2), cz, k > 4 ? 0xFFFAF0 : 0xE8DCC8)
            }
        }
    }

    // MARK: Sky

    /// A floating islet whose grass top is at `cy`.
    static func islet(_ v: inout VoxelVolume, _ cx: Int, _ cy: Int, _ cz: Int, tree hasTree: Bool = false) {
        ell(6, 5) { dx, dz, d in
            let depth = jsRound((1 - d) * 7) + 1
            for k in 0 ..< depth {
                v.set(cx + dx, cy - k, cz + dz, k == 0 ? jit(0x6F9A48, 0.08, hash(dx, 1, dz)) : jit(k < 2 ? 0x9A8F80 : 0x7A6F62, 0.08, hash(dx, k, dz)))
            }
        }
        if hasTree {
            tree(&v, cx, cz, cy, trunkH: 4, R: 3.5, leaves: [0x3A6A2C, 0x4D7C33, 0x6AA043, 0x8AC060])
        }
    }

    // MARK: Lamps

    /// A bowl of fire (the research's braziers). The flames glow and flicker.
    static func fireBowl(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ y0: Int, w: Int = 8, seed: Int = 1, fire: [Int] = [0xFFF1A8, 0xFFA42A, 0xFF5A14], bowl: Int = 0x55493F) {
        let bx = cx - (w >> 1), bz = cz - (w >> 1)
        for y in y0 ..< y0 + 2 {
            for z in bz ..< bz + w {
                for x in bx ..< bx + w {
                    let rim = x == bx || x == bx + w - 1 || z == bz || z == bz + w - 1
                    if rim {
                        v.set(x, y, z, jit(bowl, 0.08, hash(x, y, z)))
                    } else if y == y0 {
                        v.set(x, y, z, 0x2A120A)
                    }
                }
            }
        }
        let c0 = Double(w - 1) / 2
        for z in bz + 1 ..< bz + w - 1 {
            for x in bx + 1 ..< bx + w - 1 {
                let fx = Double(x) - (Double(bx) + c0), fz = Double(z) - (Double(bz) + c0)
                let d = (fx * fx + fz * fz).squareRoot()
                let h = max(1, jsRound((Double(w) / 2.2 - d) * 1.7 + hash(x, 1, z, seed) * 2))
                for k in 0 ..< h {
                    let t = Double(k) / Double(max(1, h - 1))
                    v.set(x, y0 + 1 + k, z, d < 1.3 && k < h - 1 ? fire[0] : t > 0.7 ? fire[2] : fire[1], .bright, channel: .flicker)
                }
            }
        }
    }
}
