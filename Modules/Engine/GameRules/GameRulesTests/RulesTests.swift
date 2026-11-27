//
//  RulesTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import Testing

/// A 5×5 open board: Theseus enters at (0, 0), the exit is (4, 0) and the
/// Minotaur starts at (4, 4). Tests move the actors with `state(_:_:)`.
private let openBoard = Level.ascii([
    "+-+-+-+-+-+",
    "|        M|",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|T       E|",
    "+-+-+-+-+-+",
])

private func state(_ level: CompiledLevel, theseus: Tile, minotaur: Tile) -> GameState {
    GameState(theseus: UInt8(level.tileIndex(theseus)), minotaur: UInt8(level.tileIndex(minotaur)))
}

private func turn(_ result: StepResult) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = result else {
        Issue.record("Expected a turn, got \(result)")
        throw TurnError.notATurn
    }

    return (next, record)
}

private enum TurnError: Error {
    case notATurn
}

struct MinotaurTests {
    let level = CompiledLevel(openBoard)

    @Test func movesHorizontallyFirst() throws {
        let start = state(level, theseus: Tile(x: 0, y: 1), minotaur: Tile(x: 4, y: 4))
        let (next, record) = try turn(level.step(start, .wait))
        #expect(level.tile(at: Int(next.minotaur)) == Tile(x: 2, y: 4))
        #expect(record.minotaurSteps == 2)
        #expect(record.minotaurBlockedSteps == 0)
        #expect(level.tile(at: Int(record.minotaurAfterStep1)) == Tile(x: 3, y: 4))
    }

    @Test func movesVerticallyWhenAligned() throws {
        let start = state(level, theseus: Tile(x: 2, y: 1), minotaur: Tile(x: 2, y: 4))
        let (next, _) = try turn(level.step(start, .wait))
        #expect(level.tile(at: Int(next.minotaur)) == Tile(x: 2, y: 2))
    }

    @Test func movesVerticallyWhenHorizontalIsBlocked() throws {
        var board = openBoard
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .west), true)
        let level = CompiledLevel(board)
        let start = state(level, theseus: Tile(x: 0, y: 1), minotaur: Tile(x: 4, y: 4))
        let (next, record) = try turn(level.step(start, .wait))
        // Step 1: west is walled, so south to (4, 3). Step 2: west is open again.
        #expect(level.tile(at: Int(record.minotaurAfterStep1)) == Tile(x: 4, y: 3))
        #expect(level.tile(at: Int(next.minotaur)) == Tile(x: 3, y: 3))
        #expect(record.minotaurBlockedSteps == 0)
    }

    @Test func neverMovesAway() throws {
        // Theseus directly south of a wall: the Minotaur is stuck forever.
        var board = openBoard
        board.edges.setWall(Edge(tile: Tile(x: 2, y: 4), side: .south), true)
        let level = CompiledLevel(board)
        let start = state(level, theseus: Tile(x: 2, y: 0), minotaur: Tile(x: 2, y: 4))
        #expect(level.minotaurStep(minotaur: level.tileIndex(Tile(x: 2, y: 4)), theseus: level.tileIndex(Tile(x: 2, y: 0))) == level.tileIndex(Tile(x: 2, y: 4)))
        // Waiting changes nothing, so it isn't a turn.
        #expect(level.step(start, .wait) == .noOp)
        // Moving east frees him to step east (toward Theseus's new column).
        let (next, record) = try turn(level.step(start, .east))
        #expect(level.tile(at: Int(next.minotaur)) == Tile(x: 3, y: 3))
        #expect(record.minotaurSteps == 2)
    }

    @Test func forfeitedStepsAreCounted() throws {
        // Walls west and south of the Minotaur: both closing moves blocked.
        var board = openBoard
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .west), true)
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .south), true)
        let level = CompiledLevel(board)
        let start = state(level, theseus: Tile(x: 0, y: 1), minotaur: Tile(x: 4, y: 4))
        #expect(level.minotaurReply(minotaur: Int(start.minotaur), theseus: Int(start.theseus)).blockedSteps == 2)
        let (_, record) = try turn(level.step(start, .north))
        #expect(record.minotaurSteps == 0)
        #expect(record.minotaurBlockedSteps == 2)
    }

    @Test func reevaluatesBetweenSteps() throws {
        // Step 1 aligns the Minotaur's column; step 2 must then go vertical.
        let start = state(level, theseus: Tile(x: 3, y: 1), minotaur: Tile(x: 4, y: 4))
        let (next, _) = try turn(level.step(start, .wait))
        #expect(level.tile(at: Int(next.minotaur)) == Tile(x: 3, y: 3))
    }

    @Test func captureOnStepOneEndsTheTurn() throws {
        let start = state(level, theseus: Tile(x: 1, y: 2), minotaur: Tile(x: 3, y: 2))
        let (next, record) = try turn(level.step(start, .east))
        #expect(record.status == .captured)
        #expect(record.minotaurSteps == 1)
        #expect(record.minotaurAfterStep2 == record.minotaurAfterStep1)
        #expect(next.theseus == next.minotaur)
        #expect(level.step(next, .wait) == .gameOver)
    }

    @Test func walkingIntoTheMinotaurIsCapture() throws {
        let start = state(level, theseus: Tile(x: 1, y: 2), minotaur: Tile(x: 2, y: 2))
        let (next, record) = try turn(level.step(start, .east))
        #expect(record.status == .captured)
        #expect(record.minotaurSteps == 0)
        #expect(next.minotaur == start.minotaur)
    }
}

