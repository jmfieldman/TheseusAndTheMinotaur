//
//  VoxelBoardTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import LevelModelTestHelpers
import simd
import Testing
@testable import VoxelBoard

/// A 4×4 board: a walled-in tile at (2, 3) (blocked), spikes at (2, 1), and
/// a plate at (3, 1) linked to the gap north of (3, 2).
private let level: Level = {
    var level = Level.ascii([
        "+-+-+-+-+",
        "|   |.|E|",
        "+ + +-+ +",
        "| |     |",
        "+ + + + +",
        "|    S P|",
        "+ + + + +",
        "|T     M|",
        "+-+-+-+-+",
    ], id: "voxel-test", entranceSide: .west, exitSide: .east)
    level.features.setLink(Edge(tile: Tile(x: 3, y: 2), side: .north), to: Tile(x: 3, y: 1))
    return level
}()

struct VoxelNoiseTests {
    @Test func hashMatchesTheResearchEngine() {
        // Reference values from p3-engine.js run under Node.
        #expect(abs(VoxelNoise.hash(3, 9, 1) - 0.958_643_272_984_772_9) < 1E-12)
        #expect(abs(VoxelNoise.hash(-5, 7, 200, 42) - 0.210_013_761_185_109_62) < 1E-12)
        #expect(abs(VoxelNoise.hash(1000, -3, 7, 9) - 0.472_830_451_559_275_4) < 1E-12)
    }

    @Test func randomMatchesMulberry32() {
        var r = VoxelRandom(seed: 202 * 7 + 3)
        #expect(abs(r.next() - 0.158_091_001_445_427_54) < 1E-12)
        #expect(abs(r.next() - 0.517_700_976_924_970_7) < 1E-12)
        #expect(abs(r.next() - 0.617_842_778_097_838_2) < 1E-12)
    }

    @Test func colorHelpers() {
        #expect(VoxelColor.shade(0x804020, 0.5) == 0x402010)
        #expect(VoxelColor.mix(0x000000, 0xFFFFFF, 0.5) == 0x808080)
        #expect(VoxelColor.jit(0x808080, 0.1, 0.5) == 0x808080)
    }
}

struct VoxelVolumeTests {
    @Test func packsColorGlowAndChannel() {
        var v = VoxelVolume(4, 4, 4, origin: SIMD3(10, 0, 10))
        v.set(11, 2, 12, 0x123456, .bright, channel: .flicker)
        let cell = v.cell(11, 2, 12)
        #expect(VoxelVolume.color(of: cell) == 0x123456)
        #expect(VoxelVolume.glow(of: cell) == .bright)
        #expect(VoxelVolume.channel(of: cell) == VoxelChannel.flicker.rawValue)
        #expect(v.get(0, 0, 0) == -1)
        #expect(v.top(11, 12) == 2)
        let cropped = v.cropped()
        #expect(cropped?.origin == SIMD3(11, 2, 12))
        #expect(cropped?.sizeX == 1)
    }
}

struct BoardPlanTests {
    let plan = BoardPlan(level: level)

    @Test func rowsRunFromTheNorth() {
        #expect(plan.row(of: Tile(x: 0, y: 3)) == 0)
        #expect(plan.tile(3, 0) == Tile(x: 0, y: 0))
    }

    @Test func aWalledInTileIsBlocked() {
        // Tile (2, 3), "." in the art, is walled on every side.
        #expect(plan.isBlocked(0, 2))
        #expect(plan.isolated[0][2])
        #expect(!plan.isBlocked(1, 1))
    }

    @Test func doorsAndLinkedEdges() {
        #expect(plan.doors.count == 2)
        #expect(plan.vertical[3][0] == .entrance)
        #expect(plan.vertical[0][4] == .exit)
        guard case .linked(_, closedAtRest: false) = plan.horizontal[1][3] else {
            Issue.record("expected a plate-linked gap north of (3, 2)")
            return
        }
    }
}

struct VoxelBoardBuilderTests {
    let board = VoxelBoardBuilder().build(level, biome: StoneLabyrinth())

