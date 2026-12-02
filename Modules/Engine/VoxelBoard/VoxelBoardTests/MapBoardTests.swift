//
//  MapBoardTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import LevelModelTestHelpers
import Testing
@testable import VoxelBoard

private func level(_ id: String) -> Level {
    Level.ascii([
        "+-+-+-+",
        "|T   E|",
        "+ + +-+",
        "|   |M|",
        "+-+-+-+",
    ], id: id, entranceSide: .west, exitSide: .east)
}

/// Two 3×2 levels down a 10-wide map.
private let layout = MapLayout(id: "test-map", width: 10, height: 20, entries: [
    .init(level: level("a"), x: 2, y: 2),
    .init(level: level("b"), x: 5, y: 12),
])

@Suite(.timeLimit(.minutes(1)))
struct MapBoardTests {
    private let biome = BiomeCatalog.fallback

    @Test func buildsChunksThatCoverTheMap() {
        let map = MapBoardBuilder().build(layout, biome: biome)
        #expect(map.levels.map(\.id) == ["a", "b"])
        #expect(map.chunks.count == 2)
        #expect(map.chunks[0].volume.origin.z == 0)
        #expect(map.chunks[1].volume.origin.z == MapBoardBuilder.chunkTiles * VoxelScale.tile)
        for chunk in map.chunks {
            #expect(chunk.volume.solidCount > 1000)
            #expect(chunk.volume.origin.z + chunk.volume.sizeZ <= layout.height * VoxelScale.tile)
        }
    }

    @Test func eachLevelHasItsFloorInPlace() {
        let map = MapBoardBuilder().build(layout, biome: biome)
        let t = VoxelScale.tile
        for entry in layout.entries {
            let x = entry.x * t + t / 2, z = entry.y * t + t / 2
            let chunk = map.chunks[z / (MapBoardBuilder.chunkTiles * t)]
            #expect(chunk.volume.top(x, z) == VoxelScale.floorY - 1, "floor of \(entry.level.id)")
        }
    }

    @Test func eachLevelKeepsItsMovingPiecesSeparately() throws {
        let map = MapBoardBuilder().build(layout, biome: biome)
        #expect(Set(map.levelPieces.keys) == ["a", "b"])
        let pieces = try #require(map.levelPieces["b"])
        #expect(pieces.boardOrigin == SIMD2(5 * VoxelScale.tile, 12 * VoxelScale.tile))
        #expect(pieces.pieces.contains { $0.role == .entranceGate })
        // Mechanisms aren't in the ground, only ambient props are chunk pieces.
        for chunk in map.chunks {
            #expect(chunk.pieces.allSatisfy {
                if case .ambient = $0.role {
                    true
                } else {
                    false
                }
            })
        }
    }

    @Test func isDeterministicAndRoundTrips() throws {
        let map = MapBoardBuilder().build(layout, biome: biome)
        #expect(MapBoardBuilder().build(layout, biome: biome) == map)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("map-\(ProcessInfo.processInfo.globallyUniqueString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try VoxelMapFile.write(map, to: folder)
        #expect(try VoxelMapFile.read(in: folder) == map)
        let header = try VoxelMapFile.readHeader(in: folder)
        #expect(header.isCurrent(for: layout, biome: biome))
    }

    @Test func theFingerprintFollowsTheLayout() {
        var moved = layout
        moved.entries[1].x = 4
        #expect(MapBoardBuilder.contentHash(moved, biome: biome) != MapBoardBuilder.contentHash(layout, biome: biome))
        var reseeded = layout
        reseeded.seed = 9
        #expect(MapBoardBuilder.contentHash(reseeded, biome: biome) != MapBoardBuilder.contentHash(layout, biome: biome))
        #expect(MapBoardBuilder.contentHash(layout, biome: biome) == MapBoardBuilder.contentHash(layout, biome: biome))
    }

    @Test func singleBoardsAreUnchangedByMapMode() {
        // The level builder still makes the same board as before maps existed
        // (spot check: deterministic and the same size).
        let board = VoxelBoardBuilder().build(level("solo"), biome: biome)
        #expect(VoxelBoardBuilder().build(level("solo"), biome: biome) == board)
        #expect(board.boardOrigin.x == VoxelFraming.margins(width: 3, height: 2).west)
    }
}
