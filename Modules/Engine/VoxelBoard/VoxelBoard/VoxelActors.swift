//
//  VoxelActors.swift
//  Copyright © 2026 Theseus.
//

/// Theseus and the Minotaur as voxel models (`theseus` and `minotaur` in
/// `research/voxel-art/site/p3-engine.js:577-600`). Each volume's origin is
/// 0; +z (south) is the face the camera sees, so the eyes are there.
public enum VoxelActors {
    static func hash(_ a: Int, _ b: Int, _ c: Int) -> Double {
        VoxelNoise.hash(a, b, c)
    }

    /// 8 × 8 × 8: a darker 2-voxel base band, a lighter top, two eyes.
    public static func theseus() -> VoxelVolume {
        var v = VoxelVolume(8, 8, 8)
        v.box(0, 0, 0, 8, 8, 8) { x, y, z in
            y < 2 ? 0x2D6DB6 : y == 7 ? VoxelColor.jit(0x86C6FF, 0.03, hash(x, y, z)) : VoxelColor.jit(0x50A8FB, 0.03, hash(x, y, z))
        }
        for ex in [2, 5] {
            v.set(ex, 4, 7, 0x0E1A2A)
            v.set(ex, 5, 7, 0xFFFFFF)
        }
        return v
    }

    /// The Minotaur's body: a 12-voxel cube (the study's is 10 high; a cube
    /// keeps the SDL roll over his leading edge exact), darker at the base,
    /// lighter on top. His face and horns are attachments
    /// (``minotaurFace()``, ``minotaurHorns()``) so they can tuck in while
    /// he rolls.
    public static func minotaur() -> VoxelVolume {
        var v = VoxelVolume(12, 12, 12)
        v.box(0, 0, 0, 12, 12, 12) { x, y, z in
            y < 2 ? 0xA31414 : y == 11 ? VoxelColor.jit(0xFF4B3E, 0.03, hash(x, y, z)) : VoxelColor.jit(0xEF2222, 0.035, hash(x, y, z))
        }
        return v
    }

    /// Muzzle, nostrils, gold nose ring, eyes and brows, one or two voxels
    /// proud of the body's camera face (z = 12, 13).
    public static func minotaurFace() -> VoxelVolume {
        var v = VoxelVolume(12, 12, 2, origin: SIMD3(0, 0, 12))
        v.box(3, 1, 12, 6, 4, 1) { x, y, z in VoxelColor.jit(0xC81A1A, 0.03, hash(x, y, z)) }
        v.set(4, 3, 12, 0x2A0606)
        v.set(7, 3, 12, 0x2A0606)
        for yy in [1, 2] {
            v.set(5, yy, 13, 0xF2C544)
            v.set(6, yy, 13, 0xF2C544)
        }
        for (ex, dir) in [(2, 1), (8, -1)] {
            v.set(ex, 7, 12, 0x1A0505)
            v.set(ex + 1, 7, 12, 0x1A0505)
            v.set(dir > 0 ? ex + 1 : ex, 7, 12, 0xFFF6D0)
            v.set(ex, 8 + (dir > 0 ? 0 : 1), 12, 0x7A0D0D)
            v.set(ex + 1, 8 + (dir > 0 ? 1 : 0), 12, 0x7A0D0D)
        }
        return v
    }

    /// The two 5-voxel L horns on top of the body (y = 12 up).
    public static func minotaurHorns() -> VoxelVolume {
        var v = VoxelVolume(16, 5, 2, origin: SIMD3(-2, 12, 5))
        let top = 12, horn = 0xF1E9D6
        for (hx, out) in [(0, -1), (10, 1)] {
            let hz = 5
            v.box(hx, top, hz, 2, 1, 2, horn)
            v.box(hx + out, top + 1, hz, 2, 1, 2, horn)
            let tx = hx + out * 2 + (out > 0 ? 0 : 1)
            v.box(tx, top + 2, hz, 1, 2, 2, horn)
            v.set(tx, top + 4, hz, 0xFFFFFF)
            v.set(tx, top + 4, hz + 1, 0xFFFFFF)
        }
        return v
    }
}
