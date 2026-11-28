//
//  CampaignTests.swift
//  Copyright © 2026 Theseus.
//

@testable import Campaign
import Foundation
import GameRules
import LevelModel
import LevelModelTestHelpers
import SaveSlots
import Testing
import VoxelBoard

/// A 3×2 level: Theseus west, exit east, the Minotaur walled in a corner.
private func level(_ id: String, optimal: Int? = 3) -> Level {
    var level = Level.ascii([
        "+-+-+-+",
        "|T   E|",
        "+ + +-+",
        "|   |M|",
        "+-+-+-+",
    ], id: id, entranceSide: .west, exitSide: .east)
    if let optimal {
        level.solverSummary = SolverSummary(turnsToExit: optimal - 1, interest: 0, minotaurActiveTurns: 0, minotaurBlockedSteps: 0, waits: 0)
    }
    return level
}

private func biome(_ id: String, levels count: Int, window: Int = 2, wreath: Double = 0.5, requires: BiomeGate = BiomeGate()) -> CampaignBiome {
    let levels = (1 ... max(count, 1)).prefix(count).map { CampaignLevel(level: level("\(id)-\($0)"), position: MapPoint(x: Double($0 * 4), y: 0)) }
    return CampaignBiome(id: id, name: id.capitalized, style: "stone", position: MapPoint(x: 0, y: 0), requires: requires, window: window, wreathShare: wreath, levels: levels)
}

/// Shore (tutorial, linear, 2 levels) → stone (4 levels, needs 1 wreath) →
/// forest (2 levels, needs 3 wreaths, 1 gold).
private let campaign = Campaign(slug: "test", title: "Test", start: "shore", biomes: [
    biome("shore", levels: 2, window: 0, wreath: 1),
    biome("stone", levels: 4, requires: BiomeGate(wreaths: 1)),
    biome("forest", levels: 2, requires: BiomeGate(wreaths: 3, gold: 1)),
])

private func slot(_ solves: [String: Int]) -> SaveSlot {
    var slot = SaveSlot(campaign: "test", date: Date(timeIntervalSince1970: 0))
    for (id, moves) in solves {
        slot.recordSolve(id, moves: moves)
    }
    return slot
}

struct CampaignProgressTests {
    @Test func aNewGameStartsOnTheFirstTutorialLevel() {
        #expect(campaign.newGameLocation == SlotLocation(tier: .level, biome: "shore", level: "shore-1"))
        let progress = CampaignProgress(campaign: campaign, slot: slot([:]))
        #expect(progress.isOpen(biome: "shore"))
        #expect(!progress.isOpen(biome: "stone"))
        #expect(progress.isOpen(level: "shore-1"))
        #expect(!progress.isOpen(level: "shore-2"))
        #expect(!progress.isOpen(level: "stone-1"))
    }

    @Test func starsAreWhiteForASolveAndGoldForOptimal() {
        let progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 5]))
        #expect(progress.stars("shore-1") == .gold)
        #expect(progress.stars("shore-2") == .white)
        #expect(progress.stars("stone-1") == LevelStars.unearned)
        #expect(progress.starCount(in: campaign.biomes[0]) == 3)
    }

    @Test func theWindowOpensLevelsPastTheSolvedCount() {
        var progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 5]))
        #expect(progress.isOpen(biome: "stone"))
        #expect((1 ... 4).map { progress.isOpen(level: "stone-\($0)") } == [true, true, true, false])

        progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-3": 9]))
        #expect((1 ... 4).map { progress.isOpen(level: "stone-\($0)") } == [true, true, true, true])
    }

    @Test func wreathsAndGates() {
        // Shore: both solved, both gold → white and gold wreaths (2).
        // Stone: 2 of 4 solved (share 0.5) → white (1). Total 3, gold 1.
        let progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-1": 3, "stone-2": 7]))
        #expect(progress.wreaths(of: campaign.biomes[0]) == BiomeWreaths(white: true, gold: true))
        #expect(progress.wreaths(of: campaign.biomes[1]) == BiomeWreaths(white: true, gold: false))
        #expect(progress.wreathCount == 3)
        #expect(progress.goldWreathCount == 1)
        #expect(progress.isOpen(biome: "forest"))

        let short = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 4, "stone-1": 3, "stone-2": 7]))
        #expect(short.wreathCount == 2)
        #expect(!short.isOpen(biome: "forest"))
    }

    @Test func theNextLevelIsTheNextOpenUnsolvedOne() {
        let progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-2": 4]))
        #expect(progress.nextLevel(after: "stone-2") == "stone-3")
        let wrapped = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-1": 4, "stone-3": 4, "stone-4": 4]))
        #expect(wrapped.nextLevel(after: "stone-4") == "stone-2")
        let done = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3]))
        #expect(done.nextLevel(after: "shore-2") == nil)
    }
}

struct CampaignValidationTests {
    @Test func theTestCampaignIsValid() {
        #expect(campaign.validate().isEmpty)
    }

