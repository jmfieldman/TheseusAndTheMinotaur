//
//  OverworldModelTests.swift
//  Copyright © 2026 Theseus.
//

import Campaign
import CampaignManagerImpl
import Foundation
@testable import OverworldUIImpl
import SaveStoreManagerImpl
import Testing

/// The repo's `Campaigns/` folder.
private let campaignsDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("Campaigns")

@MainActor
struct OverworldModelTests {
    private let campaigns: CampaignManagerImpl

    init() {
        let unique = ProcessInfo.processInfo.globallyUniqueString
        let defaults = UserDefaults(suiteName: "overworld-\(unique)") ?? .standard
        let store = SaveStoreManagerImpl(
            cloud: InMemoryKeyValueStore(),
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("overworld-\(unique)"),
            defaults: defaults,
            cloudAccount: { true },
        )
        self.campaigns = CampaignManagerImpl(directory: campaignsDirectory, store: store, defaults: defaults, allowsSelection: true)
        campaigns.open(slot: 1)
    }

    @Test func aNewGameShowsTheFirstLevelNextAndTheRestLocked() {
        let badges = BiomeMapScreenModel.badges(campaigns: campaigns, biomeID: "shore")
        #expect(badges.map(\.id) == ["shore-01", "shore-02", "shore-03"])
        #expect(badges.map(\.state) == [.open, .locked, .locked])
        #expect(badges.map(\.isNext) == [true, false, false])
    }

    @Test func solvingMovesTheMarkers() throws {
        let optimal = try #require(campaigns.campaign.value?.level("shore-01")?.optimalMoves)
        campaigns.recordSolve(level: "shore-01", moves: optimal)
        let badges = BiomeMapScreenModel.badges(campaigns: campaigns, biomeID: "shore")
        #expect(badges.map(\.state) == [.gold, .open, .locked])
        #expect(badges.map(\.isNext) == [false, true, false])
    }

    @Test func creteShowsWhichBiomesAreOpen() {
        let cards = CreteMapScreenModel.cards(campaigns)
        #expect(cards.map(\.id) == ["shore", "stone", "forest"])
        #expect(cards.map(\.isOpen) == [true, false, false])
        #expect(cards.map(\.wreathsNeeded) == [0, 1, 2])
        #expect(cards.map(\.x) == [4, 8, 4])
    }

    @Test func theSavedTestMapsAreCurrent() throws {
        let campaign = try #require(campaigns.campaign.value)
        for biome in campaign.biomes {
            #expect(CampaignMapsHelper.isCurrent(campaign, biome), "run bin/theseus-level maps Campaigns/test")
        }
        #expect(CampaignMaps.currentCreteHeader(campaign) != nil, "run bin/theseus-level maps Campaigns/test")
    }
}

enum CampaignMapsHelper {
    static func isCurrent(_ campaign: Campaign, _ biome: CampaignBiome) -> Bool {
        CampaignMaps.currentHeader(campaign, biome: biome) != nil
    }
}
