//
//  LevelWorkspaceViewModel.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import GameRules
import LevelGenerationManager
import LevelGenerator
import LevelLibraryManager
import LevelModel
import Observation
import SwiftAsyncEx

/// The play board's state: a forked playthrough of the design level.
public struct PlayState: Equatable, Sendable {
    public var session: GameSession?
    public var motion: BoardMotion?
    public var showsHint: Bool
    public var showsPath: Bool
    public var hint: Action?
    public var theseusPath: [Tile]
    public var minotaurPath: [Tile]
    /// Optimal turns to escape from the current position.
    public var turnsRemaining: Int?
    public var lastEvent: String?

    public static let empty = PlayState(session: nil, motion: nil, showsHint: false, showsPath: false, hint: nil, theseusPath: [], minotaurPath: [], turnsRemaining: nil, lastEvent: nil)
}

/// A dismissable message across the top of the window.
public struct BannerMessage: Equatable, Sendable {
    public enum Kind: Sendable {
        case info
        case error
    }

    public let kind: Kind
    public let text: String

    public init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }
}

/// A requested board size.
public struct BoardSize: Equatable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// A request to move a saved level to another library folder.
public struct LevelMove: Equatable, Sendable {
    public let id: String
    /// `""` is the top level.
    public let folder: String

    public init(id: String, folder: String) {
        self.id = id
        self.folder = folder
    }
}

/// What the workspace view reads, and what it can ask for.
@Observable @MainActor
public final class LevelWorkspaceViewModel {
    /// Library
    public let entries: Property<[LevelEntry]>
    /// The library's subfolders (`/`-separated paths), including empty ones.
    public let folders: Property<[String]>
    /// The folder the draft is saved in (`""` is the top level).
    public let draftFolder: Property<String>
    public let selectedID: Property<String?>
    public let isDirty: Property<Bool>
    public let isSavedInLibrary: Property<Bool>

    // Design board
    public let draft: Property<Level>
    public let tool: Property<EditTool>
    /// The weight plate the plate tool is linking edges to.
    public let selectedPlate: Property<Tile?>
    /// What the current mechanism tool has selected between clicks.
    public let mechanismSelection: Property<MechanismSelection?>
    public let analysis: Property<DraftAnalysis>
    public let showsSolutionOnDesign: Property<Bool>

    /// Play board
    public let play: Property<PlayState>

    // Generator
    public let generation: Property<GenerationState>
    public let configuration: Property<GeneratorConfiguration>
    /// Generated candidates, best first (the running best while generating).
    public let candidates: Property<[GeneratedLevel]>
    /// The candidate shown on the design board in place of the draft, if any.
    public let previewIndex: Property<Int?>
    /// What the design board shows: the previewed candidate or the draft.
    public let designLevel: Property<Level>

    public let banner: Property<BannerMessage?>

    // Library intents
    public let selectTask: SerialTask<String, Void>
    public let newLevelTask: SerialTask<Void, Void>
    public let duplicateTask: SerialTask<Void, Void>
    public let saveTask: SerialTask<Void, Void>
    public let revertTask: SerialTask<Void, Void>
    public let deleteTask: SerialTask<Void, Void>
    public let renameTask: SerialTask<String, Void>
    public let changeIDTask: SerialTask<String, Void>
    /// Starts a new level that will be saved in the given folder.
    public let newLevelInFolderTask: SerialTask<String, Void>
    public let moveLevelTask: SerialTask<LevelMove, Void>
    public let createFolderTask: SerialTask<String, Void>

    // Design intents
    public let toolTask: SerialTask<EditTool, Void>
    public let tapTask: SerialTask<BoardHit, Void>
    public let paintTask: SerialTask<PaintStroke, Void>
    public let resizeTask: SerialTask<BoardSize, Void>
    public let pinMinotaurTask: SerialTask<Bool, Void>
    public let useMinotaurStartTask: SerialTask<Tile, Void>
    public let toggleSolutionTask: SerialTask<Bool, Void>
    public let clearWallsTask: SerialTask<Void, Void>

    /// Play intents
    public let playTask: SerialTask<Action, Void>
    /// Plays the solver's best move from the current state.
    public let playBestTask: SerialTask<Void, Void>
    public let undoTask: SerialTask<Void, Void>
    public let redoTask: SerialTask<Void, Void>
    public let restartTask: SerialTask<Void, Void>
    public let seekTask: SerialTask<Int, Void>
    public let toggleHintTask: SerialTask<Bool, Void>
    public let togglePathTask: SerialTask<Bool, Void>

    // Generator intents
    public let configurationTask: SerialTask<GeneratorConfiguration, Void>
    public let generateTask: SerialTask<Void, Void>
    public let cancelGenerationTask: SerialTask<Void, Void>
    public let previewCandidateTask: SerialTask<Int?, Void>
    public let adoptCandidateTask: SerialTask<Int, Void>
    public let dismissBannerTask: SerialTask<Void, Void>