    @Test func findsStructuralProblems() {
        var overlapping = biome("stone", levels: 2, requires: BiomeGate(wreaths: 9))
        overlapping = CampaignBiome(id: "stone", name: "Stone", style: "stone", position: MapPoint(x: 0, y: 0), requires: overlapping.requires, window: -1, wreathShare: 0, levels: [
            CampaignLevel(level: level("a"), position: MapPoint(x: 0, y: 0)),
            CampaignLevel(level: level("b", optimal: nil), position: MapPoint(x: 2, y: 1)),
            CampaignLevel(level: level("a"), position: MapPoint(x: 10, y: 0)),
        ])
        let broken = Campaign(slug: "broken", title: "Broken", start: "shore", biomes: [biome("shore", levels: 1), overlapping, biome("empty", levels: 0)])
        let issues = Set(broken.validate())
        #expect(issues.contains(.duplicateLevel("a")))
        #expect(issues.contains(.unsolvedLevel("b")))
        #expect(issues.contains(.overlappingLevels(biome: "stone", "a", "b")))
        #expect(issues.contains(.badWindow(biome: "stone", window: -1)))
        #expect(issues.contains(.badWreathShare(biome: "stone", share: 0)))
        #expect(issues.contains(.emptyBiome("empty")))
        #expect(issues.contains(.unreachableBiome("stone")))
        #expect(!issues.contains(.unreachableBiome("empty")))

        let noStart = Campaign(slug: "x", title: "X", start: "nowhere", biomes: [biome("shore", levels: 1)])
        #expect(noStart.validate() == [.unknownStart("nowhere")])
    }
}

struct CampaignLoadingTests {
    @Test func loadsAFolderAndReportsMissingFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("campaign-\(ProcessInfo.processInfo.globallyUniqueString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("demo")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("shore"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("_scratch"), withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        try encoder.encode(CampaignManifest(title: "Demo", start: "shore", biomes: [
            .init(folder: "shore", position: MapPoint(x: 1, y: 2)),
            .init(folder: "stone", position: MapPoint(x: 5, y: 2), requires: BiomeGate(wreaths: 1)),
        ]))
        .write(to: folder.appendingPathComponent(Campaign.manifestName))
        try Data(#"{"name": "Shore", "style": "shore", "levels": [{"id": "s1", "position": {"x": 0, "y": 0}}, {"id": "s2", "position": {"x": 4, "y": 0}}]}"#.utf8)
            .write(to: folder.appendingPathComponent("shore/biome.json"))
        try LevelCoding.encode(level("s1")).write(to: folder.appendingPathComponent("shore/s1.json"))

        #expect(Campaign.slugs(in: root) == ["demo"])

        let loaded = try Campaign.load(from: folder)
        #expect(loaded.slug == "demo")
        #expect(loaded.title == "Demo")
        #expect(loaded.biomes.map(\.id) == ["shore"])
        #expect(loaded.biomes[0].window == BiomeManifest.defaultWindow)
        #expect(loaded.biomes[0].levels.map(\.id) == ["s1"])
        #expect(loaded.loadIssues.contains(.unreadable(path: "shore/s2.json", reason: "missing")))
        #expect(loaded.loadIssues.contains(.unreadable(path: "stone/biome.json", reason: "missing")))

        #expect(throws: CampaignError.self) {
            try Campaign.load(from: root.appendingPathComponent("_scratch"))
        }
    }
}

struct SessionHistoryTests {
    @Test func replayRestoresTheExactSessionWithRedo() {
        let compiled = CompiledLevel(level("h"))
        var session = GameSession(level: compiled)
        for action in [Action.east, .wait, .south, .east] {
            session.perform(action)
        }
        session.undo()
        let (history, cursor) = SessionHistory.encode(session)
        #expect(cursor == session.cursor)
        #expect(history.count == session.records.count)

        let restored = SessionHistory.replay(compiled, history: history, cursor: cursor)
        #expect(restored == session)
        #expect(restored.canRedo == session.canRedo)
    }

    @Test func aStaleHistoryStopsAtTheFirstBadTurn() {
        let compiled = CompiledLevel(level("h"))
        let restored = SessionHistory.replay(compiled, history: "Ex??", cursor: 9)
        #expect(restored.records.count <= 1)
        #expect(restored.cursor == restored.records.count)
    }
}

struct CampaignMapLayoutTests {
    @Test func readsTheMapBlock() {
        let base = biome("stone", levels: 2)
        let levels = base.levels.enumerated().map { CampaignLevel(level: $1.level, position: MapPoint(x: 1, y: Double($0 * 8))) }
        let mapped = CampaignBiome(id: "stone", name: "Stone", style: "stone", position: base.position, map: ["width": 12, "seed": 4, "paths": [[[1, 2], [3, 4]]]], levels: levels)
        let layout = mapped.mapLayout
        #expect(layout.id == "stone")
        #expect(layout.width == 12)
        #expect(layout.height == 8 + 2 + MapLayout.bottomRoom)
        #expect(layout.seed == 4)
        #expect(layout.paths == [[SIMD2(1, 2), SIMD2(3, 4)]])
        #expect(layout.entries.map(\.y) == [0, 8])
        #expect(mapped.voxelBiome.id == "stone")
    }
}
