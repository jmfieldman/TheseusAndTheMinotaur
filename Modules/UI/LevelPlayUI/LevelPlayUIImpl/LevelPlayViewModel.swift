//
//  LevelPlayViewModel.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import GameInput
import GameRules
import LevelModel
import Observation
import SwiftAsyncEx
import VoxelBoard

/// The heads-up display: what the player reads around the board.
public struct PlayHUD: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case playing
        case died(String)
        case escaped(moves: Int, isOptimal: Bool)
    }

    public var levelName: String
    public var moveCount: Int
    /// The optimal move count from the solver, if the level carries one.
    public var optimalMoves: Int?
    public var outcome: Outcome
    public var canUndo: Bool
    /// A transient note ("Blocked", "Nothing happens").
    public var note: String?

    public static let empty = PlayHUD(levelName: "", moveCount: 0, optimalMoves: nil, outcome: .playing, canUndo: false, note: nil)
}

/// What the play view reads, and what it can ask for.
@Observable @MainActor
public final class LevelPlayViewModel {
    /// The choreography the board should play now.
    public let cue: Property<BoardCue?>
    /// Playback rate: above 1 while an input waits in the buffer.
    public let playbackSpeed: Property<Double>
    public let hud: Property<PlayHUD>
    /// Set when no level could be loaded.
    public let loadError: Property<String?>
    /// Where the board gets a level's voxel scenery (its saved file).
    public let boardSource: (@Sendable (Level) -> VoxelBoard)?

    /// Every input source sends its presses here.
    public let actionTask: SerialTask<GameAction, Void>
    /// The board reports a finished cue by token.
    public let cueFinishedTask: SerialTask<Int, Void>

    public init(
        cue: Property<BoardCue?> = .constant(nil),
        playbackSpeed: Property<Double> = .constant(1),
        hud: Property<PlayHUD> = .constant(.empty),
        loadError: Property<String?> = .constant(nil),
        boardSource: (@Sendable (Level) -> VoxelBoard)? = nil,
        actionTask: SerialTask<GameAction, Void> = SerialTask { _ in },
        cueFinishedTask: SerialTask<Int, Void> = SerialTask { _ in },
    ) {
        self.cue = cue
        self.playbackSpeed = playbackSpeed
        self.hud = hud
        self.loadError = loadError
        self.boardSource = boardSource
        self.actionTask = actionTask
        self.cueFinishedTask = cueFinishedTask
    }
}
