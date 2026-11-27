//
//  BoardBlueprintTests.swift
//  Copyright © 2026 Theseus.
//

@testable import BoardScene
import Foundation
import LevelModel
import LevelModelTestHelpers
import Metal
import simd
import Testing

/// A 4×4 board with an L of interior walls meeting at grid vertex (2, 2):
/// the south and east sides of tile (1, 2).
private let level = Level.ascii([
    "+-+-+-+-+",
    "|      E|",
    "+ + + + +",
    "|   |   |",
    "+ +-+ + +",
    "|       |",
    "+ + + + +",
    "|T     M|",
    "+-+-+-+-+",
], entranceSide: .west, exitSide: .east)

struct BoardBlueprintTests {
    let stage = BoardStage(level: level)

    @Test func wallsAreOneBoxPerEdgeWithCornerBlocks() {
        let blueprint = BoardBlueprint.make(stage, style: .stoneLabyrinth)
        let walls = blueprint.boxes.filter {
            if case .wall = $0.surface {
                true
            } else {
                false
            }
        }
        #expect(walls.allSatisfy { abs($0.size.y - 0.30) < 0.0001 })
        // The interior L: a horizontal wall under (1, 2) and a vertical one east of (1, 2) meet at (2, 2).
        #expect(BoardBlueprint.isCorner(level, 2, 2))
        #expect(walls.contains { $0.surface == .wall(.corner) && abs($0.min.x - 1.9) < 0.001 && abs($0.min.z - 1.9) < 0.001 })
        // A straight boundary run has no corner block between tiles; board corners do.
        #expect(!BoardBlueprint.isCorner(level, 2, 0))
        #expect(BoardBlueprint.isCorner(level, 4, 0))
        // Next to the entrance door the boundary is a free end, not a corner.
        #expect(!BoardBlueprint.isCorner(level, 0, 0))
        // Segments next to a corner are trimmed by 0.098.
        let trimmed = walls.first { $0.surface == .wall(.horizontal) && abs($0.min.z - 1.9) < 0.001 }
        #expect(trimmed.map { abs($0.size.x - 0.902) < 0.001 } == true)
    }

    @Test func doorsAreOpenings() {
        #expect(!BoardBlueprint.hasVerticalWall(level, 0, 0))
        #expect(BoardBlueprint.hasVerticalWall(level, 0, 1))
        #expect(!BoardBlueprint.hasVerticalWall(level, 4, 3))
        let blueprint = BoardBlueprint.make(stage, style: .stoneLabyrinth)
        let frames = blueprint.boxes.filter { $0.surface == .trim && $0.castsShadow }
        #expect(frames.count == 6)
    }

    @Test func floorIsACheckerWithJitter() {
        let blueprint = BoardBlueprint.make(stage, style: .stoneLabyrinth)
        let a = blueprint.floorColors[0][0]
        let b = blueprint.floorColors[0][1]
        #expect(simd_length(a - BoardStyle.stoneLabyrinth.palette.floorA) < 0.02)
        #expect(simd_length(b - BoardStyle.stoneLabyrinth.palette.floorB) < 0.02)
        // Same level id, same jitter.
        #expect(BoardBlueprint.make(stage, style: .stoneLabyrinth).floorColors == blueprint.floorColors)
    }

    @Test func wallsShadowTheFloorTowardTheCamera() {
        let blueprint = BoardBlueprint.make(stage, style: .stoneLabyrinth)
        let lightmap = Lightmap(stage: stage, boxes: blueprint.boxes, shadow: BoardStyle.stoneLabyrinth.floorShadow)
        // Just south of the interior wall at z = 2 (offset −0.05) is dark; the open middle is lit.
        #expect(lightmap.light(at: SIMD2(1.5, 1.86)) < 0.7)
        #expect(lightmap.light(at: SIMD2(2.5, 1.0)) == 1)
    }
}

struct SDLMathTests {
    @Test func easingMatchesTheTweenLibrary() {
        #expect(Ease.outCubic(0.5) == 0.875)
        #expect(Ease.parabolicArc(0.5) == 1)
        #expect(Ease.inOutQuad(0.25) == 0.125)
        #expect(Ease.smooth(0.5) == 0.5)
    }

    @Test func noiseIsStableAndInRange() {
        let a = ShaderNoise.fbm(SIMD2(1.3, 4.7))
        #expect(a == ShaderNoise.fbm(SIMD2(1.3, 4.7)))
        #expect(a >= 0 && a <= 1)
        let h = ShaderNoise.hash2d(SIMD2(3, 9))
        #expect(h >= 0 && h < 1)
    }

    @Test func dioramaRandomIsSeededByLevelID() {
        var a = DioramaRandom(levelID: "level-0001")
        var b = DioramaRandom(levelID: "level-0001")
        var c = DioramaRandom(levelID: "level-0002")
        let first = a.next()
        #expect(first == b.next())
        #expect(first != c.next())
    }

    @Test func wallSlabsHaveDarkMortarBetweenThem() {
        let box = BlueprintBox(min: [0, 0, -0.1], size: [1, 0.3, 0.2], color: BoardStyle.stoneLabyrinth.palette.wall, surface: .wall(.horizontal), castsShadow: true)
        let style = BoardStyle.stoneLabyrinth
        // Sample across the south face at mid-height: brightness dips at slab joints.
        let samples = stride(from: Float(0.01), to: 0.99, by: 0.01).map { x in
            simd_reduce_add(WallSurface.color(at: [x, 0.15, -0.1], normal: [0, 0, -1], box: box, kind: .horizontal, style: style))
        }
        #expect((samples.max() ?? 0) - (samples.min() ?? 0) > 0.1)
        // The floor seam is darker than mid-wall.
        let seam = WallSurface.gradient(y: 0, normal: [0, 0, -1], box: box, softness: 0.1)
        let mid = WallSurface.gradient(y: 0.15, normal: [0, 0, -1], box: box, softness: 0.1)
        #expect(seam < mid)
    }
}

struct BoardBakeTests {
    @Test func bakesTheBoardAndItsMovingPieces() {
        let level = Level.random(width: 8, height: 8, density: 0.3, seed: 3)
        let stage = BoardStage(level: level)
        let bake = BoardBake.make(stage, style: .stoneLabyrinth)
        #expect(!bake.board.isEmpty)
        #expect(bake.board.pixels.count == bake.board.width * bake.board.height * 4)
        #expect(bake.board.positions.count == bake.board.uvs.count)
        #expect(bake.board.uvs.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 })
        #expect(!bake.spike.isEmpty)
        #expect(!bake.gate.isEmpty)
    }
}

struct WatercolorEffectTests {
    @Test func theKernelCompilesIntoTheModule() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        var effect = WatercolorEffect()
        effect.prepare(for: device)
        #expect(effect.isPrepared)
    }
}
