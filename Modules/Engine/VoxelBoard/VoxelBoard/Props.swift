//
//  Props.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// The parametric prop kit (`research/voxel-art/site/p3-props.js`). Every
/// prop is unit voxels; `(cx, cz)` is a footprint center and `g` the ground
/// height it stands on (its first voxel goes at `g + 1`). Options keep the
/// research's names and defaults.
public enum Props {
    private static let FY = VoxelScale.floorY

    static func hash(_ a: Int, _ b: Int, _ c: Int, _ s: Int = 0) -> Double {
        VoxelNoise.hash(a, b, c, s)
    }

    static func jit(_ color: Int, _ amount: Double, _ h: Double) -> Int {
        VoxelColor.jit(color, amount, h)
    }

    static func shade(_ color: Int, _ factor: Double) -> Int {
        VoxelColor.shade(color, factor)
    }

    /// Calls `body(dx, dz, distance)` for each cell of a disc of radius `r`.
    public static func disc(_ r: Double, _ body: (Int, Int, Double) -> Void) {
        let bound = Int(r.rounded(.up)) + 1
        for dz in -bound ..< bound {
            for dx in -bound ..< bound {
                let fx = Double(dx) + 0.5, fz = Double(dz) + 0.5
                if fx * fx + fz * fz <= r * r {
                    body(dx, dz, (fx * fx + fz * fz).squareRoot())
                }
            }
        }
    }

    /// A round column; `broken` crumbles its top. Returns its top height.
    @discardableResult
    public static func column(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, w: Int = 6, h: Int = 14, broken: Bool = false, col: Int = 0xD8D2C4, cap: Int? = nil, base: Int? = nil, fluted: Bool = false, moss: Bool = false, snow: Bool = false, seed: Int = 1) -> Int {
        let r0 = Double(w) / 2
        let shaft = col, capColor = cap ?? shade(shaft, 1.06), baseColor = base ?? shade(shaft, 0.9)
        let bound = Int(r0.rounded(.down))
        guard h >= 1 else {
            return g
        }

        for y in 1 ... h {
            let yy = g + y, isBase = y <= 2, isCap = !broken && y > h - 2
            for dz in (-bound - 1) ..< (bound + 1) {
                for dx in (-bound - 1) ..< (bound + 1) {
                    let fx = Double(dx) + 0.5, fz = Double(dz) + 0.5
                    if !(isBase || isCap), fx * fx + fz * fz > r0 * r0 + 0.6 {
                        continue
                    }

                    let x = cx + dx, z = cz + dz
                    if broken, y > h - 4, hash(x, yy, z, seed) < Double(y - (h - 4)) * 0.3 {
                        continue
                    }

                    var c = isBase ? baseColor : isCap ? capColor : shaft
                    if !isBase, !isCap, fluted, Int(((atan2(fz, fx) + .pi) / (.pi / 6)).rounded(.down)) % 2 != 0 {
                        c = shade(c, 0.86)
                    }
                    if moss, hash(x, yy, z, seed + 1) < 0.22 * (1 - Double(y) / Double(h)) + (y < 4 ? 0.25 : 0) {
                        c = jit(0x5F8A3E, 0.12, hash(x, yy, z))
                    }
                    if snow, y == h {
                        c = 0xF2F6FC
                    }
                    v.set(x, yy, z, jit(c, 0.04, hash(x, yy, z, seed)))
                }
            }
        }
        return g + h
    }

    /// A column lying on its side along `axis` ("x" or "z").
    public static func drum(_ v: inout VoxelVolume, _ x0: Int, _ z0: Int, _ g: Int, r: Int = 3, len: Int = 10, col: Int = 0xD8D2C4, axis: Character = "x", fluted: Bool = false, moss: Bool = false, seed: Int = 1) {
        for a in 0 ..< len {
            for dy in -r ..< r {
                for dk in -r ..< r {
                    let fy = Double(dy) + 0.5, fk = Double(dk) + 0.5
                    if fy * fy + fk * fk > Double(r * r) + 0.5 {
                        continue
                    }
                    if a == 0 || a == len - 1, hash(a, dy, dk, seed) < 0.25 {
                        continue
                    }

                    let x = axis == "x" ? x0 + a : x0 + dk, z = axis == "x" ? z0 + dk : z0 + a, y = g + 1 + dy + r
                    var c = col
                    if fluted, Int(((atan2(fy, fk) + .pi) / (.pi / 6)).rounded(.down)) % 2 != 0 {
                        c = shade(c, 0.86)
                    }
                    if a == 0 || a == len - 1 {
                        c = shade(c, 1.05)
                    }
                    if moss, fy > Double(r) * 0.4, hash(x, y, z, seed) < 0.35 {
                        c = jit(0x6A9A42, 0.12, hash(x, y, z))
                    }
                    v.set(x, y, z, jit(c, 0.04, hash(x, y, z, seed)))
                }
            }
        }
    }

