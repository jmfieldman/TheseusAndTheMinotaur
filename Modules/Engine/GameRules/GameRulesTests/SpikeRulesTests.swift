//
//  SpikeRulesTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import Testing

/// A bottom lane with two spike traps at (1, 0) and (2, 0), and the Minotaur
/// boxed into the top-right corner so he never interferes.
private let lane = CompiledLevel(Level.ascii([
    "+-+-+-+-+-+",
    "|       |M|",
    "+ + + + +-+",
    "|         |",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|T S S   E|",
    "+-+-+-+-+-+",
]))

/// An open board with one spike trap at (2, 2).
private let open = CompiledLevel(Level.ascii([
    "+-+-+-+-+-+",
    "|         |",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|    S    |",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|T     M E|",
    "+-+-+-+-+-+",
]))

private func tile(_ level: CompiledLevel, _ x: Int, _ y: Int) -> Int {
    level.tileIndex(Tile(x: x, y: y))
}

private func turn(_ result: StepResult) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = result else {
        Issue.record("Expected a turn, got \(result)")
        throw SpikeTestError.notATurn
    }

    return (next, record)
}

private enum SpikeTestError: Error {
    case notATurn
}

struct SpikeRulesTests {
    @Test func compiledLevelKnowsItsSpikes() {
        #expect(lane.hasSpikes)
        #expect(lane.isSpike(tile(lane, 1, 0)))
        #expect(lane.isSpike(tile(lane, 2, 0)))
        #expect(!lane.isSpike(tile(lane, 3, 0)))
        #expect(!CompiledLevel(Level.random(width: 5, height: 5, density: 0.2, seed: 1)).hasSpikes)
    }

    @Test func steppingOntoSpikesIsSafe() throws {
        let (onSpike, record) = try turn(lane.step(lane.initialState, .east))
        #expect(Int(onSpike.theseus) == tile(lane, 1, 0))
        #expect(onSpike.raisedSpike == -1)
        #expect(record.spikeAfter == -1)
        #expect(lane.status(of: onSpike) == .ongoing)
    }

    @Test func leavingRaisesSpikesForExactlyOneTurn() throws {
        var state = lane.initialState
        (state, _) = try turn(lane.step(state, .east)) // onto (1,0)
        (state, _) = try turn(lane.step(state, .north)) // leave (1,0) north
        #expect(Int(state.raisedSpike) == tile(lane, 1, 0))
        let (after, record) = try turn(lane.step(state, .north))
        #expect(record.spikeBefore == Int16(tile(lane, 1, 0)))
        #expect(after.raisedSpike == -1)
    }

    @Test func walkingOntoRaisedSpikesIsFatal() throws {
        var state = lane.initialState
        (state, _) = try turn(lane.step(state, .east)) // onto (1,0)
        (state, _) = try turn(lane.step(state, .north)) // leave; (1,0) rises
        let (dead, record) = try turn(lane.step(state, .south))
        #expect(record.status == .impaled)
        #expect(Int(dead.theseus) == tile(lane, 1, 0))
        #expect(lane.status(of: dead) == .impaled)
        // A turn later the spikes are down and the tile is open again.
        let (waited, _) = try turn(lane.step(state, .north))
        #expect(waited.raisedSpike == -1)
    }

    @Test func waitingOnSpikesIsFatal() throws {
        var state = lane.initialState
        (state, _) = try turn(lane.step(state, .east)) // onto (1,0)
        let (dead, record) = try turn(lane.step(state, .wait))
        #expect(record.status == .impaled)
        #expect(lane.status(of: dead) == .impaled)
        #expect(GameStatus.impaled.isLoss)
        #expect(lane.step(dead, .east) == .gameOver)
    }

    @Test func spikeToSpikeRaisesOnlyTheTileLeft() throws {
        var state = lane.initialState
        (state, _) = try turn(lane.step(state, .east)) // onto (1,0)
        (state, _) = try turn(lane.step(state, .east)) // onto (2,0); (1,0) rises
        #expect(Int(state.raisedSpike) == tile(lane, 1, 0))
        #expect(lane.status(of: state) == .ongoing)
        (state, _) = try turn(lane.step(state, .east)) // onto (3,0); (2,0) rises, (1,0) drops
        #expect(Int(state.raisedSpike) == tile(lane, 2, 0))
    }

    @Test func droppingSpikesMakesWaitingATurn() throws {
        var state = lane.initialState
        (state, _) = try turn(lane.step(state, .east))
        (state, _) = try turn(lane.step(state, .north)) // (1,0) up; Minotaur is boxed in
        // Waiting lowers the spike, so the state changes and it's a real turn.
        let (lowered, _) = try turn(lane.step(state, .wait))
        #expect(lowered.raisedSpike == -1)
        // Waiting again changes nothing.
        #expect(lane.step(lowered, .wait) == .noOp)
    }

    @Test func raisedSpikesBlockTheMinotaur() throws {
        let start = GameState(theseus: UInt8(tile(open, 2, 2)), minotaur: UInt8(tile(open, 4, 2)))
        let (next, record) = try turn(open.step(start, .west))
        // Step 1 west to (3,2); step 2 would be the raised spike at (2,2).
        #expect(Int(next.raisedSpike) == tile(open, 2, 2))
        #expect(Int(next.minotaur) == tile(open, 3, 2))
        #expect(record.minotaurSteps == 1)
        #expect(record.minotaurBlockedSteps == 1)
        #expect(record.minotaurSpikeBlocks == 1)
    }

    @Test func spikesOutOfTheWayDontCount() throws {
        // Theseus leaves (2,2) for (1,2); the Minotaur's path along row 3
        // never touches the raised spike, so no spike block is recorded.
        let start = GameState(theseus: UInt8(tile(open, 2, 2)), minotaur: UInt8(tile(open, 3, 3)))
        let (next, record) = try turn(open.step(start, .west))
        // Step 1: west to (2,3). Step 2: west to (1,3) (spike not in the way).
        #expect(Int(next.minotaur) == tile(open, 1, 3))
        #expect(record.minotaurSpikeBlocks == 0)
    }

    @Test func theMinotaurNeverTriggersSpikes() throws {
        // Theseus in the far corner pulls the Minotaur across the spike tile.
        let start = GameState(theseus: UInt8(tile(open, 0, 2)), minotaur: UInt8(tile(open, 3, 2)))
        let (next, _) = try turn(open.step(start, .wait))
        #expect(Int(next.minotaur) == tile(open, 1, 2))
        #expect(next.raisedSpike == -1)
    }
}