    public init(
        entries: Property<[LevelEntry]> = .constant([]),
        folders: Property<[String]> = .constant([]),
        draftFolder: Property<String> = .constant(""),
        selectedID: Property<String?> = .constant(nil),
        isDirty: Property<Bool> = .constant(false),
        isSavedInLibrary: Property<Bool> = .constant(false),
        draft: Property<Level> = .constant(LevelEditing.newLevel(id: "level-0001")),
        tool: Property<EditTool> = .constant(.walls),
        selectedPlate: Property<Tile?> = .constant(nil),
        mechanismSelection: Property<MechanismSelection?> = .constant(nil),
        analysis: Property<DraftAnalysis> = .constant(.empty),
        showsSolutionOnDesign: Property<Bool> = .constant(false),
        play: Property<PlayState> = .constant(.empty),
        generation: Property<GenerationState> = .constant(.idle),
        configuration: Property<GeneratorConfiguration> = .constant(GeneratorConfiguration()),
        candidates: Property<[GeneratedLevel]> = .constant([]),
        previewIndex: Property<Int?> = .constant(nil),
        designLevel: Property<Level> = .constant(LevelEditing.newLevel(id: "level-0001")),
        banner: Property<BannerMessage?> = .constant(nil),
        selectTask: SerialTask<String, Void> = SerialTask { _ in },
        newLevelTask: SerialTask<Void, Void> = SerialTask {},
        duplicateTask: SerialTask<Void, Void> = SerialTask {},
        saveTask: SerialTask<Void, Void> = SerialTask {},
        revertTask: SerialTask<Void, Void> = SerialTask {},
        deleteTask: SerialTask<Void, Void> = SerialTask {},
        renameTask: SerialTask<String, Void> = SerialTask { _ in },
        changeIDTask: SerialTask<String, Void> = SerialTask { _ in },
        newLevelInFolderTask: SerialTask<String, Void> = SerialTask { _ in },
        moveLevelTask: SerialTask<LevelMove, Void> = SerialTask { _ in },
        createFolderTask: SerialTask<String, Void> = SerialTask { _ in },
        toolTask: SerialTask<EditTool, Void> = SerialTask { _ in },
        tapTask: SerialTask<BoardHit, Void> = SerialTask { _ in },
        paintTask: SerialTask<PaintStroke, Void> = SerialTask { _ in },
        resizeTask: SerialTask<BoardSize, Void> = SerialTask { _ in },
        pinMinotaurTask: SerialTask<Bool, Void> = SerialTask { _ in },
        useMinotaurStartTask: SerialTask<Tile, Void> = SerialTask { _ in },
        toggleSolutionTask: SerialTask<Bool, Void> = SerialTask { _ in },
        clearWallsTask: SerialTask<Void, Void> = SerialTask {},
        playTask: SerialTask<Action, Void> = SerialTask { _ in },
        playBestTask: SerialTask<Void, Void> = SerialTask {},
        undoTask: SerialTask<Void, Void> = SerialTask {},
        redoTask: SerialTask<Void, Void> = SerialTask {},
        restartTask: SerialTask<Void, Void> = SerialTask {},
        seekTask: SerialTask<Int, Void> = SerialTask { _ in },
        toggleHintTask: SerialTask<Bool, Void> = SerialTask { _ in },
        togglePathTask: SerialTask<Bool, Void> = SerialTask { _ in },
        configurationTask: SerialTask<GeneratorConfiguration, Void> = SerialTask { _ in },
        generateTask: SerialTask<Void, Void> = SerialTask {},
        cancelGenerationTask: SerialTask<Void, Void> = SerialTask {},
        previewCandidateTask: SerialTask<Int?, Void> = SerialTask { _ in },
        adoptCandidateTask: SerialTask<Int, Void> = SerialTask { _ in },
        dismissBannerTask: SerialTask<Void, Void> = SerialTask {},
    ) {
        self.entries = entries
        self.folders = folders
        self.draftFolder = draftFolder
        self.selectedID = selectedID
        self.isDirty = isDirty
        self.isSavedInLibrary = isSavedInLibrary
        self.draft = draft
        self.tool = tool
        self.selectedPlate = selectedPlate
        self.mechanismSelection = mechanismSelection
        self.analysis = analysis
        self.showsSolutionOnDesign = showsSolutionOnDesign
        self.play = play
        self.generation = generation
        self.configuration = configuration
        self.candidates = candidates
        self.previewIndex = previewIndex
        self.designLevel = designLevel
        self.banner = banner
        self.selectTask = selectTask
        self.newLevelTask = newLevelTask
        self.duplicateTask = duplicateTask
        self.saveTask = saveTask
        self.revertTask = revertTask
        self.deleteTask = deleteTask
        self.renameTask = renameTask
        self.changeIDTask = changeIDTask
        self.newLevelInFolderTask = newLevelInFolderTask
        self.moveLevelTask = moveLevelTask
        self.createFolderTask = createFolderTask
        self.toolTask = toolTask
        self.tapTask = tapTask
        self.paintTask = paintTask
        self.resizeTask = resizeTask
        self.pinMinotaurTask = pinMinotaurTask
        self.useMinotaurStartTask = useMinotaurStartTask
        self.toggleSolutionTask = toggleSolutionTask
        self.clearWallsTask = clearWallsTask
        self.playTask = playTask
        self.playBestTask = playBestTask
        self.undoTask = undoTask
        self.redoTask = redoTask
        self.restartTask = restartTask
        self.seekTask = seekTask
        self.toggleHintTask = toggleHintTask
        self.togglePathTask = togglePathTask
        self.configurationTask = configurationTask
        self.generateTask = generateTask
        self.cancelGenerationTask = cancelGenerationTask
        self.previewCandidateTask = previewCandidateTask
        self.adoptCandidateTask = adoptCandidateTask
        self.dismissBannerTask = dismissBannerTask
    }
}

/// A finished drag across the design board: the edges crossed, and whether
/// to add or remove walls on them.
public struct PaintStroke: Equatable, Sendable {
    public let edges: [BoardEdge]
    public let addsWalls: Bool

    public init(edges: [BoardEdge], addsWalls: Bool) {
        self.edges = edges
        self.addsWalls = addsWalls
    }
}
