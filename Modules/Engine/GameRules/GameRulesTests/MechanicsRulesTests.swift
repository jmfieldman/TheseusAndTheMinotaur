//
//  MechanicsRulesTests.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelModelTestHelpers
import Testing

private func tile(_ level: CompiledLevel, _ x: Int, _ y: Int) -> Int {
    level.tileIndex(Tile(x: x, y: y))
}

private func turn(_ result: StepResult) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = result else {
        Issue.record("Expected a turn, got \(result)")
        throw MechanicsTestError.notATurn
    }

    return (next, record)
}

private enum MechanicsTestError: Error {
    case notATurn
}

/// Compiles `level`, expecting it to be valid and to use the mechanics path.
private func compile(_ level: Level, sourceLocation: SourceLocation = #_sourceLocation) -> CompiledLevel {
    #expect(level.issues.isEmpty, "\(level.issues)", sourceLocation: sourceLocation)
    let compiled = CompiledLevel(level)
    #expect(compiled.mechanics != nil, sourceLocation: sourceLocation)
    return compiled
}

/// A four-row board: `bottom` is the bottom row; the Minotaur is sealed in
/// the top-right corner.
private func lane(_ bottom: String, width: Int = 5) -> Level {
    Level.ascii([
        "+" + String(repeating: "-+", count: width),
        "|" + String(repeating: " ", count: 2 * width - 1) + "|",
        "+" + String(repeating: " +", count: width),
        "|" + String(repeating: " ", count: 2 * width - 3) + "|M|",
        "+" + String(repeating: " +", count: width - 1) + "-+",
        "|" + String(repeating: " ", count: 2 * width - 1) + "|",
        "+" + String(repeating: " +", count: width),
        bottom,
        "+" + String(repeating: "-+", count: width),
    ])
}

@Suite(.timeLimit(.minutes(1)))
struct MechanicsRulesTests {
    // MARK: Pits

    @Test func pitsBlockTheseus() {
        let level = compile(lane("|T O     E|"))
        #expect(level.step(level.initialState, .east) == .blocked)
    }

