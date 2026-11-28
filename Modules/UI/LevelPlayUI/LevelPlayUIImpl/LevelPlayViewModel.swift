//
//  LevelPlayViewModel.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import GameInput
import GameRules
import LevelModel
import Observation
import SettingsManager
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
    /// The level a win leads to, if any (campaign play).
    public var nextLevel: String?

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

    /// Which side the D-pad sits on.
    public let handedness: Property<Handedness>
    /// Whether a back button shows (the screen was pushed).
    public let canGoBack: Bool

    /// Every input source sends its presses here.
    public let actionTask: SerialTask<GameAction, Void>
    /// After a win: play the next level.
    public let nextTask: SerialTask<Void, Void>
    /// Leave the level.
    public let backTask: SerialTask<Void, Void>
    /// The board has been drawn.
    public let readyTask: SerialTask<Void, Void>
    /// The camera was framed.
    public let framingTask: SerialTask<BoardFraming, Void>
    /// The sky color behind the board until it loads (display RGB).
    public let background: Int?

    /// The board reports a finished cue by token.
    public let cueFinishedTask: SerialTask<Int, Void>

    public init(
        cue: Property<BoardCue?> = .constant(nil),
        playbackSpeed: Property<Double> = .constant(1),
        hud: Property<PlayHUD> = .constant(.empty),
        loadError: Property<String?> = .constant(nil),
        boardSource: (@Sendable (Level) -> VoxelBoard)? = nil,
        handedness: Property<Handedness> = .constant(.left),
        canGoBack: Bool = false,
        actionTask: SerialTask<GameAction, Void> = SerialTask { _ in },
        nextTask: SerialTask<Void, Void> = SerialTask { _ in },
        backTask: SerialTask<Void, Void> = SerialTask { _ in },
        readyTask: SerialTask<Void, Void> = SerialTask { _ in },
        framingTask: SerialTask<BoardFraming, Void> = SerialTask { _ in },
        background: Int? = nil,
        cueFinishedTask: SerialTask<Int, Void> = SerialTask { _ in },
    ) {
        self.cue = cue
        self.playbackSpeed = playbackSpeed
        self.hud = hud
        self.loadError = loadError
        self.boardSource = boardSource
        self.handedness = handedness
        self.canGoBack = canGoBack
        self.actionTask = actionTask
        self.nextTask = nextTask
        self.backTask = backTask
        self.readyTask = readyTask
        self.framingTask = framingTask
        self.background = background
        self.cueFinishedTask = cueFinishedTask
    }
}
