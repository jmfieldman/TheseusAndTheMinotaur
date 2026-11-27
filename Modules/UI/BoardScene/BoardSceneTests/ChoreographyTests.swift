//
//  ChoreographyTests.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import GameRules
import LevelModel
import LevelModelTestHelpers
import simd
import Testing

/// An open board: Theseus enters at (0, 0) through the west door, exits at
/// (4, 0) through the east door, the Minotaur starts at (4, 2), and a spike
/// trap sits at (1, 0).
private let stage = BoardStage(level: Level.ascii([
    "+-+-+-+-+-+",
    "|        M|",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|T S     E|",
    "+-+-+-+-+-+",
], entranceSide: .west, exitSide: .east))

private func index(_ x: Int, _ y: Int) -> Int {
    stage.compiled.tileIndex(Tile(x: x, y: y))
}

private func turn(_ state: GameState, _ action: Action) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = stage.compiled.step(state, action) else {
        throw ChoreographyTestError.notATurn
    }

    return (next, record)
}

private enum ChoreographyTestError: Error {
    case notATurn
}

struct BoardGeometryTests {
    @Test func northIsAwayFromTheCameraAndEastIsRight() {
        let geometry = BoardGeometry(width: 4, height: 3)
        #expect(geometry.center(x: 0, y: 0) == SIMD3(-1.5, 0, 1))
        #expect(geometry.center(x: 3, y: 2) == SIMD3(1.5, 0, -1))
        #expect(BoardGeometry.offset(.north) == SIMD3(0, 0, -1))
        #expect(BoardGeometry.offset(.east) == SIMD3(1, 0, 0))
    }

    @Test func outsideADoorIsOneTileBeyondIt() {
        let geometry = BoardGeometry(width: 4, height: 3)
        #expect(geometry.outside(Door(tile: Tile(x: 0, y: 0), side: .west)) == geometry.center(x: -1, y: 0))
        #expect(geometry.edgeCenter(Tile(x: 0, y: 0), side: .north) == SIMD3(-1.5, 0, 0.5))
    }
}

struct ChoreographyTests {
    @Test func introEndsAtTheInitialState() {
        let intro = Choreographer.intro(in: stage)
        let start = intro.pose(at: 0)
        let end = intro.pose(at: intro.duration)
        #expect(start.theseusTile == -1)
        #expect(start.minotaur.y > 1)
        #expect(end.theseus == stage.position(index(0, 0)))
        #expect(end.minotaur == stage.position(index(4, 2)))
        #expect(end.fate == .alive)
    }

    @Test func theseusMovesBeforeTheMinotaur() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let dance = Choreographer.turn(record, in: stage)
        let hop = try #require(dance.theseusMoves.first)
        let firstStep = try #require(dance.minotaurMoves.first)
        #expect(hop.end <= firstStep.start)
        #expect(dance.minotaurMoves.count == Int(record.minotaurSteps))
        let end = dance.pose(at: dance.duration)
        #expect(end.theseusTile == Int(record.theseusTo))
        #expect(end.minotaurTile == Int(record.minotaurAfterStep2))
    }

    @Test func spikesChangeAfterTheseusMoves() throws {
        // Step onto the spike, then off it: leaving raises it.
        let (onSpike, _) = try turn(stage.compiled.initialState, .east)
        let (_, record) = try turn(onSpike, .west)
        #expect(record.spikeAfter == Int16(index(1, 0)))
        let dance = Choreographer.turn(record, in: stage)
        #expect(dance.pose(at: 0).raisedSpike == Int(record.spikeBefore))
        #expect(dance.pose(at: dance.spikeTime + 0.001).raisedSpike == index(1, 0))
    }

    @Test func undoPlaysTheTurnBackward() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let dance = Choreographer.turn(record, in: stage)
        let undo = dance.reversed()
        #expect(undo.pose(at: 0) == dance.pose(at: dance.duration))
        #expect(undo.pose(at: undo.duration) == dance.pose(at: 0))
    }

    @Test func aCaptureEndsWithTheDeath() throws {
        // Walking east lets the Minotaur come down column 2 onto Theseus.
        var state = stage.compiled.initialState
        var record: TurnRecord?
        for _ in 0 ..< 4 where stage.compiled.status(of: state) == .ongoing {
            (state, record) = try turn(state, .east)
        }
        let last = try #require(record)
        #expect(last.status == .captured)
        let dance = Choreographer.turn(last, in: stage)
        #expect(dance.fate == .captured)
        #expect(dance.pose(at: dance.duration).fateProgress == 1)
        #expect(dance.pose(at: 0).fate == .alive)
    }

    @Test func escapingWalksOutThroughTheExit() throws {
        // A level where the Minotaur is walled into a pocket and can't follow.
        let escape = BoardStage(level: Level.ascii([
            "+-+-+-+",
            "|   |M|",
            "+ + +-+",
            "|T   E|",
            "+-+-+-+",
        ], entranceSide: .west, exitSide: .east))
        var state = escape.compiled.initialState
        var last: TurnRecord?
        for _ in 0 ..< 2 {
            guard case let .turn(next, record) = escape.compiled.step(state, .east) else {
                Issue.record("Expected a turn")
                return
            }

            state = next
            last = record
        }
        let record = try #require(last)
        #expect(record.status == .escaped)
        let dance = Choreographer.turn(record, in: escape)
        let end = dance.pose(at: dance.duration)
        #expect(end.fate == .escaped)
        #expect(end.theseusTile == -1)
        #expect(end.theseus == escape.geometry.outside(escape.level.exit))
        let still = Choreographer.still(state, in: escape).pose(at: 0)
        #expect(still.theseus == end.theseus)
    }

    @Test func aBumpReturnsHome() {
        let state = stage.compiled.initialState
        let bump = Choreographer.bump(state, toward: .south, in: stage)
        #expect(bump.pose(at: bump.duration).theseus == stage.position(Int(state.theseus)))
        #expect(bump.pose(at: 0.07).theseus.z > stage.position(Int(state.theseus)).z)
    }
}
