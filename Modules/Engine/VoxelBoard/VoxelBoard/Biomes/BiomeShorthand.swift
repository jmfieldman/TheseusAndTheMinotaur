//
//  BiomeShorthand.swift
//  Copyright © 2026 Theseus.
//

/// The research's short helper names (`hash`, `vnoise`, `fbm`, `jit`, …),
/// so a biome's hooks read like `research/voxel-art/site/p3-biomes.js`.
/// Static closures (pits) use ``VoxelNoise`` and ``VoxelColor`` directly.
extension Biome {
    func hash(_ a: Int, _ b: Int, _ c: Int, _ s: Int = 0) -> Double {
        VoxelNoise.hash(a, b, c, s)
    }

    func vnoise(_ x: Int, _ z: Int, _ scale: Double, _ seed: Int) -> Double {
        VoxelNoise.vnoise(x, z, scale, seed)
    }

    func vnoise(_ x: Double, _ z: Double, _ scale: Double, _ seed: Int) -> Double {
        VoxelNoise.vnoise(x, z, scale, seed)
    }

    func fbm(_ x: Int, _ z: Int, _ scale: Double, _ seed: Int) -> Double {
        VoxelNoise.fbm(x, z, scale, seed)
    }

    func fbm(_ x: Double, _ z: Double, _ scale: Double, _ seed: Int) -> Double {
        VoxelNoise.fbm(x, z, scale, seed)
    }

    func jit(_ color: Int, _ amount: Double, _ h: Double) -> Int {
        VoxelColor.jit(color, amount, h)
    }

    func shade(_ color: Int, _ factor: Double) -> Int {
        VoxelColor.shade(color, factor)
    }

    func pick<T>(_ items: [T], _ h: Double) -> T {
        VoxelColor.pick(items, h)
    }
}

extension BuildContext {
    /// Builds a prop as a piece moved by an ambient effect (see
    /// ``addAnimatedProp(_:x0:y0:z0:w:h:d:pivot:parameters:_:)``) and clears
    /// the board's voxels where the piece stands, as drawing the prop into
    /// the board would have replaced them.
    @discardableResult
    func addMovingProp(_ kind: String, x0: Int, y0: Int, z0: Int, w: Int, h: Int, d: Int, pivot: SIMD3<Float>, parameters: [String: Float], _ build: (inout VoxelVolume) -> Void) -> Int? {
        guard let effect = addAnimatedProp(kind, x0: x0, y0: y0, z0: z0, w: w, h: h, d: d, pivot: pivot, parameters: parameters, build),
              let index = effects[effect].piece
        else {
            return nil
        }

        let piece = pieces[index].volume
        for y in 0 ..< piece.sizeY {
            for z in 0 ..< piece.sizeZ {
                for x in 0 ..< piece.sizeX where piece.cells[piece.localIndex(x, y, z)] != 0 {
                    vol.clear(x + piece.origin.x, y + piece.origin.y, z + piece.origin.z)
                }
            }
        }
        return effect
    }

    /// A gear (``Props/gear(_:_:_:_:R:teeth:thick:col:axis:rot:)``) that
    /// turns about its axle at `speed` radians a second.
    func spinningGear(_ cx: Int, _ cy: Int, _ cz: Int, R: Int, teeth: Int, thick: Int, col: Int, axis: Character = "y", rot: Double = 0, speed: Float) {
        let B = R + 3, half = Float(thick) / 2
        let box: (x: Int, y: Int, z: Int, w: Int, h: Int, d: Int)
        let pivot: SIMD3<Float>
        let axisIndex: Float
        switch axis {
        case "x":
            box = (cx, cy - B, cz - B, thick, 2 * B, 2 * B)
            pivot = SIMD3(Float(cx) + half, Float(cy), Float(cz))
            axisIndex = 0

        case "z":
            box = (cx - B, cy - B, cz, 2 * B, 2 * B, thick)
            pivot = SIMD3(Float(cx), Float(cy), Float(cz) + half)
            axisIndex = 2

        default:
            box = (cx - B, cy, cz - B, 2 * B, thick, 2 * B)
            pivot = SIMD3(Float(cx), Float(cy) + half, Float(cz))
            axisIndex = 1
        }
        addMovingProp("spin", x0: box.x, y0: box.y, z0: box.z, w: box.w, h: box.h, d: box.d, pivot: pivot, parameters: ["axis": axisIndex, "speed": speed]) { v in
            Props.gear(&v, cx, cy, cz, R: R, teeth: teeth, thick: thick, col: col, axis: axis, rot: rot)
        }
    }
}
