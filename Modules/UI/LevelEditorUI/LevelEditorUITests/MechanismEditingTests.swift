//
//  MechanismEditingTests.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import GameRules
import LevelEditorUIImpl
import LevelModel
import LevelModelTestHelpers
import Testing

/// The newer mechanics' editor tools (`LevelEditing.applyMechanism`).
@Suite(.timeLimit(.minutes(1)))
struct MechanismEditingTests {
    private let base = LevelEditing.newLevel(id: "mechanisms", width: 7, height: 7)

    private func changed(_ outcome: LevelEditing.Outcome, sourceLocation: SourceLocation = #_sourceLocation) -> Level? {
        guard case let .changed(level) = outcome else {
            Issue.record("Expected a change, got \(outcome)", sourceLocation: sourceLocation)
            return nil
        }

        return level
    }

    @Test func tileToolsToggleTheirKind() throws {
        for (tool, kind) in [(EditTool.pit, TileFeatures.pit), (.crumbling, .crumbling), (.ice, .ice)] {
            let tile = Tile(x: 2, y: 2)
            let added = try #require(changed(LevelEditing.apply(tool, at: .tile(tile), to: base)))
            #expect(added.features[tile] == kind)
            #expect(added.isValid)
            let removed = try #require(changed(LevelEditing.apply(tool, at: .tile(tile), to: added)))
            #expect(removed.features[tile].isEmpty)
        }
        #expect(LevelEditing.apply(.pit, at: .tile(base.entrance.tile), to: base) != .unchanged)
    }

    @Test func conveyorClicksTurnTheBelt() throws {
        let tile = Tile(x: 1, y: 1)
        var level = base
        var seen: [Direction?] = []
        for _ in 0 ..< 5 {
            level = try #require(changed(LevelEditing.apply(.conveyor, at: .tile(tile), to: level)))
            seen.append(level.features.conveyor(at: tile))
        }
        #expect(seen == [.east, .south, .west, .north, nil])
        #expect(level.features[tile].isEmpty)
    }

    @Test func teleporterPairsTwoClicks() throws {
        let first = LevelEditing.applyMechanism(.teleporter, at: .tile(Tile(x: 1, y: 2)), to: base, selection: nil)
        #expect(first.outcome == .unchanged)
        #expect(first.selection == .teleporter(Tile(x: 1, y: 2)))
        let second = LevelEditing.applyMechanism(.teleporter, at: .tile(Tile(x: 4, y: 4)), to: base, selection: first.selection)
        let paired = try #require(changed(second.outcome))
        #expect(paired.features.teleporterPartner(of: Tile(x: 1, y: 2)) == Tile(x: 4, y: 4))
        #expect(paired.isValid)
        // Clicking either end removes the pair.
        let removed = try #require(changed(LevelEditing.applyMechanism(.teleporter, at: .tile(Tile(x: 4, y: 4)), to: paired, selection: nil).outcome))
        #expect(removed.features.teleporters.isEmpty)
        #expect(removed.features[Tile(x: 1, y: 2)].isEmpty)
    }

    @Test func toggleGroupsGetTwoPlatesAndLinkedEdges() throws {
        var (outcome, selection) = LevelEditing.applyMechanism(.toggle, at: .tile(Tile(x: 1, y: 1)), to: base, selection: nil)
        var level = try #require(changed(outcome))
        #expect(selection == .toggleGroup(0))
        (outcome, selection) = LevelEditing.applyMechanism(.toggle, at: .tile(Tile(x: 3, y: 1)), to: level, selection: selection)
        level = try #require(changed(outcome))
        #expect(level.features.togglePlates(in: 0).map(\.role).sorted { $0.rawValue < $1.rawValue } == [.a, .b])
        let edge = BoardHit.edge(tile: Tile(x: 2, y: 3), side: .east, isBoundary: false)
        (outcome, selection) = LevelEditing.applyMechanism(.toggle, at: edge, to: level, selection: selection)
        level = try #require(changed(outcome))
        // An opening at rest: plate A closes it.
        #expect(level.features.mechanisms.toggleLinks == [ToggleLink(group: 0, edge: Edge(tile: Tile(x: 2, y: 3), side: .east), wallWhenA: true)])
        #expect(level.isValid, "\(level.issues)")
        (outcome, selection) = LevelEditing.applyMechanism(.toggle, at: edge, to: level, selection: selection)
        level = try #require(changed(outcome))
        #expect(level.features.mechanisms.toggleLinks.first?.wallWhenA == false)
        (outcome, _) = LevelEditing.applyMechanism(.toggle, at: edge, to: level, selection: selection)
        level = try #require(changed(outcome))
        #expect(level.features.mechanisms.toggleLinks.isEmpty)
    }

