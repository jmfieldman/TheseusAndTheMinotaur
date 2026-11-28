//
//  LevelWorkspaceScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import Foundation
import GameRules
import Inject
import LevelEditorUI
import LevelGenerationManager
import LevelGenerator
import LevelLibraryManager
import LevelModel
import LevelSolver
import Logging
import SwiftAsyncEx
import SwiftUIEx
import UIKit

@MainActor
public final class LevelWorkspaceScreenImpl: HostingScreen<LevelWorkspaceScreenModel, LevelWorkspaceView>, LevelWorkspaceScreen {
    public convenience init(builder: LevelWorkspaceScreenBuilder) {
        self.init(controllerModel: LevelWorkspaceScreenModel())
    }
}

@MainActor
public final class LevelWorkspaceScreenModel: HostingScreenModel {
    public weak var viewController: UIViewController?

    private let library: LevelLibraryManager = Inject()
    private let generator: LevelGenerationManager = Inject()

    // MARK: State

    private let selectedID = MutableProperty<String?>(nil)
    /// The library folder the draft saves into.
    private let draftFolder = MutableProperty("")
    private let draft: MutableProperty<Level>
    /// The level as last loaded or saved; `nil` for a level not yet saved.
    private let savedLevel = MutableProperty<Level?>(nil)
    private let tool = MutableProperty(EditTool.walls)
    private let selectedPlate = MutableProperty<Tile?>(nil)
    private let mechanismSelection = MutableProperty<MechanismSelection?>(nil)
    private let analysis = MutableProperty(DraftAnalysis.empty)
    private let showsSolutionOnDesign = MutableProperty(false)
    private let play = MutableProperty(PlayState.empty)
    private let configuration = MutableProperty(GeneratorConfiguration(seed: UInt64.random(in: 1 ... 999_999)))
    private let previewIndex = MutableProperty<Int?>(nil)
    private let banner = MutableProperty<BannerMessage?>(nil)
    /// The solve of the current draft, for hints and paths on the play board.
    private var solveTable: SolveTable?
    private var motionToken = 0

    public private(set) lazy var viewModel = LevelWorkspaceViewModel(
        entries: library.levels,
        folders: library.folders,
        draftFolder: Property(mirroring: draftFolder),
        selectedID: Property(mirroring: selectedID),
        isDirty: Property(tracking: { [draft, savedLevel] in
            draft.value != savedLevel.value
        }),
        isSavedInLibrary: Property(tracking: { [savedLevel] in
            savedLevel.value != nil
        }),
        draft: Property(mirroring: draft),
        tool: Property(mirroring: tool),
        selectedPlate: Property(mirroring: selectedPlate),
        mechanismSelection: Property(mirroring: mechanismSelection),
        analysis: Property(mirroring: analysis),
        showsSolutionOnDesign: Property(mirroring: showsSolutionOnDesign),
        play: Property(mirroring: play),
        generation: generator.state,
        configuration: Property(mirroring: configuration),
        candidates: Property(tracking: { [generator] in
            Self.candidates(in: generator.state.value)
        }),
        previewIndex: Property(mirroring: previewIndex),
        designLevel: Property(tracking: { [draft, previewIndex, generator] in
            let candidates = Self.candidates(in: generator.state.value)
            if let index = previewIndex.value, candidates.indices.contains(index) {
                return candidates[index].level
            }
            return draft.value
        }),
        banner: Property(mirroring: banner),
        selectTask: .weak(self) { `self`, id in await self.select(id) },
        newLevelTask: .weak(self) { `self` in await self.newLevel() },
        duplicateTask: .weak(self) { `self` in self.duplicate() },
        saveTask: .weak(self) { `self` in self.save() },
        revertTask: .weak(self) { `self` in self.revert() },
        deleteTask: .weak(self) { `self` in await self.deleteCurrent() },
        renameTask: .weak(self) { `self`, name in self.editDraft { $0.name = name } },
        changeIDTask: .weak(self) { `self`, id in self.changeID(id) },
        newLevelInFolderTask: .weak(self) { `self`, folder in await self.newLevel(in: folder) },
        moveLevelTask: .weak(self) { `self`, move in self.moveLevel(move) },
        createFolderTask: .weak(self) { `self`, name in self.createFolder(name) },
        toolTask: .weak(self) { `self`, tool in
            self.tool.value = tool
            self.mechanismSelection.value = nil
        },
        tapTask: .weak(self) { `self`, hit in self.tap(hit) },
        paintTask: .weak(self) { `self`, stroke in self.apply(LevelEditing.paint(stroke.edges, present: stroke.addsWalls, in: self.draft.value)) },
        resizeTask: .weak(self) { `self`, size in self.setDraft(LevelEditing.resize(self.draft.value, width: size.width, height: size.height)) },
        pinMinotaurTask: .weak(self) { `self`, pinned in self.editDraft { $0.isMinotaurStartPinned = pinned } },
        useMinotaurStartTask: .weak(self) { `self`, tile in self.apply(LevelEditing.apply(.minotaur, at: .tile(tile), to: self.draft.value)) },
        toggleSolutionTask: .weak(self) { `self`, shows in self.showsSolutionOnDesign.value = shows },
        clearWallsTask: .weak(self) { `self` in self.clearSoftWalls() },
        playTask: .weak(self) { `self`, action in self.perform(action) },
        playBestTask: .weak(self) { `self` in self.performBest() },
        undoTask: .weak(self) { `self` in self.undo() },
        redoTask: .weak(self) { `self` in self.redo() },
        restartTask: .weak(self) { `self` in self.restart() },
        seekTask: .weak(self) { `self`, index in self.seek(index) },
        toggleHintTask: .weak(self) { `self`, shows in self.updatePlay { $0.showsHint = shows } },
        togglePathTask: .weak(self) { `self`, shows in self.updatePlay { $0.showsPath = shows } },
        configurationTask: .weak(self) { `self`, configuration in self.setConfiguration(configuration) },
        generateTask: .weak(self) { `self` in self.generate() },
        cancelGenerationTask: .weak(self) { `self` in self.generator.cancel() },
        previewCandidateTask: .weak(self) { `self`, index in self.previewIndex.value = index },
        adoptCandidateTask: .weak(self) { `self`, index in self.adoptCandidate(index) },
        dismissBannerTask: .weak(self) { `self` in self.banner.value = nil },
    )

