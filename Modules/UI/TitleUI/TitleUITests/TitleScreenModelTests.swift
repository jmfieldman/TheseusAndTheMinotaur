//
//  TitleScreenModelTests.swift
//  Copyright © 2026 Theseus.
//

import CampaignManagerImpl
import Foundation
import SaveStoreManagerImpl
import SettingsManagerImpl
import Testing
import TitleUIImpl

/// The repo's `Campaigns/` folder.
private let campaignsDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("Campaigns")

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TitleScreenModelTests {
    private final class Played {
        var levels: [String] = []
    }

    private let played = Played()
    private let campaigns: CampaignManagerImpl
    private let model: TitleScreenModel

    init() {
        let unique = ProcessInfo.processInfo.globallyUniqueString
        let defaults = UserDefaults(suiteName: "title-\(unique)") ?? .standard
        let store = SaveStoreManagerImpl(
            cloud: InMemoryKeyValueStore(),
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("title-\(unique)"),
            defaults: defaults,
            cloudAccount: { false },
        )
        self.campaigns = CampaignManagerImpl(directory: campaignsDirectory, store: store, defaults: defaults, allowsSelection: true)
        let played = played
        self.model = TitleScreenModel(campaigns: campaigns, settings: SettingsManagerImpl(defaults: defaults)) { played.levels.append($0) }
    }

    private func settle() async {
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func continueWithoutALastSlotOpensThePicker() async throws {
        let viewModel = model.viewModel
        #expect(!viewModel.isCloudAvailable)
        #expect(viewModel.title.value == "Test Campaign")
        try await viewModel.continueTask.run(())
        await settle()
        #expect(viewModel.slotsPresented.value)
        #expect(played.levels.isEmpty)
    }

    @Test func anEmptySlotStartsANewGameAndContinueResumesIt() async throws {
        let viewModel = model.viewModel
        try await viewModel.newGameTask.run(())
        try await viewModel.openSlotTask.run(1)
        await settle()
        #expect(played.levels == ["shore-01"])
        #expect(!viewModel.slotsPresented.value)
        #expect(viewModel.slots.value[0] != nil)

        try await viewModel.continueTask.run(())
        #expect(played.levels == ["shore-01", "shore-01"])
    }

    @Test func deletingASlotEmptiesIt() async throws {
        let viewModel = model.viewModel
        try await viewModel.openSlotTask.run(2)
        try await viewModel.deleteSlotTask.run(2)
        await settle()
        #expect(viewModel.slots.value[1] == nil)
    }
}
