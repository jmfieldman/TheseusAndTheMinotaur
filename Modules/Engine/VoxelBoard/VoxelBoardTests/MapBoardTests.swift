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

struct PathRouterTests {
    private let boards = [PathRouter.Rect(x0: 6, y0: 6, x1: 12, y1: 12), PathRouter.Rect(x0: 2, y0: 16, x1: 8, y1: 22)]

    private func route(dy: Int = 0) -> [SIMD2<Int>]? {
        let moved = boards.map { PathRouter.Rect(x0: $0.x0, y0: $0.y0 + dy, x1: $0.x1, y1: $0.y1 + dy) }
        return PathRouter.route(from: SIMD2(14, 24 + dy), out: 2, to: SIMD2(5, 3 + dy), into: 2, width: 20, seed: 3) { p in
            moved.contains { $0.contains(p) }
        }
    }

    @Test func routesAroundBoardsInTileSteps() throws {
        let line = try #require(route())
        #expect(line.first == SIMD2(14, 24))
        #expect(line.last == SIMD2(5, 3))
        for (a, b) in zip(line, line.dropFirst()) {
            #expect(abs(b.x - a.x) + abs(b.y - a.y) == 1, "\(a) to \(b) isn't one tile step")
        }
        for p in line {
            #expect(!boards.contains { $0.contains(p) }, "\(p) inside a board")
        }
    }

    @Test func prefersStraightRuns() throws {
        let line = try #require(route())
        var turns = 0
        for i in 1 ..< line.count - 1 where line[i] &- line[i - 1] != line[i + 1] &- line[i] {
            turns += 1
        }
        #expect(turns <= 5, "\(turns) turns")
    }

    @Test func shiftingByWholeTilesShiftsTheLine() throws {
        let line = try #require(route())
        let shifted = try #require(route(dy: 7))
        #expect(shifted == line.map { SIMD2($0.x, $0.y + 7) })
    }

    @Test func pathTilesJoinBothWays() {
        var tiles = PathTiles()
        tiles.add([SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1)])
        #expect(tiles[SIMD2(0, 0)] == 2)
        #expect(tiles[SIMD2(1, 0)] == 12)
        #expect(tiles[SIMD2(1, 1)] == 1)
    }
}

struct WaveCollapseTests {
    @Test func neighborsMatchAndPinsHold() {
        // Sockets 0/1 on every edge: 16 tiles; pin the middle cell to all 1s.
        var tiles: [WaveCollapse.Tile] = []
        for m in 0 ..< 16 {
            tiles.append(WaveCollapse.Tile(north: m & 1, east: m >> 1 & 1, south: m >> 2 & 1, west: m >> 3 & 1, weight: 1))
        }
        let wfc = WaveCollapse(tiles: tiles, columns: 7, rows: 5, border: 0)
        let pinned = 2 * 7 + 3
        let result = wfc.solve(seed: 9) { cell, t in cell != pinned || t == 15 }
        #expect(result[pinned] == 15)
        for cell in result.indices {
            let c = cell % 7, r = cell / 7
            if c + 1 < 7 {
                #expect(tiles[result[cell]].sockets[1] == tiles[result[cell + 1]].sockets[3])
            }
            if r + 1 < 5 {
                #expect(tiles[result[cell]].sockets[2] == tiles[result[cell + 7]].sockets[0])
            }
        }
    }
}

struct BlendTests {
    private let layout = MapLayout(
        id: "upper", width: 20, height: 30, entries: [],
        blend: MapLayout.Blend(biome: StoneLabyrinth(), below: MapLayout(id: "lower", width: 20, height: 12, entries: []), rows: 6),
    )

    @Test func rampsFromThisBiomeToTheOneBelow() {
        let rows = layout.blendRows
        #expect(rows == 21 ..< 30)
        for col in 0 ..< 20 {
            // The last row meets the zone below: always its biome.
            #expect(layout.blendOwns(col, 29))
            // Above the blend: always this biome.
            #expect(!layout.blendOwns(col, 20))
        }
        // More of the biome below further down.
        func share(_ row: Int) -> Int {
            (0 ..< 20).count { layout.blendOwns($0, row) }
        }
        #expect(share(22) < share(28))
        #expect(layout.isSeam(29))
    }

    @Test func noBlendNoBand() {
        let plain = MapLayout(id: "plain", width: 20, height: 30, entries: [])
        #expect(plain.blendRows.isEmpty)
        #expect(!(0 ..< 30).contains { plain.blendOwns(3, $0) })
    }
}