    public init() {
        self.draft = MutableProperty(LevelEditing.newLevel(id: "level-0001"))
        if let first = library.levels.value.first, let level = try? library.load(id: first.id) {
            load(level)
        } else {
            draft.value = LevelEditing.newLevel(id: library.makeNewLevelID())
            draftDidChange()
        }
    }

    // MARK: Library

    private func select(_ id: String) async {
        guard id != selectedID.value || savedLevel.value == nil, await confirmDiscardIfNeeded() else {
            return
        }

        do {
            try load(library.load(id: id))
        } catch {
            show(.error, error.message)
        }
    }

    /// A new level in the current level's folder.
    private func newLevel() async {
        await newLevel(in: draftFolder.value)
    }

    private func newLevel(in folder: String) async {
        guard await confirmDiscardIfNeeded() else {
            return
        }

        draftFolder.value = folder
        selectedID.value = nil
        savedLevel.value = nil
        setDraft(LevelEditing.newLevel(id: library.makeNewLevelID()))
    }

    private func duplicate() {
        var copy = draft.value
        copy.id = library.makeNewLevelID()
        copy.name = copy.name.isEmpty ? "" : copy.name + " copy"
        copy.generation = nil
        selectedID.value = nil
        savedLevel.value = nil
        setDraft(copy)
        show(.info, "Duplicated as \(copy.id). Save to add it to the library.")
    }

    private func save() {
        var level = draft.value
        level.solverSummary = analysis.value.summary
        do {
            try library.save(level, inFolder: draftFolder.value)
            draft.value = level
            savedLevel.value = level
            selectedID.value = level.id
            show(.info, draftFolder.value.isEmpty ? "Saved \(level.id)." : "Saved \(level.id) in \(draftFolder.value).")
        } catch {
            show(.error, error.message)
        }
    }

    private func revert() {
        if let saved = savedLevel.value {
            setDraft(saved)
        }
    }

    private func deleteCurrent() async {
        guard let id = selectedID.value, savedLevel.value != nil, await confirm("Delete \(id)?", message: "This removes the level file from the library.", action: "Delete") else {
            return
        }

        do {
            try library.delete(id: id)
        } catch {
            show(.error, error.message)
            return
        }
        if let first = library.levels.value.first, let level = try? library.load(id: first.id) {
            load(level)
        } else {
            selectedID.value = nil
            savedLevel.value = nil
            setDraft(LevelEditing.newLevel(id: library.makeNewLevelID()))
        }
        show(.info, "Deleted \(id).")
    }

    private func changeID(_ id: String) {
        guard id != draft.value.id else {
            return
        }

        guard LevelEntry.isValidID(id) else {
            show(.error, LevelLibraryError.invalidID(id).message)
            return
        }

        guard !library.levels.value.contains(where: { $0.id == id }) else {
            show(.error, "A level named \(id) already exists.")
            return
        }

        // A new id is a new file; the old one stays until deleted.
        savedLevel.value = nil
        selectedID.value = nil
        editDraft { $0.id = id }
    }

