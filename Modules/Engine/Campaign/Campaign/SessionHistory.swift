//
//  SessionHistory.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import SaveSlots

/// A level session saved as text, so a slot can resume a level at the exact
/// turn, undo and redo history included.
///
/// The history is every turn as a letter (`N E S W` and `.` for a wait),
/// including undone turns that can still be redone; the cursor is how many
/// of them are current. Replaying through the rules rebuilds every state.
public enum SessionHistory {
    public static func letter(_ action: Action) -> Character {
        switch action {
        case .north: "N"
        case .east: "E"
        case .south: "S"
        case .west: "W"
        case .wait: "."
        }
    }

    public static func action(_ letter: Character) -> Action? {
        switch letter {
        case "N": .north
        case "E": .east
        case "S": .south
        case "W": .west
        case ".": .wait
        default: nil
        }
    }

    /// The session's turns and cursor.
    public static func encode(_ session: GameSession) -> (history: String, cursor: Int) {
        (String(session.records.map { letter($0.action) }), session.cursor)
    }

    /// The location of a session in progress.
    public static func location(_ session: GameSession, biome: String, level: String) -> SlotLocation {
        let (history, cursor) = encode(session)
        return SlotLocation(tier: .level, biome: biome, level: level, history: history, cursor: cursor)
    }

    /// Replays a saved history. Stops at the first letter that isn't an
    /// action or a turn the rules refuse (the level changed since), so a
    /// stale history still gives a playable session.
    public static func replay(_ level: CompiledLevel, history: String, cursor: Int) -> GameSession {
        var session = GameSession(level: level)
        for letter in history {
            guard let action = action(letter), case .turn = session.perform(action) else {
                break
            }
        }
        session.seek(to: cursor)
        return session
    }
}
