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
        let badges = ClimbScreenModel.badges(campaigns: campaigns)
        #expect(badges.prefix(3).map(\.id) == ["shore-01", "shore-02", "shore-03"])
        #expect(badges.map(\.state) == [.open] + Array(repeating: .locked, count: badges.count - 1))
        #expect(badges.map(\.isNext) == [true] + Array(repeating: false, count: badges.count - 1))
        // Up the climb: each level sits higher (a smaller row) than the one before.
        let zones = ClimbScreenModel.zoneLabels(campaigns: campaigns)
        #expect(zones.map(\.id) == ["shore", "stone", "forest"])
        #expect(zip(zones, zones.dropFirst()).allSatisfy { $0.row > $1.row })
    }

    @Test func solvingMovesTheMarkers() throws {
        let optimal = try #require(campaigns.campaign.value?.level("shore-01")?.optimalMoves)
        campaigns.recordSolve(level: "shore-01", moves: optimal)
        let badges = ClimbScreenModel.badges(campaigns: campaigns)
        #expect(badges.prefix(3).map(\.state) == [.gold, .open, .locked])
        #expect(badges.prefix(3).map(\.isNext) == [false, true, false])
    }

    @Test func theSavedTestMapsAreCurrent() throws {
        let campaign = try #require(campaigns.campaign.value)
        for (zone, header) in zip(campaign.zones, CampaignMaps.currentHeaders(campaign)) {
            #expect(header != nil, "\(zone.id): run bin/theseus-level maps Campaigns/test")
        }
    }
}
