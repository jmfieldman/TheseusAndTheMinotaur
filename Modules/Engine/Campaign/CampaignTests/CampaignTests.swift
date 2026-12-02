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

/// A zone of `count` levels stacked upward (the first is the lowest).
private func zone(_ id: String, levels count: Int, window: Int? = nil) -> CampaignZone {
    let levels = (0 ..< count).map { i in
        CampaignLevel(level: level("\(id)-\(i + 1)"), position: MapPoint(x: Double(i % 2 * 6), y: Double((count - 1 - i) * 4)))
    }
    return CampaignZone(id: id, name: id.capitalized, style: "stone", window: window, levels: levels)
}

/// Shore (tutorial, in order, 2 levels) → stone (4 levels) → forest (2),
/// with a window of 2.
private let campaign = Campaign(slug: "test", title: "Test", zones: [
    zone("shore", levels: 2, window: 0),
    zone("stone", levels: 4),
    zone("forest", levels: 2),
], window: 2)

private func slot(_ solves: [String: Int]) -> SaveSlot {
    var slot = SaveSlot(campaign: "test", date: Date(timeIntervalSince1970: 0))
    for (id, moves) in solves {
        slot.recordSolve(id, moves: moves)
    }
    return slot
}

struct CampaignProgressTests {
    @Test func aNewGameStartsOnTheFirstTutorialLevel() {
        #expect(campaign.newGameLocation == SlotLocation(tier: .level, zone: "shore", level: "shore-1"))
        let progress = CampaignProgress(campaign: campaign, slot: slot([:]))
        #expect(progress.isOpen(level: "shore-1"))
        #expect(!progress.isOpen(level: "shore-2"))
        #expect(!progress.isOpen(level: "stone-1"))
        #expect(progress.currentLevel == "shore-1")
    }

    @Test func starsAreWhiteForASolveAndGoldForOptimal() {
        let progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 5]))
        #expect(progress.stars("shore-1") == .gold)
        #expect(progress.stars("shore-2") == .white)
        #expect(progress.stars("stone-1") == LevelStars.unearned)
        #expect(progress.starCount(in: campaign.zones[0]) == 3)
        #expect(progress.solvedCount(in: campaign.zones[0]) == 2)
    }

    @Test func oneWindowRunsOverTheWholeClimb() {
        // Order: shore-1 0, shore-2 1, stone-1 2 … stone-4 5, forest-1 6.
        var progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 5]))
        #expect((1 ... 4).map { progress.isOpen(level: "stone-\($0)") } == [true, true, true, false])

        // A solve far ahead widens the window for everything below it.
        progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-3": 9]))
        #expect((1 ... 4).map { progress.isOpen(level: "stone-\($0)") } == [true, true, true, true])
        #expect(progress.isOpen(level: "forest-1") == false)
    }

    @Test func theTutorialGatesEverythingAbove() {
        // shore-2 unsolved: nothing above the shore opens, whatever is solved.
        let progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "stone-1": 3]))
        #expect(progress.isOpen(level: "shore-2"))
        #expect(progress.isOpen(level: "stone-1"))
        #expect(!progress.isOpen(level: "stone-2"))
    }

    @Test func theNextLevelIsTheNextOpenUnsolvedOneAbove() {
        let progress = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-2": 4]))
        #expect(progress.nextLevel(after: "stone-2") == "stone-3")
        let wrapped = CampaignProgress(campaign: campaign, slot: slot(["shore-1": 3, "shore-2": 3, "stone-1": 4, "stone-3": 4, "stone-4": 4]))
        #expect(wrapped.nextLevel(after: "stone-4") == "forest-1")
        #expect(wrapped.nextLevel(after: "forest-1") == "forest-2")
        #expect(wrapped.nextLevel(after: "forest-2") == "stone-2")
        let all = Dictionary(uniqueKeysWithValues: campaign.orderedLevels.map { ($0.id, 3) })
        #expect(CampaignProgress(campaign: campaign, slot: slot(all)).nextLevel(after: "forest-2") == nil)
    }
}

struct CampaignValidationTests {
    @Test func theTestCampaignIsValid() {
        #expect(campaign.validate().isEmpty)
    }

