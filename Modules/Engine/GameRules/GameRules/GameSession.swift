//
//  GameSession.swift
//  Copyright © 2026 Theseus.
//

/// A playthrough of one level with full undo and redo.
///
/// A value type: copying a session forks it. The editor's play board and the
/// game both drive one of these.
public struct GameSession: Sendable, Equatable {
    public let level: CompiledLevel
    /// Every state reached, starting with the initial state.
    public private(set) var states: [GameState]
    /// `records[i]` is the turn that led from `states[i]` to `states[i + 1]`.
    public private(set) var records: [TurnRecord]
    /// Index into `states` of the current position; turns after it can be redone.
    public private(set) var cursor: Int

    public init(level: CompiledLevel) {
        self.level = level
        self.states = [level.initialState]
        self.records = []
        self.cursor = 0
    }

    public var state: GameState {
        states[cursor]
    }

    public var status: GameStatus {
        level.status(of: state)
    }

    /// Turns taken to reach the current position.
    public var turnsTaken: Int {
        cursor
    }

    /// The player-facing move count: turns taken, plus the final step out
    /// through the exit door once Theseus has escaped.
    public var moveCount: Int {
        cursor + (status == .escaped ? 1 : 0)
    }

    public var canUndo: Bool {
        cursor > 0
    }

    public var canRedo: Bool {
        cursor < states.count - 1
    }

    /// The turn that led to the current position, if any.
    public var lastRecord: TurnRecord? {
        cursor > 0 ? records[cursor - 1] : nil
    }

    /// Applies an action. A turn discards any redo history.
    @discardableResult
    public mutating func perform(_ action: Action) -> StepResult {
        let result = level.step(state, action)
        if case let .turn(next, record) = result {
            states.removeSubrange((cursor + 1)...)
            records.removeSubrange(cursor...)
            states.append(next)
            records.append(record)
            cursor += 1
        }
        return result
    }

    @discardableResult
    public mutating func undo() -> TurnRecord? {
        guard canUndo else {
            return nil
        }

        cursor -= 1
        return records[cursor]
    }

    @discardableResult
    public mutating func redo() -> TurnRecord? {
        guard canRedo else {
            return nil
        }

        cursor += 1
        return records[cursor - 1]
    }

    /// Moves the cursor anywhere in the recorded history.
    public mutating func seek(to index: Int) {
        cursor = min(max(index, 0), states.count - 1)
    }

    /// Returns to the initial state, keeping history so the player can redo.
    public mutating func rewind() {
        cursor = 0
    }

    /// Starts over and forgets all history.
    public mutating func reset() {
        states = [level.initialState]
        records = []
        cursor = 0
    }
}