    @Test func pitsBlockTheMinotaur() throws {
        let level = compile(Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|        E|",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|T   O M  |",
            "+-+-+-+-+-+",
        ]))
        let (next, record) = try turn(level.step(level.initialState, .north))
        // West is a pit, so he goes north, then west.
        #expect(Int(record.minotaurAfterStep1) == tile(level, 3, 1))
        #expect(Int(next.minotaur) == tile(level, 2, 1))
    }

    // MARK: Crumbling floor

    @Test func crumblingFloorCollapsesWhenTheseusLeaves() throws {
        let level = compile(lane("|T C     E|"))
        var state = level.initialState
        (state, _) = try turn(level.step(state, .east))
        #expect(!level.isChasm(tile(level, 1, 0), mech: state.mech))
        let record: TurnRecord
        (state, record) = try turn(level.step(state, .east))
        #expect(level.isChasm(tile(level, 1, 0), mech: state.mech))
        #expect(record.events.contains(.crumbled(tile: UInt8(tile(level, 1, 0)))))
        #expect(level.step(state, .west) == .blocked)
    }

    @Test func waitingOnCrumblingFloorIsFatal() throws {
        let level = compile(lane("|T C     E|"))
        var state = level.initialState
        (state, _) = try turn(level.step(state, .east))
        let (dead, record) = try turn(level.step(state, .wait))
        #expect(record.status == .fell)
        #expect(level.status(of: dead) == .fell)
    }

    @Test func theMinotaurWalksOnCrumblingFloor() throws {
        let level = compile(Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|        E|",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|T   C M  |",
            "+-+-+-+-+-+",
        ]))
        let (next, record) = try turn(level.step(level.initialState, .north))
        #expect(Int(record.minotaurAfterStep1) == tile(level, 2, 0))
        #expect(Int(next.minotaur) == tile(level, 1, 0))
        #expect(!level.isChasm(tile(level, 2, 0), mech: next.mech))
    }

    // MARK: Ice

    @Test func iceSlidesTheseusToTheFirstPlainTile() throws {
        let level = compile(lane("|T I I I   E|", width: 6))
        let (next, record) = try turn(level.step(level.initialState, .east))
        #expect(Int(next.theseus) == tile(level, 4, 0))
        #expect(record.theseusMoves.map(\.kind) == [.step, .slide, .slide, .slide])
    }

    @Test func iceSlideStopsAtAWall() throws {
        let level = compile(lane("|T I I|I   E|", width: 6))
        let (next, _) = try turn(level.step(level.initialState, .east))
        #expect(Int(next.theseus) == tile(level, 2, 0))
    }

    @Test func slidingIntoTheMinotaurIsFatal() throws {
        let level = compile(Level.ascii([
            "+-+-+-+-+-+-+",
            "|           |",
            "+ + + + + + +",
            "|          E|",
            "+ + + + + + +",
            "|           |",
            "+ + + + + + +",
            "|T I I M    |",
            "+-+-+-+-+-+-+",
        ]))
        let (_, record) = try turn(level.step(level.initialState, .east))
        #expect(record.status == .captured)
    }

    // MARK: Conveyors

    @Test func conveyorPushesTheseus() throws {
        let level = compile(lane("|T >     E|"))
        let (next, record) = try turn(level.step(level.initialState, .east))
        #expect(Int(next.theseus) == tile(level, 2, 0))
        #expect(record.theseusMoves.map(\.kind) == [.step, .conveyor])
    }

    @Test func conveyorPushingActorsTogetherIsFatal() throws {
        let level = compile(Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|        E|",
            "+ + + + + +",
            "|         |",
            "+-+-+ + + +",
            "|T > M|   |",
            "+-+-+-+-+-+",
        ]))
        let (_, record) = try turn(level.step(level.initialState, .east))
        #expect(record.status == .captured)
    }

    @Test func conveyorPushesTheMinotaurBeforeHisSteps() throws {
        var authored = Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|        E|",
            "+ + + + + +",
            "|      M  |",
            "+ + + + + +",
            "|T        |",
            "+-+-+-+-+-+",
        ])
        authored.features.setConveyor(Tile(x: 3, y: 1), .south)
        let level = compile(authored)
        let (next, record) = try turn(level.step(level.initialState, .wait))
        #expect(record.minotaurMoves.first == ActorMove(tile: UInt8(tile(level, 3, 0)), kind: .conveyor))
        #expect(Int(next.minotaur) == tile(level, 1, 0))
    }

    // MARK: Teleporters

    @Test func theseusTeleports() throws {
        let level = compile(lane("|T 1     E|").withTeleporterPartner(at: Tile(x: 3, y: 1), for: Tile(x: 1, y: 0)))
        let (next, record) = try turn(level.step(level.initialState, .east))
        #expect(Int(next.theseus) == tile(level, 3, 1))
        #expect(record.theseusMoves.map(\.kind) == [.step, .teleport])
    }

    @Test func theMinotaurTeleports() throws {
        let level = compile(Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|  1     E|",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|T     1 M|",
            "+-+-+-+-+-+",
        ]))
        let (next, record) = try turn(level.step(level.initialState, .wait))
        #expect(record.minotaurMoves.map(\.kind) == [.step, .teleport, .step])
        #expect(Int(next.minotaur) == tile(level, 0, 2))
    }

    @Test func teleportingOntoTheMinotaurIsFatal() throws {
        var ascii = lane("|T 1     E|").withTeleporterPartner(at: Tile(x: 1, y: 2), for: Tile(x: 1, y: 0))
        ascii.minotaurStart = Tile(x: 1, y: 2)
        let level = compile(ascii)
        let (_, record) = try turn(level.step(level.initialState, .east))
        #expect(record.status == .captured)
    }

    // MARK: Toggle plates

    @Test func togglePlatesSetTheirEdgesOneWay() throws {
        var authored = lane("|T A   B E|")
        let door = Edge(tile: Tile(x: 2, y: 1), side: .east)
        authored.edges.setWall(door, true)
        authored.features.mechanisms.toggleLinks = [ToggleLink(group: 0, edge: door, wallWhenA: false)]
        let level = compile(authored)
        let doorTile = tile(level, 2, 1)
        func isWall(_ state: GameState) -> Bool {
            level.liveMask(doorTile, theseus: Int(state.theseus), minotaur: Int(state.minotaur), mech: state.mech) & Direction.east.bit != 0
        }
        var state = level.initialState
        #expect(isWall(state))
        var record: TurnRecord
        (state, record) = try turn(level.step(state, .east)) // onto A: opens
        #expect(!isWall(state))
        #expect(record.events.contains(.togglePressed(group: 0, role: 0)))
        (state, _) = try turn(level.step(state, .east))
        (state, _) = try turn(level.step(state, .east)) // onto B: closes
        #expect(isWall(state))
        (state, _) = try turn(level.step(state, .west))
        (state, record) = try turn(level.step(state, .east)) // B again: nothing new
        #expect(record.events.isEmpty)
        #expect(isWall(state))
    }

    @Test func theMinotaurPressesTogglePlates() throws {
        var authored = Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|        E|",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|T     A M|",
            "+-+-+-+-+-+",
        ])
        let door = Edge(tile: Tile(x: 0, y: 1), side: .east)
        authored.features.mechanisms.toggleLinks = [ToggleLink(group: 0, edge: door, wallWhenA: true)]
        let level = compile(authored)
        let (next, record) = try turn(level.step(level.initialState, .north))
        #expect(record.events.contains(.togglePressed(group: 0, role: 0)))
        #expect(level.liveMask(tile(level, 0, 1), theseus: Int(next.theseus), minotaur: Int(next.minotaur), mech: next.mech) & Direction.east.bit != 0)
    }

    // MARK: Locking gates

    @Test func lockingGateLocksBehindTheseus() throws {
        var authored = lane("|T       E|")
        authored.features.mechanisms.gates = [EdgeRecord(Edge(tile: Tile(x: 1, y: 0), side: .east))]
        let level = compile(authored)
        var state = level.initialState
        var record: TurnRecord
        (state, _) = try turn(level.step(state, .east))
        (state, record) = try turn(level.step(state, .east))
        #expect(record.events.contains(.gateLocked(gate: 0)))
        #expect(level.step(state, .west) == .blocked)
    }

    // MARK: Groove boxes

    private func grooveLane() -> Level {
        var authored = lane("|T         E|", width: 6)
        authored.features.mechanisms.grooves = [Groove(start: Tile(x: 1, y: 0), direction: .east, length: 3, box: 0)]
        return authored
    }

    @Test func theseusPushesABoxAlongItsGroove() throws {
        let level = compile(grooveLane())
        var state = level.initialState
        var record: TurnRecord
        (state, record) = try turn(level.step(state, .east))
        #expect(Int(state.theseus) == tile(level, 1, 0))
        #expect(level.hasBox(tile(level, 2, 0), mech: state.mech))
        #expect(record.events.contains(.boxMoved(groove: 0, from: UInt8(tile(level, 1, 0)), to: UInt8(tile(level, 2, 0)))))
        (state, _) = try turn(level.step(state, .east))
        // At the end of the groove the box can't go further.
        #expect(level.step(state, .east) == .blocked)
    }

    @Test func boxesCantBePushedOffAxis() throws {
        let level = compile(grooveLane())
        var state = level.initialState
        (state, _) = try turn(level.step(state, .north))
        (state, _) = try turn(level.step(state, .east)) // (1,1), above the box
        #expect(level.step(state, .south) == .blocked)
    }

    @Test func boxesCantBePushedIntoTheMinotaur() {
        let level = compile(grooveLane())
        var state = level.initialState
        state.minotaur = UInt8(tile(level, 2, 0))
        #expect(level.step(state, .east) == .blocked)
    }

    @Test func boxesBlockTheMinotaur() throws {
        var authored = Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|        E|",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|T     M  |",
            "+-+-+-+-+-+",
        ])
        authored.features.mechanisms.grooves = [Groove(start: Tile(x: 1, y: 0), direction: .east, length: 2, box: 1)]
        let level = compile(authored)
        let (_, record) = try turn(level.step(level.initialState, .north))
        #expect(Int(record.minotaurAfterStep1) == tile(level, 3, 1))
    }

    @Test func boxesHoldWeightPlatesDown() throws {
        var authored = grooveLane()
        let plate = Tile(x: 2, y: 0)
        authored.features[plate] = .plate
        let door = Edge(tile: Tile(x: 4, y: 1), side: .east)
        authored.edges.setWall(door, true)
        authored.features.setLink(door, to: plate)
        let level = compile(authored)
        let (state, _) = try turn(level.step(level.initialState, .east))
        let mask = level.liveMask(tile(level, 4, 1), theseus: Int(state.theseus), minotaur: Int(state.minotaur), mech: state.mech)
        #expect(mask & Direction.east.bit == 0)
    }

    // MARK: Manual turnstiles

    private func turnstileLevel() -> Level {
        var authored = Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|       |M|",
            "+ + + + +-+",
            "|T        |",
            "+ + + + + +",
            "|        E|",
            "+-+-+-+-+-+",
        ])
        authored.features.mechanisms.turnstiles = [Turnstile(pivot: Junction(x: 2, y: 1), arms: Direction.north.bit)]
        return authored
    }

    @Test func pushingATurnstileTurnsItsArmsAndTheseusWalksThrough() throws {
        let level = compile(turnstileLevel())
        var state = level.initialState
        (state, _) = try turn(level.step(state, .east)) // to (1,1), NW of the pivot
        let record: TurnRecord
        (state, record) = try turn(level.step(state, .east)) // push the north arm clockwise
        #expect(Int(state.theseus) == tile(level, 2, 1)) // he follows it into NE
        #expect(record.events.contains(.turnstileTurned(turnstile: 0, clockwise: true, arms: Direction.east.bit)))
        #expect(record.theseusMoves.map(\.kind) == [.step])
        // The arm is now behind him on his south side.
        #expect(level.step(state, .south) != .blocked)
    }

    @Test func anArmMaySweepInBehindTheseus() throws {
        var authored = turnstileLevel()
        authored.features.mechanisms.turnstiles[0].arms = Direction.north.bit | Direction.west.bit
        let level = compile(authored)
        var state = level.initialState
        state.theseus = UInt8(tile(level, 1, 1)) // NW
        let record: TurnRecord
        // Clockwise: the north arm sweeps NE ahead of him, the west arm sweeps NW behind him.
        (state, record) = try turn(level.step(state, .east))
        #expect(Int(state.theseus) == tile(level, 2, 1))
        #expect(record.events.contains(.turnstileTurned(turnstile: 0, clockwise: true, arms: Direction.north.bit | Direction.east.bit)))
    }

    @Test func turnstilesWontSweepThroughTheMinotaur() {
        let level = compile(turnstileLevel())
        var state = level.initialState
        state.theseus = UInt8(tile(level, 1, 1))
        state.minotaur = UInt8(tile(level, 2, 1)) // NE, the quadrant the arm sweeps
        #expect(level.step(state, .east) == .blocked)
    }

    // MARK: Auto-turnstiles

    @Test func autoTurnstilesCarryActorsAndTheirWalls() throws {
        var authored = Level.ascii([
            "+-+-+-+-+-+",
            "|        E|",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|         |",
            "+ + + + + +",
            "|       |M|",
            "+ + + + +-+",
            "|T        |",
            "+-+-+-+-+-+",
        ])
        // Pivot (2,3): NW (1,3), NE (2,3), SE (2,2), SW (1,2). A wall on NW's north side.
        authored.edges.setWall(Edge(tile: Tile(x: 1, y: 3), side: .north), true)
        authored.features.mechanisms.rotors = [Rotor(pivot: Junction(x: 2, y: 3), clockwise: true)]
        let level = compile(authored)
        var state = level.initialState
        state.theseus = UInt8(tile(level, 1, 2)) // SW
        let (next, record) = try turn(level.step(state, .wait))
        #expect(Int(next.theseus) == tile(level, 1, 3)) // carried to NW
        #expect(record.theseusMoves.map(\.kind) == [.carried])
        // NW's north wall turned to NE's east side.
        let ne = tile(level, 2, 3)
        #expect(level.liveMask(ne, theseus: Int(next.theseus), minotaur: Int(next.minotaur), mech: next.mech) & Direction.east.bit != 0)
        #expect(level.liveMask(tile(level, 1, 3), theseus: Int(next.theseus), minotaur: Int(next.minotaur), mech: next.mech) & Direction.north.bit == 0)
    }

    // MARK: Moving floors

    private func floorLevel() -> Level {
        var authored = Level.ascii([
            "+-+-+-+-+-+",
            "|         |",
            "+ + + + + +",
            "|       |M|",
            "+ + + + +-+",
            "|         |",
            "+ + + + + +",
            "|T       E|",
            "+-+-+-+-+-+",
        ])
        let path = [Tile(x: 1, y: 1), Tile(x: 2, y: 1), Tile(x: 3, y: 1)]
        for tile in path {
            authored.features[tile] = .pit
        }
        authored.features.mechanisms.movingFloors = [MovingFloor(path: path, loops: false, start: 0)]
        return authored
    }

    @Test func theseusRidesAMovingFloor() throws {
        let level = compile(floorLevel())
        var state = level.initialState
        (state, _) = try turn(level.step(state, .east)) // (1,0); the floor moves to (2,1)
        // The floor isn't above him now: the chasm blocks.
        #expect(level.step(state, .north) == .blocked)
        (state, _) = try turn(level.step(state, .wait)) // floor to (3,1)
        (state, _) = try turn(level.step(state, .wait)) // floor back to (2,1)
        (state, _) = try turn(level.step(state, .wait)) // floor to (1,1), above him
        let record: TurnRecord
        (state, record) = try turn(level.step(state, .north)) // onto the floor; it carries him to (2,1)
        #expect(Int(state.theseus) == tile(level, 2, 1))
        #expect(record.theseusMoves.map(\.kind) == [.step, .carried])
        (state, _) = try turn(level.step(state, .wait)) // ride to (3,1)
        #expect(Int(state.theseus) == tile(level, 3, 1))
        (state, _) = try turn(level.step(state, .north)) // step off
        #expect(Int(state.theseus) == tile(level, 3, 2))
    }

    // MARK: Validation

    @Test func movingFloorsMustNotMeet() {
        var authored = floorLevel()
        authored.features.mechanisms.movingFloors.append(MovingFloor(path: [Tile(x: 3, y: 1), Tile(x: 2, y: 1), Tile(x: 1, y: 1)], loops: false, start: 0))
        #expect(authored.issues.contains(.mechanism(.movingFloorsCollide(0, 1))))
    }

    @Test func mechanismsRoundTripThroughLevelFiles() throws {
        var authored = floorLevel()
        authored.features.mechanisms.gates = [EdgeRecord(Edge(tile: Tile(x: 0, y: 0), side: .north))]
        authored.features.setConveyor(Tile(x: 2, y: 0), .east)
        let data = try LevelCoding.encode(authored)
        let decoded = try LevelCoding.decode(data)
        #expect(decoded == authored)
    }
}

private extension Level {
    /// Pairs the teleporter on `tile` with a new one on `partner`.
    func withTeleporterPartner(at partner: Tile, for tile: Tile) -> Level {
        var copy = self
        copy.features.pairTeleporters(tile, partner)
        return copy
    }
}
