//
//  LevelWorkspaceScreenModelTests.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import GameRules
import Inject
import LevelEditorUIImpl
import LevelGenerationManager
import LevelGenerationManagerTestHelpers
import LevelGenerator
import LevelLibraryManager
import LevelLibraryManagerTestHelpers
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// Screen model tests drive the view model's tasks, exactly as the view does,
/// and read its properties after they settle.
/// A hang (deadlock or infinite loop) fails after a minute instead of stalling the run.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct LevelWorkspaceScreenModelTests {
    let library: MockLevelLibraryManager
    let generator: MockLevelGenerationManager
    let model: LevelWorkspaceScreenModel

    init() {
        var saved = Level.random(width: 6, height: 6, density: 0.25, seed: 9)
        saved.id = "level-0001"
        saved.name = "First"
        let library = MockLevelLibraryManager(levels: [saved])
        let generator = MockLevelGenerationManager()
        InjectionManager.resetCurrentContainer()
        InjectionManager.register(LevelLibraryManager.self) { library }
        InjectionManager.register(LevelGenerationManager.self) { generator }
        self.library = library
        self.generator = generator
        self.model = LevelWorkspaceScreenModel()
    }

    private var viewModel: LevelWorkspaceViewModel {
        model.viewModel
    }

    /// Mirrored properties update a main-actor turn after the write.
    private func settle() async {
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func opensTheFirstSavedLevel() async {
        await settle()
        #expect(viewModel.draft.value.id == "level-0001")
        #expect(viewModel.selectedID.value == "level-0001")
        #expect(viewModel.isDirty.value == false)
        #expect(viewModel.isSavedInLibrary.value)
        #expect(viewModel.play.value.session != nil)
    }

    @Test func editingMarksDirtyAndSavingPersists() async throws {
        let hit = BoardHit.edge(tile: Tile(x: 2, y: 2), side: .north, isBoundary: false)
        let hadWall = viewModel.draft.value.edges.hasWall(at: Tile(x: 2, y: 2), side: .north)
        try await viewModel.tapTask.run(hit)
        await settle()
        #expect(viewModel.isDirty.value)
        #expect(viewModel.draft.value.edges.hasWall(at: Tile(x: 2, y: 2), side: .north) != hadWall)
        try await viewModel.saveTask.run()
        await settle()
        #expect(library.savedIDs == ["level-0001"])
        #expect(viewModel.isDirty.value == false)
        let stored = try library.load(id: "level-0001")
        #expect(stored.edges == viewModel.draft.value.edges)
        // The saved file carries a fresh solver summary when solvable.
        #expect(stored.solverSummary == viewModel.analysis.value.summary)
    }

    @Test func revertRestoresTheSavedLevel() async throws {
        let original = viewModel.draft.value
        try await viewModel.renameTask.run("Changed")
        await settle()
        #expect(viewModel.isDirty.value)
        try await viewModel.revertTask.run()
        await settle()
        #expect(viewModel.draft.value == original)
        #expect(viewModel.isDirty.value == false)
    }

    @Test func newLevelIsUnsavedAndValid() async throws {
        try await viewModel.newLevelTask.run()
        await settle()
        #expect(viewModel.isSavedInLibrary.value == false)
        #expect(viewModel.draft.value.isValid)
        #expect(viewModel.draft.value.id != "level-0001")
        try await viewModel.saveTask.run()
        await settle()
        #expect(library.levels.value.count == 2)
    }

    @Test func playingNeverChangesTheDesign() async throws {
        let design = viewModel.draft.value
        for action in [Action.north, .east, .wait, .south] {
            try await viewModel.playTask.run(action)
        }
        await settle()
        #expect(viewModel.draft.value == design)
        #expect(viewModel.isDirty.value == false)
        let turns = viewModel.play.value.session?.turnsTaken ?? 0
        try await viewModel.undoTask.run()
        await settle()
        if turns > 0 {
            #expect(viewModel.play.value.session?.turnsTaken == turns - 1)
            #expect(viewModel.play.value.motion != nil)
        }
        try await viewModel.restartTask.run()
        await settle()
        #expect(viewModel.play.value.session?.turnsTaken == 0)
    }

    @Test func hintMatchesTheSolver() async throws {
        try await viewModel.toggleHintTask.run(true)
        await settle()
        let level = CompiledLevel(viewModel.draft.value)
        let expected = LevelSolver.solve(level, weights: viewModel.configuration.value.weights).bestAction(from: level.initialState)
        #expect(viewModel.play.value.hint == expected)
    }

    @Test func bestMoveStepsThroughTheSolution() async throws {
        // Put the Minotaur on the start that makes the longest solvable level.
        let draft = CompiledLevel(viewModel.draft.value)
        let start = try #require(LevelSolver.solve(draft).minotaurStartOptions().first)
        try await viewModel.useMinotaurStartTask.run(start.tile)
        await settle()
        let level = CompiledLevel(viewModel.draft.value)
        let table = LevelSolver.solve(level, weights: viewModel.configuration.value.weights)
        let solution = try #require(table.startSolution)
        #expect(!solution.actions.isEmpty)
        var expected = solution.start
        for (index, action) in solution.actions.enumerated() {
            try await viewModel.playBestTask.run()
            await settle()
            if case let .turn(next, _) = level.step(expected, action) {
                expected = next
            }
            let session = try #require(viewModel.play.value.session)
            #expect(session.turnsTaken == index + 1)
            #expect(session.state == expected)
        }
        #expect(viewModel.play.value.session?.status == .escaped)
        // At the exit there's nothing left to play.
        try await viewModel.playBestTask.run()
        await settle()
        #expect(viewModel.play.value.session?.turnsTaken == solution.actions.count)
        #expect(viewModel.play.value.lastEvent == "Theseus has escaped.")
    }

    @Test func editingResetsThePlayBoard() async throws {
        try await viewModel.playTask.run(.wait)
        try await viewModel.resizeTask.run(BoardSize(width: 8, height: 7))
        await settle()
        #expect(viewModel.draft.value.width == 8)
        #expect(viewModel.draft.value.height == 7)
        #expect(viewModel.play.value.session?.turnsTaken == 0)
    }

    @Test func generateSendsTheDraft() async throws {
        try await viewModel.generateTask.run()
        for _ in 0 ..< 20 where generator.requests.isEmpty {
            await settle()
        }
        #expect(generator.requests.count == 1)
        #expect(generator.requests.first?.base == viewModel.draft.value)
    }

    @Test func adoptingACandidateKeepsTheIdentity() async throws {
        var candidateLevel = Level.random(width: 6, height: 6, density: 0.4, seed: 77)
        candidateLevel.id = "generated"
        candidateLevel.name = "Generated"
        let candidate = GeneratedLevel(level: candidateLevel, fitness: 42, statistics: RouteStatistics(turns: 10, interest: 42))
        generator.mutableState.value = .finished(levels: [candidate], evaluations: 100, wasCancelled: false)
        await settle()
        #expect(viewModel.candidates.value.count == 1)
        try await viewModel.previewCandidateTask.run(0)
        await settle()
        #expect(viewModel.designLevel.value.edges == candidateLevel.edges)
        try await viewModel.adoptCandidateTask.run(0)
        await settle()
        #expect(viewModel.draft.value.id == "level-0001")
        #expect(viewModel.draft.value.name == "First")
        #expect(viewModel.draft.value.edges == candidateLevel.edges)
        #expect(viewModel.previewIndex.value == nil)
        #expect(viewModel.isDirty.value)
    }

    @Test func foldersCreateMoveAndSaveInPlace() async throws {
        try await viewModel.createFolderTask.run("forest")
        await settle()
        #expect(viewModel.folders.value == ["forest"])
        try await viewModel.moveLevelTask.run(LevelMove(id: "level-0001", folder: "forest"))
        await settle()
        #expect(viewModel.draftFolder.value == "forest")
        #expect(library.folder(of: "level-0001") == "forest")
        // A new level starts in the current level's folder and saves there.
        try await viewModel.newLevelTask.run()
        await settle()
        #expect(viewModel.draftFolder.value == "forest")
        try await viewModel.saveTask.run()
        await settle()
        #expect(library.folder(of: viewModel.draft.value.id) == "forest")
        // New Level Here picks the folder.
        try await viewModel.newLevelInFolderTask.run("")
        await settle()
        #expect(viewModel.draftFolder.value == "")
    }

    @Test func invalidIDsAreRejected() async throws {
        try await viewModel.changeIDTask.run("Not Valid")
        await settle()
        #expect(viewModel.draft.value.id == "level-0001")
        #expect(viewModel.banner.value?.kind == .error)
    }
}
