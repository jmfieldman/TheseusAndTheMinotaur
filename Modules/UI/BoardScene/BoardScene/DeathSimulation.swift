//
//  DeathSimulation.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import simd

/// How Theseus died, which decides how his body bursts.
public enum DeathKind: Equatable, Sendable {
    /// The Minotaur landed on him (pushed away from the Minotaur).
    case squish
    /// He hopped into the Minotaur (knocked back).
    case walkInto
    /// Spikes rose under him.
    case spike
    case generic
}

/// The start of a death burst, in grid space.
public struct DeathPlan: Equatable, Sendable {
    public var kind: DeathKind
    /// Base center of the body when it bursts.
    public var origin: SIMD3<Float>
    public var size: Float
    /// Theseus's travel direction (walk-into knock-back).
    public var moveDirection: SIMD2<Float>
    /// Away from the Minotaur (squish).
    public var awayDirection: SIMD2<Float>
    public var seed: UInt32

    public init(kind: DeathKind, origin: SIMD3<Float>, size: Float, moveDirection: SIMD2<Float>, awayDirection: SIMD2<Float>, seed: UInt32) {
        self.kind = kind
        self.origin = origin
        self.size = size
        self.moveDirection = moveDirection
        self.awayDirection = awayDirection
        self.seed = seed
    }
}

/// The voxel death: the body splits into 4×4×4 cubes that fly, bounce and
/// settle (`SDL/src/render/death_anim.c`). Deterministic for a plan, and
/// precomputed as frames, so it can play forward, scrub, and run backward
/// for undo.
public struct DeathSimulation: Sendable {
    public struct Voxel: Equatable, Sendable {
        public var position: SIMD3<Float>
        public var orientation: simd_quatf
    }

    public static let divisions = 4
    public static let maxDuration: Float = 3
    public static let frameRate: Float = 60
    /// How long undo takes to rewind a death.
    public static let rewindDuration: Float = 1.5

    public let plan: DeathPlan
    public let voxelSize: Float
    /// `frames[i][v]`: voxel `v` at time `i / frameRate`.
    public let frames: [[Voxel]]
    /// When every voxel came to rest (or the cap).
    public let settleTime: Float

    private struct Body {
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        var orientation: simd_quatf
        var spin: SIMD3<Float>
        var restTime: Float = 0
        var isResting = false
    }

    /// Simulates the burst against `level`'s walls (including the boundary).
    public init(plan: DeathPlan, level: CompiledLevel) {
        self.plan = plan
        let n = Self.divisions
        let size = plan.size / Float(n)
        self.voxelSize = size
        var random = SimRandom(seed: plan.seed)
        var bodies: [Body] = []
        bodies.reserveCapacity(n * n * n)
        for ix in 0 ..< n {
            for iy in 0 ..< n {
                for iz in 0 ..< n {
                    let local = SIMD3(Float(ix) + 0.5, Float(iy) + 0.5, Float(iz) + 0.5) * size - SIMD3(plan.size / 2, 0, plan.size / 2)
                    let position = plan.origin + local
                    var radial = SIMD2(local.x, local.z)
                    if simd_length(radial) < 0.001 {
                        let angle = random.float() * 2 * .pi
                        radial = SIMD2(cos(angle), sin(angle))
                    }
                    radial = simd_normalize(radial)
                    var horizontal: SIMD2<Float>
                    var up: Float
                    var spin = SIMD3(random.signed(6), random.signed(6), random.signed(6))
                    switch plan.kind {
                    case .generic:
                        horizontal = radial * (4 + random.signed(1.5))
                        up = random.range(2, 5)

                    case .squish:
                        horizontal = radial * 2.5 + plan.awayDirection * 0.8
                        up = 0
                        spin = SIMD3(random.signed(1), random.signed(6), random.signed(1))

                    case .walkInto:
                        horizontal = -plan.moveDirection * 1.8 + radial * 0.8
                        up = random.range(1.5, 3)

                    case .spike:
                        horizontal = radial * 1.6
                        up = random.range(1, 2.5)
                    }
                    bodies.append(Body(position: position, velocity: SIMD3(horizontal.x, up, horizontal.y), orientation: simd_quatf(angle: 0, axis: [0, 1, 0]), spin: spin))
                }
            }
        }

        let dt = 1 / Self.frameRate
        let half = size / 2
        let frameCount = Int(Self.maxDuration * Self.frameRate) + 1
        var frames: [[Voxel]] = []
        frames.reserveCapacity(frameCount)
        var settle = Self.maxDuration
        for frame in 0 ..< frameCount {
            frames.append(bodies.map { Voxel(position: $0.position, orientation: $0.orientation) })
            if bodies.allSatisfy(\.isResting) {
                settle = min(settle, Float(frame) * dt)
                continue
            }

            // Four substeps per frame keep bounces stable.
            let h = dt / 4
            for _ in 0 ..< 4 {
                for i in bodies.indices where !bodies[i].isResting {
                    Self.step(&bodies[i], dt: h, half: half, level: level)
                }
            }
        }
        self.frames = frames
        self.settleTime = settle
    }

