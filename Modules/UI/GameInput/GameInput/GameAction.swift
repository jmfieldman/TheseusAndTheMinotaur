//
//  GameAction.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

/// A semantic puzzle action. Every input source (touch, swipe, keyboard,
/// gamepad, Siri Remote) maps to these; the play screen never sees raw input
/// (`docs/design/ui-and-input.md`).
public enum GameAction: Hashable, Sendable {
    case move(Direction)
    case wait
    case undo
    case reset

    /// The rules action this plays, or `nil` for undo and reset.
    public var ruleAction: Action? {
        switch self {
        case let .move(direction): Action(direction)
        case .wait: .wait
        case .undo, .reset: nil
        }
    }
}
