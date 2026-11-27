//
//  MedusaRulesTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import Testing

/// Medusa faces (`docs/features/medusa-wall.md`): stepping toward a face
/// that sees Theseus turns him to stone.
private func level(_ art: [String], faces: [MedusaFace], links: [(plate: Tile, edge: Edge)] = []) -> CompiledLevel {
    var level = Level.ascii(art)
    for link in links {
        level.features.setLink(link.edge, to: link.plate)
    }
    for face in faces {
        level.features.setMedusa(face, true)
    }
    return CompiledLevel(level)
}

private func index(_ level: CompiledLevel, _ x: Int, _ y: Int) -> UInt8 {
    UInt8(level.tileIndex(Tile(x: x, y: y)))
}

private func turn(_ result: StepResult) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = result else {
        Issue.record("Expected a turn, got \(result)")
        throw MedusaTestError.notATurn
    }

    return (next, record)
}

private enum MedusaTestError: Error {
    case notATurn
}

struct MedusaRulesTests {
    /// A face on the outer east wall of (4,0), looking west along the
    /// bottom row. The Minotaur is boxed into the top-right corner.
    private let row = level([
        "+-+-+-+-+-+",
        "|E      |M|",
        "+ + + + +-+",
        "|T        |",
        "+-+-+-+-+-+",
    ], faces: [MedusaFace(tile: Tile(x: 4, y: 0), side: .east)])

    @Test func steppingTowardAFaceThatSeesHimIsStone() throws {
        let start = GameState(theseus: index(row, 1, 0), minotaur: index(row, 4, 1))
        let (stone, record) = try turn(row.step(start, .east))
        #expect(record.status == .petrified)
        #expect(stone.isPetrified)
        #expect(stone.theseus == start.theseus)
        #expect(row.status(of: stone) == .petrified)
        #expect(GameStatus.petrified.isLoss)
        #expect(row.step(stone, .north) == .gameOver)
    }

    @Test func sidewaysAwayAndWaitingAreSafe() {
        let start = GameState(theseus: index(row, 1, 0), minotaur: index(row, 4, 1))
        for action in [Action.west, .north, .wait] {
            if case let .turn(next, record) = row.step(start, action) {
                #expect(record.status != .petrified, "\(action)")
                #expect(!next.isPetrified)
            }
        }
    }

    @Test func outOfSightIsSafe() throws {
        // Row 1 has no face; moving east there is fine.
        let start = GameState(theseus: index(row, 1, 1), minotaur: index(row, 4, 1))
        let (next, _) = try turn(row.step(start, .east))
        #expect(next.theseus == index(row, 2, 1))
    }

    @Test func aWallBlocksTheGaze() throws {
        let walled = level([
            "+-+-+-+-+-+",
            "|E      |M|",
            "+ + + + +-+",
            "|T  |     |",
            "+-+-+-+-+-+",
        ], faces: [MedusaFace(tile: Tile(x: 4, y: 0), side: .east)])
        let start = GameState(theseus: index(walled, 0, 0), minotaur: index(walled, 4, 1))
        let (next, _) = try turn(walled.step(start, .east))
        #expect(!next.isPetrified)
    }

    @Test func theMinotaursBodyBlocksTheGaze() {
        let open = level([
            "+-+-+-+-+-+",
            "|E       M|",
            "+ + + + + +",
            "|T        |",
            "+-+-+-+-+-+",
        ], faces: [MedusaFace(tile: Tile(x: 4, y: 0), side: .east)])
        let shielded = GameState(theseus: index(open, 0, 0), minotaur: index(open, 3, 0))
        #expect(open.petrifyingFace(theseus: Int(shielded.theseus), direction: .east, minotaur: Int(shielded.minotaur)) < 0)
        let exposed = GameState(theseus: index(open, 0, 0), minotaur: index(open, 3, 1))
        #expect(open.petrifyingFace(theseus: Int(exposed.theseus), direction: .east, minotaur: Int(exposed.minotaur)) >= 0)
    }

    @Test func aFaceRightAheadOnlyBlocks() {
        // Adjacent to the face, the wall itself blocks the move: no turn.
        let start = GameState(theseus: index(row, 4, 0), minotaur: index(row, 4, 1))
        #expect(row.step(start, .east) == .blocked)
    }

    @Test func anOpenedPlateDoorLetsTheGazeThrough() throws {
        // A door between (2,0) and (3,0), opened while the Minotaur stands on
        // the plate at (1,1). The face is on the outer east wall.
        let gated = level([
            "+-+-+-+-+-+",
            "|E P    |M|",
            "+ + + + +-+",
            "|T    |   |",
            "+-+-+-+-+-+",
        ], faces: [MedusaFace(tile: Tile(x: 4, y: 0), side: .east)], links: [(Tile(x: 1, y: 1), Edge(tile: Tile(x: 2, y: 0), side: .east))])
        let closed = GameState(theseus: index(gated, 0, 0), minotaur: index(gated, 4, 1))
        let (safe, _) = try turn(gated.step(closed, .east))
        #expect(!safe.isPetrified)
        let open = GameState(theseus: index(gated, 0, 0), minotaur: index(gated, 1, 1))
        let (stone, _) = try turn(gated.step(open, .east))
        #expect(stone.isPetrified)
    }

    @Test func theMinotaurIsImmune() throws {
        // He walks east toward the face along the bottom row.
        let start = GameState(theseus: index(row, 3, 1), minotaur: index(row, 0, 0))
        let (next, _) = try turn(row.step(start, .wait))
        #expect(next.minotaur == index(row, 2, 0))
    }
}