    private static func step(_ body: inout Body, dt: Float, half: Float, level: CompiledLevel) {
        body.velocity.y -= 9.8 * dt
        var next = body.position + body.velocity * dt

        // Walls: a voxel below wall height can't cross a walled tile edge.
        if next.y < BoardGeometry.wallHeight + half {
            let fromX = Int(body.position.x.rounded(.down))
            let fromZ = Int(body.position.z.rounded(.down))
            let toX = Int(next.x.rounded(.down))
            let toZ = Int(next.z.rounded(.down))
            if toX != fromX, blocked(level, x: fromX, z: fromZ, dx: toX - fromX, dz: 0) {
                next.x = body.position.x
                body.velocity.x = -body.velocity.x * 0.5
            }
            if toZ != fromZ, blocked(level, x: fromX, z: fromZ, dx: 0, dz: toZ - fromZ) {
                next.z = body.position.z
                body.velocity.z = -body.velocity.z * 0.5
            }
        }

        let onBoard = next.x >= 0 && next.z >= 0 && next.x < Float(level.width) && next.z < Float(level.height)
        if onBoard, next.y < half {
            next.y = half
            if body.velocity.y < 0 {
                body.velocity.y = -body.velocity.y * 0.35
                body.velocity.x *= 0.85
                body.velocity.z *= 0.85
                body.spin *= 0.7
                if body.velocity.y < 0.3 {
                    body.velocity.y = 0
                }
            }
            let friction = exp(-3 * dt)
            body.velocity.x *= friction
            body.velocity.z *= friction
        }
        body.position = next

        let angle = simd_length(body.spin) * dt
        if angle > 0 {
            body.orientation = simd_normalize(simd_quatf(angle: angle, axis: simd_normalize(body.spin)) * body.orientation)
        }

        if simd_length(body.velocity) < 0.08, body.position.y <= half + 0.001 {
            body.restTime += dt
            if body.restTime >= 0.3 {
                body.isResting = true
            }
        } else {
            body.restTime = 0
        }
        // Fell off the board edge: let it drop out of sight, then rest.
        if body.position.y < -2 {
            body.isResting = true
        }
    }

    private static func blocked(_ level: CompiledLevel, x: Int, z: Int, dx: Int, dz: Int) -> Bool {
        guard x >= 0, z >= 0, x < level.width, z < level.height else {
            return false
        }

        let direction: Direction =
            if dx > 0 {
                .east
            } else if dx < 0 {
                .west
            } else if dz > 0 {
                .north
            } else {
                .south
            }
        return level.wallMasks[level.tileIndex(Tile(x: x, y: z))] & direction.bit != 0
    }

    /// The voxels at `time` seconds into the burst.
    public func voxels(at time: Float) -> [Voxel] {
        let f = min(max(time, 0), Self.maxDuration) * Self.frameRate
        let i = min(Int(f), frames.count - 1)
        let j = min(i + 1, frames.count - 1)
        let s = f - Float(i)
        return zip(frames[i], frames[j]).map { a, b in
            Voxel(position: simd_mix(a.position, b.position, SIMD3(repeating: s)), orientation: simd_slerp(a.orientation, b.orientation, s))
        }
    }
}

/// A small deterministic generator for the burst.
struct SimRandom {
    var state: UInt32

    init(seed: UInt32) {
        self.state = seed == 0 ? 0x9E37_79B9 : seed
    }

    mutating func float() -> Float {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return Float(state & 0x7FFFFF) / Float(0x800000)
    }

    mutating func range(_ low: Float, _ high: Float) -> Float {
        low + (high - low) * float()
    }

    mutating func signed(_ magnitude: Float) -> Float {
        (float() * 2 - 1) * magnitude
    }
}
