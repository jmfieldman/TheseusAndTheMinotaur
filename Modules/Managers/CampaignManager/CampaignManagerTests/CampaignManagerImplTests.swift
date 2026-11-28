//
//  CampaignManagerImplTests.swift
//  Copyright © 2026 Theseus.
//

import Campaign
import CampaignManager
@testable import CampaignManagerImpl
import Foundation
import SaveSlots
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

private final class Clock: @unchecked Sendable {
    var time = Date(timeIntervalSince1970: 1_800_000_000)
}

@MainActor
struct CampaignManagerImplTests {
    private let clock = Clock()
    private let cloud = InMemoryKeyValueStore()
    private let saves = FileManager.default.temporaryDirectory.appendingPathComponent("campaign-saves-\(ProcessInfo.processInfo.globallyUniqueString)")
    private let defaults = UserDefaults(suiteName: "campaign-\(ProcessInfo.processInfo.globallyUniqueString)") ?? .standard

    private func manager(allowsSelection: Bool = true) -> CampaignManagerImpl {
        let store = SaveStoreManagerImpl(cloud: cloud, directory: saves, defaults: defaults, now: { [clock] in clock.time }, cloudAccount: { true })
        return CampaignManagerImpl(directory: campaignsDirectory, store: store, defaults: defaults, now: { [clock] in clock.time }, allowsSelection: allowsSelection)
    }

    @Test func everyBundledCampaignIsValid() throws {
        let slugs = Campaign.slugs(in: campaignsDirectory)
        #expect(slugs.contains("test"))
        for slug in slugs {
            let campaign = try Campaign.load(from: campaignsDirectory.appendingPathComponent(slug))
            #expect(campaign.validate().isEmpty, "\(slug): \(campaign.validate().map(\.message))")
        }
    }

    @Test func aNewGameStartsInTheTutorial() throws {
        let manager = manager()
        #expect(manager.campaign.value?.slug == "test")
        #expect(manager.summaries.value == [nil, nil, nil])
        #expect(manager.lastSlot == nil)

        let location = manager.open(slot: 2)
        #expect(location == SlotLocation(tier: .level, biome: "shore", level: "shore-01"))
        #expect(manager.level(for: location) == "shore-01")
        #expect(manager.activeSlot.value == 2)
        #expect(manager.lastSlot == 2)
        let summary = try #require(manager.summaries.value[1])
        #expect(summary.biomeName == "Shipwreck Shore")
        #expect(summary.solved == 0 && summary.total == 10)
    }

    @Test func progressAndLocationPersist() throws {
        let first = manager()
        first.open(slot: 1)
        first.recordSolve(level: "shore-01", moves: 999)
        let optimal = try #require(first.campaign.value?.level("shore-02")?.optimalMoves)
        first.recordSolve(level: "shore-02", moves: optimal)
        first.updateLocation(SlotLocation(tier: .level, biome: "shore", level: "shore-03", history: "EN", cursor: 1))
        #expect(first.progress.value?.stars("shore-01") == .white)
        #expect(first.progress.value?.stars("shore-02") == .gold)
        #expect(first.progress.value?.isOpen(level: "shore-03") == true)

        let again = manager()
        #expect(again.lastSlot == 1)
        let location = again.open(slot: 1)
        #expect(location.level == "shore-03" && location.history == "EN" && location.cursor == 1)
        #expect(again.summaries.value[0]?.solved == 2)
        #expect(again.summaries.value[0]?.goldStars == 1)
    }

    @Test func deletingEmptiesTheSlot() {
        let manager = manager()
        manager.open(slot: 3)
        manager.delete(slot: 3)
        #expect(manager.summaries.value[2] == nil)
        #expect(manager.activeSlot.value == nil)
        #expect(manager.lastSlot == nil)
        #expect(manager.open(slot: 3).level == "shore-01")
    }

    @Test func resumesOnLaunchWithin48Hours() {
        let manager = manager()
        #expect(!manager.shouldResumeOnLaunch)
        manager.open(slot: 1)
        manager.endSession()
        clock.time += 47 * 3600
        #expect(manager.shouldResumeOnLaunch)
        clock.time += 2 * 3600
        #expect(!manager.shouldResumeOnLaunch)
    }

    @Test func levelFoldersAndCampaignSelection() {
        let manager = manager(allowsSelection: false)
        #expect(manager.folder(ofLevel: "stone-02") == campaignsDirectory.appendingPathComponent("test/stone"))
        #expect(manager.folder(ofLevel: "nope") == nil)
        manager.select(slug: "missing")
        #expect(manager.campaign.value?.slug == "test")
    }
}
