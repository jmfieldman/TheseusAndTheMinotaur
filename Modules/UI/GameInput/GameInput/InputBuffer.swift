//
//  InputBuffer.swift
//  Copyright © 2026 Theseus.
//

/// Holds the one action pressed while a turn animates
/// (`docs/game/turn-resolution.md#Input buffering`).
///
/// - While idle, an action runs at once.
/// - While busy, the latest press is kept (last press wins) and the running
///   animation should fast-forward.
/// - When the animation ends, the kept action runs.
///
/// Buffered moves aren't validated in advance: buffering a move into the
/// Minotaur kills you, as in the SDL prototype.
public struct InputBuffer: Equatable, Sendable {
    /// What to do with a submitted action.
    public enum Disposition: Equatable, Sendable {
        /// Run it now.
        case perform(GameAction)
        /// It was kept for later; speed up the animation that's playing.
        case buffered
    }

    public private(set) var isBusy = false
    public private(set) var pending: GameAction?

    public init() {}

    /// Submits a fresh press.
    public mutating func submit(_ action: GameAction) -> Disposition {
        guard isBusy else {
            return .perform(action)
        }

        pending = action
        return .buffered
    }

    /// An animation started; later presses are buffered until it finishes.
    public mutating func begin() {
        isBusy = true
    }

    /// The animation finished. Returns the buffered action to run next, if
    /// any; the caller calls ``begin()`` again if that starts an animation.
    public mutating func finish() -> GameAction? {
        isBusy = false
        defer { pending = nil }
        return pending
    }

    /// Drops any buffered action and the busy flag (a level load).
    public mutating func clear() {
        isBusy = false
        pending = nil
    }
}