    private func moveLevel(_ move: LevelMove) {
        do {
            try library.move(id: move.id, toFolder: move.folder)
        } catch {
            show(.error, error.message)
            return
        }
        if move.id == selectedID.value {
            draftFolder.value = move.folder
        }
        show(.info, move.folder.isEmpty ? "Moved \(move.id) to the top level." : "Moved \(move.id) to \(move.folder).")
    }

    private func createFolder(_ name: String) {
        let folder = name.trimmingCharacters(in: .whitespaces)
        guard !library.folders.value.contains(folder) else {
            show(.error, "There's already a folder named \(folder).")
            return
        }

        do {
            try library.createFolder(folder)
            show(.info, "Created folder \(folder).")
        } catch {
            show(.error, error.message)
        }
    }

    private func load(_ level: Level) {
        draftFolder.value = library.folder(of: level.id) ?? ""
        selectedID.value = level.id
        savedLevel.value = level
        setDraft(level)
    }

    // MARK: Design board

    private func tap(_ hit: BoardHit) {
        if LevelEditing.selectingTools.contains(tool.value) {
            let (outcome, selection) = LevelEditing.applyMechanism(tool.value, at: hit, to: draft.value, selection: mechanismSelection.value)
            mechanismSelection.value = selection
            apply(outcome)
            return
        }
        guard tool.value == .plates else {
            apply(LevelEditing.apply(tool.value, at: hit, to: draft.value))
            return
        }

        let (outcome, selected) = LevelEditing.applyPlate(at: hit, to: draft.value, selected: selectedPlate.value)
        selectedPlate.value = selected
        apply(outcome)
    }

    private func apply(_ outcome: LevelEditing.Outcome) {
        switch outcome {
        case let .changed(level): setDraft(level)
        case .unchanged: break
        case let .rejected(reason): show(.error, reason)
        }
    }

    private func editDraft(_ edit: (inout Level) -> Void) {
        var level = draft.value
        edit(&level)
        setDraft(level)
    }

    private func clearSoftWalls() {
        editDraft { level in
            for edge in level.edges.interiorEdges where level.edges.lock(edge) == .soft {
                level.edges.setWall(edge, false)
            }
        }
    }

    private func setDraft(_ level: Level) {
        guard level != draft.value || analysis.value == .empty else {
            return
        }

        draft.value = level
        draftDidChange()
    }

    /// Re-solves the draft and restarts the play board on it.
    private func draftDidChange() {
        previewIndex.value = nil
        let level = draft.value
        analysis.value = DraftAnalysis.make(for: level, weights: configuration.value.weights)
        if level.isValid {
            let compiled = CompiledLevel(level)
            solveTable = LevelSolver.solve(compiled, weights: configuration.value.weights)
            updatePlay { state in
                state.session = GameSession(level: compiled)
                state.motion = nil
                state.lastEvent = nil
            }
        } else {
            solveTable = nil
            updatePlay { state in
                state.session = nil
                state.motion = nil
                state.lastEvent = level.issues.first?.description
            }
        }
    }

    // MARK: Play board

    /// Plays the solver's best move, so the solution can be stepped through.
    private func performBest() {
        guard let session = play.value.session else {
            return
        }

        guard let action = solveTable?.bestAction(from: session.state) else {
            updatePlay { state in
                state.lastEvent =
                    switch session.status {
                    case .escaped: "Theseus has escaped."
                    case .captured, .impaled, .petrified, .fell: "Theseus is dead. Undo or restart."
                    case .ongoing: "No winning move from here. Undo or restart."
                    }
            }
            return
        }

        perform(action)
    }

    private func perform(_ action: Action) {
        guard var session = play.value.session else {
            return
        }

        let result = session.perform(action)
        updatePlay { state in
            state.session = session
            switch result {
            case .blocked:
                state.lastEvent = "Blocked."

            case .noOp:
                state.lastEvent = "Waiting changes nothing here."

            case .gameOver:
                state.lastEvent = session.status == .escaped ? "Theseus has escaped." : "Theseus is dead. Undo or restart."

            case let .turn(_, record):
                state.motion = motion(for: record, level: session.level, reversed: false)
                switch record.status {
                case .ongoing: state.lastEvent = nil
                case .captured: state.lastEvent = "Caught by the Minotaur!"
                case .impaled: state.lastEvent = "Impaled! Spikes rise behind Theseus: never wait on a spike or step back onto it."
                case .petrified: state.lastEvent = "Turned to stone! Never step toward Medusa while she can see you."
                case .fell: state.lastEvent = "Fell into the chasm! A crumbling floor gives way if Theseus stays on it."
                case .escaped: state.lastEvent = "Escaped in \(session.moveCount) moves."
                }
            }
        }
    }