struct TheseusTests {
    let level = CompiledLevel(openBoard)

    @Test func wallsAndBoundaryBlockWithoutATurn() {
        var board = openBoard
        board.edges.setWall(Edge(tile: Tile(x: 0, y: 0), side: .east), true)
        let walled = CompiledLevel(board)
        let start = walled.initialState
        #expect(walled.step(start, .east) == .blocked)
        #expect(walled.step(start, .west) == .blocked)
        #expect(walled.step(start, .south) == .blocked)
        if case .turn = walled.step(start, .north) {} else {
            Issue.record("North should be open")
        }
    }

    @Test func waitIsATurnWhenTheMinotaurMoves() throws {
        let (next, record) = try turn(level.step(level.initialState, .wait))
        #expect(record.action == .wait)
        #expect(next.theseus == level.initialState.theseus)
        #expect(next.minotaur != level.initialState.minotaur)
    }

    @Test func reachingTheExitAliveEscapes() throws {
        // The Minotaur is boxed in, so stepping onto the exit is safe.
        var board = openBoard
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .west), true)
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .south), true)
        let level = CompiledLevel(board)
        let start = state(level, theseus: Tile(x: 3, y: 0), minotaur: Tile(x: 4, y: 4))
        let (next, record) = try turn(level.step(start, .east))
        #expect(record.status == .escaped)
        #expect(level.status(of: next) == .escaped)
        #expect(level.step(next, .wait) == .gameOver)
    }

    @Test func reachingTheExitThenGettingCaughtIsALoss() throws {
        let start = state(level, theseus: Tile(x: 3, y: 0), minotaur: Tile(x: 4, y: 2))
        let (_, record) = try turn(level.step(start, .east))
        #expect(record.status == .captured)
    }

    @Test func theMinotaurMayStandOnTheExit() throws {
        let start = state(level, theseus: Tile(x: 4, y: 3), minotaur: Tile(x: 4, y: 0))
        #expect(level.status(of: start) == .ongoing)
        let (next, _) = try turn(level.step(start, .west))
        #expect(level.status(of: next) == .ongoing)
    }

    @Test func actionsMatchDirections() {
        for direction in Direction.allCases {
            #expect(Action(direction).direction == direction)
        }
        #expect(Action.wait.direction == nil)
    }
}

struct GameSessionTests {
    let level = CompiledLevel(openBoard)

    @Test func undoRedoAndTruncation() {
        var session = GameSession(level: level)
        #expect(session.perform(.north) != .blocked)
        #expect(session.perform(.north) != .blocked)
        #expect(session.turnsTaken == 2)
        let afterTwo = session.state
        #expect(session.undo() != nil)
        #expect(session.turnsTaken == 1)
        #expect(session.canRedo)
        #expect(session.redo() != nil)
        #expect(session.state == afterTwo)
        session.undo()
        session.perform(.east)
        #expect(!session.canRedo)
        #expect(session.states.count == 3)
        #expect(session.records.count == 2)
    }

    @Test func blockedAndNoOpActionsAreNotRecorded() {
        var session = GameSession(level: level)
        #expect(session.perform(.west) == .blocked)
        #expect(session.turnsTaken == 0)
        #expect(session.states.count == 1)
    }

    @Test func seekRewindAndReset() {
        var session = GameSession(level: level)
        session.perform(.north)
        session.perform(.north)
        session.perform(.north)
        session.seek(to: 1)
        #expect(session.turnsTaken == 1)
        session.seek(to: 99)
        #expect(session.turnsTaken == 3)
        session.rewind()
        #expect(session.state == level.initialState)
        #expect(session.canRedo)
        session.reset()
        #expect(!session.canRedo)
        #expect(session.states == [level.initialState])
    }

    @Test func moveCountAddsTheStepOutOnEscape() {
        var board = openBoard
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .west), true)
        board.edges.setWall(Edge(tile: Tile(x: 4, y: 4), side: .south), true)
        var session = GameSession(level: CompiledLevel(board))
        for _ in 0 ..< 4 {
            session.perform(.east)
        }
        #expect(session.status == .escaped)
        #expect(session.turnsTaken == 4)
        #expect(session.moveCount == 5)
        #expect(session.perform(.east) == .gameOver)
    }
}
