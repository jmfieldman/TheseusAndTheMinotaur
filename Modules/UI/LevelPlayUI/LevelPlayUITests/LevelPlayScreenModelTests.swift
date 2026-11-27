//
//  LevelPlayScreenModelTests.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import GameInput
import GameRules
import Inject
import LevelLibraryManager
import LevelLibraryManagerTestHelpers
import LevelModel
import LevelModelTestHelpers
import LevelPlayUIImpl
import Testing

/// A 5×4 board (the smallest side is 4). Theseus enters at (0, 0); the
/// Minotaur starts at (4, 2); the exit is (4, 0).
/// Walking east lets the Minotaur come down column 2 onto Theseus.
private func openLevel() -> Level {
    var level = Level.ascii([
        "+-+-+-+-+-+",
        "|         |",
        "+ + + + + +",
        "|        M|",
        "+ + + + + +",
        "|         |",
        "+ + + + + +",
        "|T       E|",
        "+-+-+-+-+-+",
    ], id: "level-0001", entranceSide: .west, exitSide: .east)
    level.name = "Open"
    return level
}

/// Screen model tests drive the view model's tasks, as the view does, and
/// report finished cues the way the board would.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct LevelPlayScreenModelTests {
    let model: LevelPlayScreenModel

    init() {
        let library = MockLevelLibraryManager(levels: [openLevel()])
        InjectionManager.resetCurrentContainer()
        InjectionManager.register(LevelLibraryManager.self) { library }
        self.model = LevelPlayScreenModel(levelID: nil)
    }

    private var viewModel: LevelPlayViewModel {
        model.viewModel
    }

    /// Mirrored properties update a main-actor turn after the write.
    private func settle() async {
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(20))
    }

    private func finishCue() async throws {
        await settle()
        let cue = try #require(viewModel.cue.value)
        try await viewModel.cueFinishedTask.run(cue.token)
        await settle()
    }

    @Test func opensTheFirstLevelWithItsIntro() async throws {
        await settle()
        let cue = try #require(viewModel.cue.value)
        #expect(cue.stage.level.id == "level-0001")
        #expect(cue.choreography == Choreographer.intro(in: cue.stage))
        #expect(viewModel.hud.value.levelName == "Open")
        #expect(viewModel.hud.value.moveCount == 0)
        #expect(viewModel.loadError.value == nil, "\(viewModel.loadError.value ?? "")")
    }

    @Test func pressesDuringTheIntroAreBufferedAndFastForward() async throws {
        await settle()
        let intro = try #require(viewModel.cue.value)
        try await viewModel.actionTask.run(.move(.north))
        await settle()
        #expect(viewModel.playbackSpeed.value > 1)
        #expect(viewModel.cue.value?.token == intro.token)
        #expect(viewModel.hud.value.moveCount == 0)

        try await finishCue()
        #expect(viewModel.playbackSpeed.value == 1)
        #expect(viewModel.cue.value?.token != intro.token)
        #expect(viewModel.hud.value.moveCount == 1)
    }

    @Test func blockedMovesBumpWithoutCounting() async throws {
        try await finishCue()
        try await viewModel.actionTask.run(.move(.south))
        await settle()
        let cue = try #require(viewModel.cue.value)
        #expect(cue.choreography.minotaurStepCount == 0)
        #expect(cue.choreography.theseusMoveCount == 0)
        #expect(cue.choreography.duration == Choreographer.bumpDuration)
        #expect(viewModel.hud.value.moveCount == 0)
        #expect(viewModel.hud.value.canUndo == false)
    }

    @Test func undoPlaysTheTurnBackward() async throws {
        try await finishCue()
        try await viewModel.actionTask.run(.move(.north))
        try await finishCue()
        #expect(viewModel.hud.value.moveCount == 1)
        try await viewModel.actionTask.run(.undo)
        await settle()
        #expect(viewModel.cue.value?.choreography.isReversed == true)
        #expect(viewModel.hud.value.moveCount == 0)
    }

    @Test func deathIsRevealedAfterItsAnimation() async throws {
        try await finishCue()
        // East, east: the Minotaur comes down column 2 and catches him.
        try await viewModel.actionTask.run(.move(.east))
        try await finishCue()
        try await viewModel.actionTask.run(.move(.east))
        await settle()
        #expect(viewModel.cue.value?.choreography.fate == .captured)
        #expect(viewModel.hud.value.outcome == .playing)
        try await finishCue()
        #expect(viewModel.hud.value.outcome == .died("The Minotaur caught you."))

        // Undo from death works and clears the overlay.
        try await viewModel.actionTask.run(.undo)
        await settle()
        #expect(viewModel.hud.value.outcome == .playing)
    }

    @Test func noLevelsIsAnError() async {
        InjectionManager.resetCurrentContainer()
        let empty = MockLevelLibraryManager(levels: [])
        InjectionManager.register(LevelLibraryManager.self) { empty }
        let model = LevelPlayScreenModel(levelID: nil)
        await settle()
        #expect(model.viewModel.loadError.value == "No levels found.")
        #expect(model.viewModel.cue.value == nil)
    }
}
