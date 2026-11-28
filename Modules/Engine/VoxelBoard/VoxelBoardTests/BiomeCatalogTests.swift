//
//  BiomeCatalogTests.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import LevelModelTestHelpers
import Testing
@testable import VoxelBoard

/// A 6×6 board with a 2×2 group of blocked tiles in the north-east corner
/// (touching the boundary), a lone blocked tile at plan (2, 2), spikes and a
/// plate. (The corner group once crashed the Stone Labyrinth: its chasm
/// islands sink below y = 0 and `pow(negative, 1.6)` is NaN.)
private let level = Level.ascii([
    "+-+-+-+-+-+-+",
    "|       |.|.|",
    "+ + + + +-+-+",
    "|       |.|.|",
    "+ + +-+ +-+-+",
    "|   |.|     |",
    "+ + +-+ + + +",
    "|T S   P   E|",
    "+ + + + + + +",
    "|           |",
    "+ + + + + + +",
    "|          M|",
    "+-+-+-+-+-+-+",
], id: "biome-test", entranceSide: .west, exitSide: .east)

struct BiomeCatalogTests {
    @Test func theTestLevelHasBothKindsOfBlockedTiles() {
        let plan = BoardPlan(level: level)
        #expect(plan.isBlocked(0, 4) && plan.isBlocked(0, 5) && plan.isBlocked(1, 4) && plan.isBlocked(1, 5))
        #expect(!plan.isolated[0][4])
        #expect(plan.isBlocked(2, 2) && plan.isolated[2][2])
    }

    @Test func theCatalogHasTheRosterInOrder() {
        let ids = BiomeCatalog.all.map(\.id)
        #expect(ids == ["shore", "stone", "forest", "temple", "volcano", "frozen", "workshop", "marble", "underworld", "sky", "sanctum"])
        #expect(Set(ids).count == 11)
        #expect(BiomeCatalog.fallback.id == "stone")
    }

    @Test(arguments: BiomeCatalog.all.map(\.id))
    func buildsEveryBiome(id: String) throws {
        let biome = try #require(BiomeCatalog.biome(id: id))
        let board = VoxelBoardBuilder().build(level, biome: biome)
        #expect(board.biomeID == id)
        #expect(board.volume.solidCount > 20000)
        #expect(!board.lights.isEmpty)

        let again = VoxelBoardBuilder().build(level, biome: biome)
        #expect(again == board)

        let decoded = try VoxelBoardFile.decode(VoxelBoardFile.encode(board))
        #expect(decoded == board)

        let mesher = VoxelMesher(lighting: VoxelLighting(atmosphere: board.atmosphere, lights: board.lights), occluder: board.volume)
        #expect(mesher.mesh(board.volume).faceCount > 10000)
        for piece in board.pieces {
            #expect(piece.volume.solidCount > 0)
        }
    }

    @Test(arguments: [("shore", VoxelChannel.ripple), ("temple", .ripple), ("underworld", .ripple), ("volcano", .churn), ("sanctum", .churn)])
    func liquidsMove(id: String, channel: VoxelChannel) throws {
        let board = try VoxelBoardBuilder().build(level, biome: #require(BiomeCatalog.biome(id: id)))
        #expect(board.volume.cells.contains { $0 != 0 && VoxelVolume.channel(of: $0) == channel.rawValue })
    }

    @Test func foliageSways() throws {
        let board = try VoxelBoardBuilder().build(level, biome: #require(BiomeCatalog.biome(id: "forest")))
        #expect(board.volume.cells.contains { $0 != 0 && VoxelVolume.channel(of: $0) == VoxelChannel.sway.rawValue })
    }

    @Test func workshopGearsSpin() throws {
        let board = try VoxelBoardBuilder().build(level, biome: #require(BiomeCatalog.biome(id: "workshop")))
        let spins = board.effects.filter { $0.kind == "spin" }
        #expect(spins.count >= 5)
        for effect in spins {
            let index = try #require(effect.piece)
            #expect(board.pieces[index].role == .ambient(board.effects.firstIndex(of: effect) ?? -1))
        }
    }

    @Test func skyOrbsBob() throws {
        let board = try VoxelBoardBuilder().build(level, biome: #require(BiomeCatalog.biome(id: "sky")))
        #expect(board.effects.filter { $0.kind == "bob" }.count == 4)
    }
}