    private func undo() {
        guard var session = play.value.session, let record = session.undo() else {
            return
        }

        updatePlay { state in
            state.session = session
            state.motion = motion(for: record, level: session.level, reversed: true)
            state.lastEvent = nil
        }
    }

    private func redo() {
        guard var session = play.value.session, let record = session.redo() else {
            return
        }

        updatePlay { state in
            state.session = session
            state.motion = motion(for: record, level: session.level, reversed: false)
            state.lastEvent = nil
        }
    }

    private func restart() {
        guard var session = play.value.session else {
            return
        }

        session.rewind()
        updatePlay { state in
            state.session = session
            state.motion = nil
            state.lastEvent = nil
        }
    }

    private func seek(_ index: Int) {
        guard var session = play.value.session else {
            return
        }

        session.seek(to: index)
        updatePlay { state in
            state.session = session
            state.motion = nil
            state.lastEvent = nil
        }
    }

    private func motion(for record: TurnRecord, level: CompiledLevel, reversed: Bool) -> BoardMotion {
        motionToken += 1
        let theseus = record.theseusTiles.map { level.tile(at: Int($0)) }
        let minotaur = record.minotaurTiles.map { level.tile(at: Int($0)) }
        return BoardMotion(token: motionToken, theseus: reversed ? theseus.reversed() : theseus, minotaur: reversed ? minotaur.reversed() : minotaur)
    }

    /// Applies an edit to the play state, then refreshes the hint, path and
    /// remaining-turns readouts from the solve.
    private func updatePlay(_ edit: (inout PlayState) -> Void) {
        var state = play.value
        edit(&state)
        if let session = state.session, let table = solveTable {
            let current = session.state
            state.turnsRemaining = table.turnsToExit(from: current)
            state.hint = state.showsHint ? table.bestAction(from: current) : nil
            if state.showsPath, let solution = table.solution(from: current) {
                let level = session.level
                state.theseusPath = [level.tile(at: Int(current.theseus))] + solution.records.flatMap { $0.theseusTiles.dropFirst().map { level.tile(at: Int($0)) } }
                state.minotaurPath = [level.tile(at: Int(current.minotaur))] + solution.records.flatMap { $0.minotaurTiles.dropFirst().map { level.tile(at: Int($0)) } }
            } else {
                state.theseusPath = []
                state.minotaurPath = []
            }
        } else {
            state.turnsRemaining = nil
            state.hint = nil
            state.theseusPath = []
            state.minotaurPath = []
        }
        play.value = state
    }

    // MARK: Generator

    private func setConfiguration(_ newValue: GeneratorConfiguration) {
        let weightsChanged = newValue.weights != configuration.value.weights
        configuration.value = newValue
        if weightsChanged {
            draftDidChange()
        }
    }

    private func generate() {
        let level = draft.value
        guard level.isValid else {
            show(.error, "Fix the level first: \(level.issues.map(\.description).joined(separator: "; "))")
            return
        }

        guard !generator.state.value.isRunning else {
            return
        }

        previewIndex.value = nil
        generator.generate.fire(GenerationRequest(base: level, configuration: configuration.value))
        Log(.editor, .info, "Started generation for \(level.id)")
    }

    private func adoptCandidate(_ index: Int) {
        let candidates = Self.candidates(in: generator.state.value)
        guard candidates.indices.contains(index) else {
            return
        }

        var level = candidates[index].level
        level.id = draft.value.id
        level.name = draft.value.name
        level.notes = draft.value.notes
        setDraft(level)
        show(.info, "Adopted candidate \(index + 1). Save to keep it.")
    }

    private static func candidates(in state: GenerationState) -> [GeneratedLevel] {
        switch state {
        case .idle: []
        case let .running(progress): progress.best.map { [$0] } ?? []
        case let .finished(levels, _, _): levels
        }
    }

    // MARK: Messages and confirmation

    private func show(_ kind: BannerMessage.Kind, _ text: String) {
        banner.value = BannerMessage(kind, text)
        if kind == .error {
            Log(.editor, .error, text)
        }
    }

    private func confirmDiscardIfNeeded() async -> Bool {
        guard draft.value != savedLevel.value else {
            return true
        }

        return await confirm("Discard changes to \(draft.value.id)?", message: "Your unsaved edits will be lost.", action: "Discard")
    }

    /// Asks the user to confirm. Without a window (tests, previews) it
    /// confirms automatically.
    private func confirm(_ title: String, message: String, action: String) async -> Bool {
        guard let viewController, viewController.viewIfLoaded?.window != nil else {
            return true
        }

        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: action, style: .destructive) { _ in continuation.resume(returning: true) })
            viewController.present(alert, animated: true)
        }
    }
}