    @Test func gatesOpenTheirEdge() throws {
        var level = base
        let edge = Edge(tile: Tile(x: 2, y: 2), side: .north)
        level.edges.setWall(edge, true)
        level = try #require(changed(LevelEditing.apply(.gate, at: .edge(tile: Tile(x: 2, y: 2), side: .north, isBoundary: false), to: level)))
        #expect(level.features.mechanisms.isGate(edge))
        #expect(!level.edges.hasWall(edge))
        #expect(level.isValid)
        // The walls tool leaves gates alone.
        guard case .rejected = LevelEditing.apply(.walls, at: .edge(tile: Tile(x: 2, y: 2), side: .north, isBoundary: false), to: level) else {
            Issue.record("Expected the walls tool to refuse a gate edge")
            return
        }
    }

    @Test func groovesAreLaidWithTwoClicks() throws {
        let first = LevelEditing.applyMechanism(.groove, at: .tile(Tile(x: 4, y: 2)), to: base, selection: nil)
        let laid = try #require(changed(LevelEditing.applyMechanism(.groove, at: .tile(Tile(x: 1, y: 2)), to: base, selection: first.selection).outcome))
        #expect(laid.features.mechanisms.grooves == [Groove(start: Tile(x: 1, y: 2), direction: .east, length: 4, box: 3)])
        #expect(laid.isValid)
        let moved = try #require(changed(LevelEditing.applyMechanism(.groove, at: .tile(Tile(x: 2, y: 2)), to: laid, selection: nil).outcome))
        #expect(moved.features.mechanisms.grooves.first?.box == 1)
        let removed = try #require(changed(LevelEditing.applyMechanism(.groove, at: .tile(Tile(x: 2, y: 2)), to: moved, selection: nil).outcome))
        #expect(removed.features.mechanisms.grooves.isEmpty)
    }

    @Test func turnstilesAndRotorsUseCorners() throws {
        let pivot = Junction(x: 3, y: 3)
        var level = try #require(changed(LevelEditing.apply(.turnstile, at: .corner(pivot), to: base)))
        #expect(level.features.mechanisms.turnstiles == [Turnstile(pivot: pivot, arms: Direction.north.bit)])
        let east = pivot.arm(.east)
        level = try #require(changed(LevelEditing.apply(.turnstile, at: .edge(tile: east.tile, side: east.side, isBoundary: false), to: level)))
        #expect(level.features.mechanisms.turnstiles.first?.arms == Direction.north.bit | Direction.east.bit)
        #expect(level.isValid)
        var rotorLevel = try #require(changed(LevelEditing.apply(.rotor, at: .corner(pivot), to: base)))
        #expect(rotorLevel.features.mechanisms.rotors == [Rotor(pivot: pivot, clockwise: true)])
        rotorLevel = try #require(changed(LevelEditing.apply(.rotor, at: .corner(pivot), to: rotorLevel)))
        #expect(rotorLevel.features.mechanisms.rotors == [Rotor(pivot: pivot, clockwise: false)])
        #expect(rotorLevel.isValid)
    }

    @Test func movingFloorPathsAreLaidTileByTile() throws {
        var selection: MechanismSelection?
        var level = base
        for tile in [Tile(x: 2, y: 5), Tile(x: 3, y: 5), Tile(x: 4, y: 5)] {
            let result = LevelEditing.applyMechanism(.movingFloor, at: .tile(tile), to: level, selection: selection)
            level = try #require(changed(result.outcome))
            selection = result.selection
        }
        let floor = try #require(level.features.mechanisms.movingFloors.first)
        #expect(floor.path == [Tile(x: 2, y: 5), Tile(x: 3, y: 5), Tile(x: 4, y: 5)])
        #expect(floor.path.allSatisfy { level.features[$0] == .pit })
        #expect(level.isValid, "\(level.issues)")
        // Clicking the last tile takes it back and fills the pit.
        let undone = try #require(changed(LevelEditing.applyMechanism(.movingFloor, at: .tile(Tile(x: 4, y: 5)), to: level, selection: selection).outcome))
        #expect(undone.features.mechanisms.movingFloors.first?.path.count == 2)
        #expect(undone.features[Tile(x: 4, y: 5)].isEmpty)
    }

    @Test func livePlayShowsMechanismState() {
        var level = base
        level.features[Tile(x: 1, y: 0)] = .crumbling
        let compiled = CompiledLevel(level)
        var state = compiled.initialState
        guard case let .turn(onFloor, _) = compiled.step(state, .east), case let .turn(left, _) = compiled.step(onFloor, .east) else {
            Issue.record("Expected turns")
            return
        }

        state = left
        var snapshot = BoardSnapshot(level: level)
        LevelEditing.showLiveMechanisms(of: level, compiled: compiled, state: state, in: &snapshot)
        #expect(snapshot.mechanisms.chasms == [Tile(x: 1, y: 0)])
        #expect(snapshot.mechanisms.crumbling.isEmpty)
    }
}