    @Test func findsStructuralProblems() {
        let overlapping = CampaignZone(id: "stone", name: "Stone", style: "stone", window: -1, levels: [
            CampaignLevel(level: level("a"), position: MapPoint(x: 0, y: 0)),
            CampaignLevel(level: level("b", optimal: nil), position: MapPoint(x: 2, y: 1)),
            CampaignLevel(level: level("a"), position: MapPoint(x: 10, y: 0)),
            CampaignLevel(level: level("c"), position: MapPoint(x: 18, y: 8)),
        ])
        let broken = Campaign(slug: "broken", title: "Broken", zones: [zone("shore", levels: 1), overlapping, zone("empty", levels: 0), zone("shore", levels: 0)])
        let issues = Set(broken.validate())
        #expect(issues.contains(.duplicateLevel("a")))
        #expect(issues.contains(.unsolvedLevel("b")))
        #expect(issues.contains(.overlappingLevels(zone: "stone", "a", "b")))
        #expect(issues.contains(.badWindow(zone: "stone", window: -1)))
        #expect(issues.contains(.levelOutsideWidth(zone: "stone", level: "c")))
        #expect(issues.contains(.emptyZone("empty")))
        #expect(issues.contains(.duplicateZone("shore")))

        #expect(Campaign(slug: "x", title: "X", zones: []).validate() == [.noZones])
    }
}

struct CampaignLoadingTests {
    @Test func loadsAFolderAndReportsMissingFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("campaign-\(ProcessInfo.processInfo.globallyUniqueString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("demo")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("shore"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("_scratch"), withIntermediateDirectories: true)

        try Data(#"{"title": "Demo", "zones": ["shore", "stone"], "window": 4}"#.utf8)
            .write(to: folder.appendingPathComponent(Campaign.manifestName))
        try Data(#"{"name": "Shore", "style": "shore", "window": 0, "levels": [{"id": "s1", "position": {"x": 0, "y": 4}}, {"id": "s2", "position": {"x": 4, "y": 0}}]}"#.utf8)
            .write(to: folder.appendingPathComponent("shore/zone.json"))
        try LevelCoding.encode(level("s1")).write(to: folder.appendingPathComponent("shore/s1.json"))

        #expect(Campaign.slugs(in: root) == ["demo"])

        let loaded = try Campaign.load(from: folder)
        #expect(loaded.slug == "demo")
        #expect(loaded.title == "Demo")
        #expect(loaded.width == CampaignManifest.defaultWidth)
        #expect(loaded.window == 4)
        #expect(loaded.zones.map(\.id) == ["shore"])
        #expect(loaded.zones[0].window == 0)
        #expect(loaded.zones[0].levels.map(\.id) == ["s1"])
        #expect(loaded.zones[0].levels[0].position == MapPoint(x: 0, y: 4))
        #expect(loaded.loadIssues.contains(.unreadable(path: "shore/s2.json", reason: "missing")))
        #expect(loaded.loadIssues.contains(.unreadable(path: "stone/zone.json", reason: "missing")))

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

struct ClimbLayoutTests {
    @Test func zonesStackIntoSegmentsWithNoGaps() {
        let (segments, height) = campaign.climb
        #expect(segments.map(\.id) == ["shore", "stone", "forest"])
        #expect(segments.map(\.height).reduce(0, +) == height)
        // Bottom zone at the bottom; each segment ends where the one below starts.
        #expect(segments[0].top + segments[0].height == height)
        for (lower, upper) in zip(segments, segments.dropFirst()) {
            #expect(upper.top + upper.height == lower.top)
            #expect(upper.layout.blend?.rows == ClimbLayout.band)
            #expect(lower.layout.cropTop == ClimbLayout.band)
            // The upper frame's bottom band is the lower frame's cropped top.
            #expect(upper.layout.height - upper.layout.cropTop == upper.height)
        }
        #expect(segments.last?.layout.cropTop == 0)
        #expect(segments[0].layout.blend == nil)
        #expect(segments[0].layout.entries.first?.level.id == "shore-1")
        #expect(segments.allSatisfy { $0.layout.width == campaign.width })
    }

    @Test func levelsKeepTheirZonePositions() {
        let (segments, _) = campaign.climb
        let stone = segments[1]
        // The first stone level is the lowest (zone-local y 12).
        #expect(stone.layout.entries.map(\.y) == [12, 8, 4, 0].map { $0 + stone.layout.cropTop + ClimbLayout.zonePad })
        #expect(stone.levelOffset == stone.top + ClimbLayout.zonePad)
        #expect(campaign.zones[1].voxelBiome.id == "stone")
    }
}
