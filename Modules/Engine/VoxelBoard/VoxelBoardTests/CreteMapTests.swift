//
//  CreteMapTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import Testing
@testable import VoxelBoard

@Suite(.timeLimit(.minutes(1)))
struct CreteMapTests {
    private let layout = CreteLayout(id: "test", width: 14, height: 26, sites: [
        .init(id: "shore", biome: ShipwreckShore(), x: 5, y: 7),
        .init(id: "stone", biome: StoneLabyrinth(), x: 9, y: 19),
    ])

    @Test func podiumsSitAtFloorHeightWhereTheSitesAre() throws {
        let map = CreteMapBuilder().build(layout)
        #expect(map.levels.map(\.id) == ["shore", "stone"])
        #expect(map.levels[0] == MapLevel(id: "shore", x: 4, y: 6, width: 2, height: 2))
        let t = VoxelScale.tile
        for site in layout.sites {
            let x = site.x * t, z = site.y * t
            let chunk = try #require(map.chunks.first { $0.volume.contains(x, VoxelScale.floorY - 1, z) })
            #expect(chunk.volume.top(x, z) == VoxelScale.floorY - 1, "podium of \(site.id)")
        }
    }

    @Test func theSeaSurroundsTheIsland() throws {
        let map = CreteMapBuilder().build(layout)
        // The far corner is open water (rippling).
        let corner = try #require(map.chunks.last)
        let x = 1, z = layout.height * VoxelScale.tile - 2
        let top = corner.volume.top(x, z)
        #expect(top == VoxelScale.floorY - 8)
        #expect(VoxelVolume.channel(of: corner.volume.cell(x, top, z)) == VoxelChannel.ripple.rawValue)
    }

    @Test func isDeterministicAndKnowsWhenItIsCurrent() throws {
        let map = CreteMapBuilder().build(layout)
        #expect(CreteMapBuilder().build(layout) == map)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("crete-\(ProcessInfo.processInfo.globallyUniqueString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try VoxelMapFile.write(map, to: folder)
        #expect(try VoxelMapFile.readHeader(in: folder).isCurrent(for: layout))
        var moved = layout
        moved.sites[1].x = 8
        #expect(try !VoxelMapFile.readHeader(in: folder).isCurrent(for: moved))
    }
}