    @Test func buildsTheBoardAndItsPieces() {
        let margins = VoxelFraming.margins(width: 4, height: 4)
        #expect(board.volume.sizeX == 4 * 16 + margins.west + margins.east)
        #expect(board.volume.sizeZ == 4 * 16 + margins.north + margins.south)
        #expect(board.volume.solidCount > 10000)
        #expect(board.pieces.contains { $0.role == .spikes(Tile(x: 2, y: 1)) })
        #expect(board.pieces.contains { $0.role == .plate(Tile(x: 3, y: 1)) })
        #expect(board.pieces.contains { $0.role == .entranceGate })
        #expect(board.pieces.contains {
            if case .linkedEdge = $0.role {
                true
            } else {
                false
            }
        })
        #expect(!board.lights.isEmpty && board.lights.count <= 10)
    }

    @Test func theFloorIsAtTheWalkingSurface() {
        let x = board.tileX(1) + 8, z = board.tileZ(1) + 8
        #expect(board.volume.top(x, z) == VoxelScale.floorY - 1)
    }

    @Test func wallsStandOnEdges() {
        // The wall between (0, 2) and (1, 2) in level terms: plan row 1, column line 1.
        let x = board.tileX(1), z = board.tileZ(1) + 8
        #expect(board.volume.solid(x, VoxelScale.floorY + 2, z))
    }

    @Test func theFinishLineIsOutsideTheExitDoor() {
        func brightness(_ x: Int, _ z: Int) -> Int {
            let c = board.volume.get(x, VoxelScale.floorY - 1, z)
            return ((c >> 16) & 255) + ((c >> 8) & 255) + (c & 255)
        }
        // The exit is on the east side of row 0; the patch starts one voxel out.
        let x = board.tileX(4) + 2, z = board.tileZ(0) + 1
        #expect(brightness(x, z) - brightness(x, z + 2) > 120)
        // The exit tile itself is plain floor: neighboring squares match.
        let tx = board.tileX(3) + 4, tz = board.tileZ(0) + 4
        #expect(abs(brightness(tx, tz) - brightness(tx, tz + 2)) < 60)
    }

    @Test func isDeterministic() {
        let again = VoxelBoardBuilder().build(level, biome: StoneLabyrinth())
        #expect(again == board)
    }

    @Test func roundTripsThroughAFile() throws {
        let data = try VoxelBoardFile.encode(board)
        let decoded = try VoxelBoardFile.decode(data)
        #expect(decoded == board)
        #expect(VoxelBoardFile.isCurrent(decoded, for: level))
        var changed = level
        changed.minotaurStart = Tile(x: 3, y: 1)
        #expect(!VoxelBoardFile.isCurrent(decoded, for: changed))
        #expect(data.count < board.volume.cells.count)
    }
}

struct VoxelFramingTests {
    @Test func marginsFillATallPortraitScreen() {
        let m = VoxelFraming.margins(width: 8, height: 8)
        // More ground north and south than beside the board, more south than north.
        #expect(m.north > m.west && m.south > m.north)
        // The whole screen's worth of ground is there on the tallest phone.
        let view = VoxelFraming.viewWidth(width: 8, height: 8, aspect: VoxelFraming.tallestAspect)
        let depth = view * VoxelFraming.tallestAspect / sin(VoxelFraming.pitchDegrees * .pi / 180)
        #expect(Double(8 * 16 + m.north + m.south) >= depth * 16)
        #expect(Double(8 * 16 + m.west + m.east) >= view * 16)
    }

    @Test func marginsFillALandscapeTV() {
        let m = VoxelFraming.margins(width: 8, height: 8)
        let view = VoxelFraming.viewWidth(width: 8, height: 8, aspect: VoxelFraming.landscapeAspect, band: VoxelFraming.landscapeBand)
        #expect(Double(8 * 16 + m.west + m.east) >= view * 16)
        let depth = view * VoxelFraming.landscapeAspect / sin(VoxelFraming.pitchDegrees * .pi / 180)
        #expect(Double(8 * 16 + m.north + m.south) >= depth * 16)
    }

    @Test func tallBoardsGetWiderSides() {
        let tall = VoxelFraming.margins(width: 4, height: 16)
        let square = VoxelFraming.margins(width: 4, height: 4)
        #expect(tall.west > square.west)
        #expect(VoxelFraming.margins(width: 16, height: 16).west >= VoxelScale.margin)
    }
}

struct VoxelMesherTests {
    @Test func aLoneCubeHasSixLitFaces() throws {
        var v = VoxelVolume(3, 3, 3)
        v.set(1, 1, 1, 0xFFFFFF)
        let atmosphere = StoneLabyrinth().atmosphere
        let mesher = VoxelMesher(lighting: VoxelLighting(atmosphere: atmosphere, lights: []), occluder: v)
        let mesh = mesher.mesh(v)
        #expect(mesh.faceCount == 6)
        #expect(mesh.positions.count == 24)
        #expect(mesh.indices.count == 36)
        // The top face (sunlit) is brighter than the bottom.
        let red = mesh.colors.map { Int($0 & 0xFF) }
        #expect(try #require(red.max()) > #require(red.min()))
    }

    @Test func meshesABoard() {
        let board = VoxelBoardBuilder().build(level, biome: StoneLabyrinth())
        let mesher = VoxelMesher(lighting: VoxelLighting(atmosphere: board.atmosphere, lights: board.lights), occluder: board.volume)
        let mesh = mesher.mesh(board.volume)
        #expect(mesh.faceCount > 20000)
        #expect(mesh.extras.contains { $0.x == Float(VoxelChannel.flicker.rawValue) })
    }

    @Test func actorsHaveFaces() {
        #expect(VoxelActors.theseus().solidCount == 8 * 8 * 8)
        #expect(VoxelActors.minotaur().solidCount == 12 * 12 * 12)
        #expect(VoxelActors.minotaurFace().solidCount > 20)
        #expect(VoxelActors.minotaurHorns().solidCount > 10)
    }
}
