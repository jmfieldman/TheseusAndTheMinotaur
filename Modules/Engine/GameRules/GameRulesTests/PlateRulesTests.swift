//
//  PlateRulesTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import Testing

/// Weight plates (`docs/features/weight-plate.md`): down while occupied,
/// flipping linked edges, re-read before every movement.
private func level(_ art: [String], links: [(plate: Tile, edge: Edge)]) -> CompiledLevel {
    var level = Level.ascii(art)
    for link in links {
        level.features.setLink(link.edge, to: link.plate)
    }
    return CompiledLevel(level)
}

private func index(_ level: CompiledLevel, _ x: Int, _ y: Int) -> UInt8 {
    UInt8(level.tileIndex(Tile(x: x, y: y)))
}

private func turn(_ result: StepResult) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = result else {
        Issue.record("Expected a turn, got \(result)")
        throw PlateTestError.notATurn
    }

    return (next, record)
}

private enum PlateTestError: Error {
    case notATurn
}

struct PlateRulesTests {
    /// A door (a wall at rest) on the east side of the plate's own tile.
    /// The Minotaur is boxed into the top-right corner.
    private let doorOnPlate = level([
        "+-+-+-+-+-+",
        "|       |M|",
        "+ + + + +-+",
        "|T P|    E|",
        "+-+-+-+-+-+",
    ], links: [(Tile(x: 1, y: 0), Edge(tile: Tile(x: 1, y: 0), side: .east))])

    @Test func compiledLevelKnowsItsPlates() {
        #expect(doorOnPlate.hasPlates)
        #expect(doorOnPlate.isPlate(Int(index(doorOnPlate, 1, 0))))
        #expect(!doorOnPlate.isPlate(Int(index(doorOnPlate, 2, 0))))
        #expect(!CompiledLevel(Level.random(width: 5, height: 5, density: 0.2, seed: 1)).hasPlates)
    }

    @Test func standingOnThePlateOpensItsDoor() throws {
        let level = doorOnPlate
        let start = GameState(theseus: index(level, 1, 0), minotaur: index(level, 4, 1))
        let (through, _) = try turn(level.step(start, .east))
        #expect(through.theseus == index(level, 2, 0))
    }

    @Test func steppingOffClosesTheDoorBehind() {
        let level = doorOnPlate
        // From the far side, with nobody on the plate, the door is shut.
        let state = GameState(theseus: index(level, 2, 0), minotaur: index(level, 4, 1))
        #expect(level.step(state, .west) == .blocked)
    }

    @Test func theMinotaurHoldsADoorOpenForTheseus() throws {
        // Plate at (3,1) opens the wall between (1,0) and (2,0).
        let level = level([
            "+-+-+-+-+-+",
            "|M     P  |",
            "+-+-+ +-+-+",
            "|T  |    E|",
            "+-+-+-+-+-+",
        ], links: [(Tile(x: 3, y: 1), Edge(tile: Tile(x: 1, y: 0), side: .east))])
        let free = GameState(theseus: index(level, 1, 0), minotaur: index(level, 0, 1))
        #expect(level.step(free, .east) == .blocked)
        let held = GameState(theseus: index(level, 1, 0), minotaur: index(level, 3, 1))
        let (through, _) = try turn(level.step(held, .east))
        #expect(through.theseus == index(level, 2, 0))
    }

    @Test func doorsReactBetweenTheMinotaursSteps() throws {
        // He steps onto the plate at (1,1); its door (east of the plate)
        // opens at once, so his second step goes through.
        let level = level([
            "+-+-+-+-+-+",
            "|M P|    T|",
            "+-+-+-+-+ +",
            "|E        |",
            "+-+-+-+-+-+",
        ], links: [(Tile(x: 1, y: 1), Edge(tile: Tile(x: 1, y: 1), side: .east))])
        let start = GameState(theseus: index(level, 4, 1), minotaur: index(level, 0, 1))
        let (next, record) = try turn(level.step(start, .wait))
        #expect(next.minotaur == index(level, 2, 1))
        #expect(record.minotaurAfterStep1 == index(level, 1, 1))
        #expect(record.minotaurPlateSteps == 1)
    }

    @Test func aGateClosesWhileThePlateIsDown() throws {
        // An open edge between (1,0) and (2,0), linked to the plate at (0,0):
        // with Theseus on the plate it closes in the Minotaur's face.
        let level = level([
            "+-+-+-+-+-+",
            "|T       E|",
            "+ + + + + +",
            "|P     M  |",
            "+-+-+-+-+-+",
        ], links: [(Tile(x: 0, y: 0), Edge(tile: Tile(x: 1, y: 0), side: .east))])
        let start = GameState(theseus: index(level, 0, 0), minotaur: index(level, 3, 0))
        let (next, record) = try turn(level.step(start, .wait))
        #expect(next.minotaur == index(level, 2, 0))
        #expect(record.minotaurPlateSteps == 1)
        #expect(record.minotaurBlockedSteps == 1)
    }

    @Test func plateWallsMatchTheMaskQuery() {
        let level = doorOnPlate
        let plate = Int(index(level, 1, 0))
        let elsewhere = Int(index(level, 0, 0))
        let boxed = Int(index(level, 4, 1))
        #expect(level.wallMask(plate, theseus: elsewhere, minotaur: boxed) & Direction.east.bit != 0)
        #expect(level.wallMask(plate, theseus: plate, minotaur: boxed) & Direction.east.bit == 0)
        #expect(level.wallMask(plate, theseus: elsewhere, minotaur: plate) & Direction.east.bit == 0)
    }
}
