//
//  LevelPlayScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import Foundation
import GameInput
import GameRules
import Inject
import LevelLibraryManager
import LevelModel
import LevelPlayUI
import Logging
import SwiftAsyncEx
import SwiftUIEx
import UIKit
import VoxelBoard

@MainActor
public final class LevelPlayScreenImpl: HostingScreen<LevelPlayScreenModel, LevelPlayView>, LevelPlayScreen {
    public convenience init(builder: LevelPlayScreenBuilder) {
        self.init(controllerModel: LevelPlayScreenModel(levelID: builder.levelID))
    }

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }
}

/// Owns the playthrough: a `GameSession` (the rules), the input buffer, and
/// the cue the board plays. Rules results become choreographies here; the
/// board only replays them.
@MainActor
public final class LevelPlayScreenModel: HostingScreenModel {
    public weak var viewController: UIViewController?

    private let library: LevelLibraryManager = Inject()

    // MARK: State

    private let cue = MutableProperty<BoardCue?>(nil)
    private let playbackSpeed = MutableProperty(1.0)
    private let hud = MutableProperty(PlayHUD.empty)
    private let loadError = MutableProperty<String?>(nil)
    private var stage: BoardStage?
    private var session: GameSession?
    private var buffer = InputBuffer()
    private var token = 0

    /// Each level's directory (its voxel board sits next to it), plus the
    /// library root under `""`. The game's library is read-only, so a
    /// snapshot is enough.
    private var levelFolders: [String: URL] {
        var folders = [String: URL](uniqueKeysWithValues: library.levels.value.map { ($0.id, library.directory(ofFolder: $0.folder)) })
        folders[""] = library.directory
        return folders
    }

    /// The level's saved voxel board. Debug: `THESEUS_BIOME=<id>` previews
    /// the level in another biome, built on the spot.
    nonisolated static func board(for level: Level, folder: URL?) -> VoxelBoard {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["THESEUS_BIOME"], let biome = BiomeCatalog.biome(id: id) {
            return VoxelBoardBuilder().build(level, biome: biome)
        }
        #endif
        return VoxelBoardFile.loadOrBuild(level, folder: folder)
    }

    /// How much a buffered press speeds up the rest of the animation
    /// (`docs/game/turn-resolution.md#Input buffering`, SDL default 2×).
    static let fastForward = 2.0

    public private(set) lazy var viewModel = LevelPlayViewModel(
        cue: Property(mirroring: cue),
        playbackSpeed: Property(mirroring: playbackSpeed),
        hud: Property(mirroring: hud),
        loadError: Property(mirroring: loadError),
        boardSource: { [folders = levelFolders] level in Self.board(for: level, folder: folders[level.id] ?? folders[""]) },
        actionTask: .weak(self) { `self`, action in self.submit(action) },
        cueFinishedTask: .weak(self) { `self`, token in self.cueFinished(token) },
    )

    public init(levelID: String?) {
        guard let id = levelID ?? library.levels.value.first?.id else {
            loadError.value = "No levels found."
            Log(.game, .error, "No levels in \(library.directory.path)")
            return
        }

        do {
            try start(library.load(id: id))
        } catch {
            loadError.value = error.message
            Log(.game, .error, error.message)
        }
    }

    private func start(_ level: Level) {
        guard level.isValid else {
            loadError.value = "\(level.id) isn't playable: \(level.issues.map(\.description).joined(separator: "; "))"
            return
        }

        let stage = BoardStage(level: level)
        self.stage = stage
        session = GameSession(level: stage.compiled)
        buffer.clear()
        play(Choreographer.intro(in: stage))
        refreshHUD(revealOutcome: true)
        Log(.game, .info, "Playing \(level.id)")
    }

    // MARK: Input

    private func submit(_ action: GameAction) {
        guard stage != nil else {
            return
        }

        switch buffer.submit(action) {
        case let .perform(action):
            perform(action)
        case .buffered:
            playbackSpeed.value = Self.fastForward
        }
    }

    private func perform(_ action: GameAction) {
        guard let stage, var session else {
            return
        }

        var note: String?
        switch action {
        case .move, .wait:
            guard let ruleAction = action.ruleAction else {
                return
            }

            let previous = session.state
            let facing = Choreographer.minotaurFacing(after: session.records[..<session.cursor], in: stage)
            switch session.perform(ruleAction) {
            case let .turn(_, record):
                let optimal = stage.level.solverSummary.map { session.moveCount <= $0.moveCount } ?? false
                play(Choreographer.turn(record, facing: facing, isOptimal: optimal, in: stage))

            case .blocked:
                if let direction = ruleAction.direction {
                    play(Choreographer.bump(previous, toward: direction, facing: facing, in: stage))
                }

            case .noOp:
                note = "Nothing would change."

            case .gameOver:
                break
            }

        case .undo:
            guard let record = session.undo() else {
                return
            }

            let facing = Choreographer.minotaurFacing(after: session.records[..<session.cursor], in: stage)
            play(Choreographer.undo(record, facingBefore: facing, in: stage))

        case .reset:
            guard session.canUndo || session.status != .ongoing else {
                return
            }

            session.reset()
            play(Choreographer.intro(in: stage))
        }
        self.session = session
        refreshHUD(revealOutcome: false, note: note)
    }

    /// Starts a cue on the board; presses that arrive before it ends are buffered.
    private func play(_ choreography: Choreography) {
        guard let stage else {
            return
        }

        token += 1
        buffer.begin()
        cue.value = BoardCue(token: token, stage: stage, choreography: choreography)
    }

    private func cueFinished(_ finished: Int) {
        guard finished == token else {
            return
        }

        playbackSpeed.value = 1
        refreshHUD(revealOutcome: true)
        if let next = buffer.finish() {
            perform(next)
        }
    }

    // MARK: HUD

    /// Updates the readouts. The outcome (death, escape) is only revealed
    /// once its animation has played.
    private func refreshHUD(revealOutcome: Bool, note: String? = nil) {
        guard let stage, let session else {
            return
        }

        let optimal = stage.level.solverSummary?.moveCount
        var outcome = hud.value.outcome
        if revealOutcome || session.status == .ongoing {
            outcome =
                switch session.status {
                case .ongoing: .playing
                case .captured: .died("The Minotaur caught you.")
                case .impaled: .died("The spikes got you.")
                case .fell: .died("You fell into the chasm.")
                case .petrified: .died("Medusa turned you to stone.")
                case .escaped: .escaped(moves: session.moveCount, isOptimal: optimal.map { session.moveCount <= $0 } ?? false)
                }
        }
        hud.value = PlayHUD(
            levelName: stage.level.name.isEmpty ? stage.level.id : stage.level.name,
            moveCount: session.moveCount,
            optimalMoves: optimal,
            outcome: outcome,
            canUndo: session.canUndo,
            note: note,
        )
    }
}