    public static func amphora(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, _ g: Int, profile: [Double] = [1.5, 2.3, 2.9, 3.1, 2.9, 2.4, 1.6, 1.1, 1.1, 1.7], col: Int = 0xB8643A, band: Int = 0x2B1A12) {
        for (i, r) in profile.enumerated() {
            disc(r) { dx, dz, _ in
                let y = g + 1 + i, isBand = i == 4 || (i == 2 && (dx + dz) % 2 == 0)
                v.set(cx + dx, y, cz + dz, isBand ? band : jit(col, 0.05, hash(dx, y, dz)))
            }
        }
        for s in [-1, 1] {
            v.set(cx + (s > 0 ? 2 : -3), g + 8, cz, col)
            v.set(cx + (s > 0 ? 2 : -3), g + 7, cz, col)
        }
    }

    /// Scattered blocks dropped onto whatever is below them.
    public static func rubble(_ v: inout VoxelVolume, _ cx: Int, _ cz: Int, n: Int = 6, R: Double = 5, palette: [Int] = [0x8A8478, 0x6D685F, 0xB7AD97], min minSize: Int = 2, max maxSize: Int = 4, seed: Int = 5) {
        var r = VoxelRandom(seed: seed)
        for _ in 0 ..< n {
            let s = minSize + Int((r.next() * Double(maxSize - minSize + 1)).rounded(.down))
            let x = jsRound(Double(cx) + (r.next() - 0.5) * 2 * R)
            let z = jsRound(Double(cz) + (r.next() - 0.5) * 2 * R)
            let y = v.top(x + (s >> 1), z + (s >> 1)) + 1
            let c = VoxelColor.pick(palette, r.next())
            let height = Swift.max(1, s - 1 - Int((r.next() * 2).rounded(.down)))
            v.box(x, y, z, s, height, s) { xx, yy, zz in jit(c, 0.06, hash(xx, yy, zz)) }
        }
    }

    /// A pedestal under a lamp, clearing room around it. Returns its top.
    @discardableResult
    public static func lampPedestal(_ ctx: BuildContext, _ cx: Int, _ cz: Int, _ w: Int, _ col: Int) -> Int {
        let base = ctx.palette.plinthBottom ?? 0
        ctx.vol.clearBox(cx - (w >> 1) - 2, base, cz - (w >> 1) - 2, w + 4, 50, w + 4)
        ctx.vol.box(cx - (w >> 1), base, cz - (w >> 1), w, FY + 1 - base, w) { x, y, z in
            y == FY ? jit(shade(col, 1.15), 0.04, hash(x, y, z)) : jit(col, 0.08, hash(y / 3, x >> 1, z))
        }
        return FY
    }

    /// A cube lantern: an iron frame on the edges and a glowing core that
    /// flickers.
    public static func lanternHead(_ v: inout VoxelVolume, _ x0: Int, _ y0: Int, _ z0: Int, _ s: Int, frame: Int, glow: Int) {
        for y in y0 ..< y0 + s {
            for z in z0 ..< z0 + s {
                for x in x0 ..< x0 + s {
                    let ex = x == x0 || x == x0 + s - 1, ey = y == y0 || y == y0 + s - 1, ez = z == z0 || z == z0 + s - 1
                    let edges = (ex ? 1 : 0) + (ey ? 1 : 0) + (ez ? 1 : 0)
                    if edges >= 2 {
                        v.set(x, y, z, frame)
                    } else if ey {
                        v.set(x, y, z, shade(frame, 1.2))
                    } else {
                        v.set(x, y, z, ex || ez ? glow : shade(glow, 1.3), .bright, channel: .flicker)
                    }
                }
            }
        }
    }
}
