//
//  LevelEditingTests.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import LevelEditorUIImpl
import LevelModel
import LevelModelTestHelpers
import Testing

struct LevelEditingTests {
    private let base = LevelEditing.newLevel(id: "level-0001")

    private func changed(_ outcome: LevelEditing.Outcome) throws -> Level {
        guard case let .changed(level) = outcome else {
            Issue.record("Expected a change, got \(outcome)")
            throw EditingError.unchanged
        }

        return level
    }

    private enum EditingError: Error {
        case unchanged
    }

    @Test func wallToolTogglesInteriorEdges() throws {
        let hit = BoardHit.edge(tile: Tile(x: 2, y: 2), side: .east, isBoundary: false)
        let added = try changed(LevelEditing.apply(.walls, at: hit, to: base))
        #expect(added.edges.hasWall(at: Tile(x: 3, y: 2), side: .west))
        let removed = try changed(LevelEditing.apply(.walls, at: hit, to: added))
        #expect(!removed.edges.hasWall(at: Tile(x: 2, y: 2), side: .east))
        #expect(LevelEditing.apply(.walls, at: .edge(tile: Tile(x: 0, y: 0), side: .west, isBoundary: true), to: base) == .unchanged)
        #expect(LevelEditing.apply(.walls, at: .tile(Tile(x: 1, y: 1)), to: base) == .unchanged)
    }

    @Test func togglingALockedWallClearsTheLock() throws {
        var level = base
        let edge = Edge(tile: Tile(x: 1, y: 1), side: .north)
        level.edges.setLock(edge, .wall)
        let edited = try changed(LevelEditing.apply(.walls, at: .edge(tile: Tile(x: 1, y: 1), side: .north, isBoundary: false), to: level))
        #expect(!edited.edges.hasWall(edge))
        #expect(edited.edges.lock(edge) == .soft)
    }

    @Test func lockToolCycles() throws {
        let hit = BoardHit.edge(tile: Tile(x: 1, y: 1), side: .north, isBoundary: false)
        let edge = Edge(tile: Tile(x: 1, y: 1), side: .north)
        let first = try changed(LevelEditing.apply(.locks, at: hit, to: base))
        #expect(first.edges.lock(edge) == .wall)
        #expect(first.edges.hasWall(edge))
        let second = try changed(LevelEditing.apply(.locks, at: hit, to: first))
        #expect(second.edges.lock(edge) == .open)
        #expect(!second.edges.hasWall(edge))
        let third = try changed(LevelEditing.apply(.locks, at: hit, to: second))
        #expect(third.edges.lock(edge) == .soft)
    }

    @Test func doorsGoOnTheBoundaryOnly() throws {
        let entrance = try changed(LevelEditing.apply(.entrance, at: .edge(tile: Tile(x: 3, y: 0), side: .south, isBoundary: true), to: base))
        #expect(entrance.entrance == Door(tile: Tile(x: 3, y: 0), side: .south))
        #expect(entrance.isValid)
        // An interior edge of a boundary tile snaps to that tile's boundary side.
        let snapped = try changed(LevelEditing.apply(.exit, at: .edge(tile: Tile(x: 7, y: 3), side: .west, isBoundary: false), to: base))
        #expect(snapped.exit == Door(tile: Tile(x: 7, y: 3), side: .east))
        if case .rejected = LevelEditing.apply(.entrance, at: .tile(Tile(x: 3, y: 3)), to: base) {} else {
            Issue.record("Interior tiles can't hold doors")
        }
    }

    @Test func doorsAndMinotaurCantOverlap() {
        let onExit = LevelEditing.apply(.entrance, at: .edge(tile: base.exit.tile, side: .north, isBoundary: true), to: base)
        #expect(onExit == .rejected("The entrance can't share the exit's tile."))
        let minotaurOnDoor = LevelEditing.apply(.minotaur, at: .tile(base.entrance.tile), to: base)
        #expect(minotaurOnDoor == .rejected("The Minotaur can't start on a door tile."))
    }

    @Test func spikeToolTogglesTiles() throws {
        let tile = Tile(x: 3, y: 3)
        let added = try changed(LevelEditing.apply(.spikes, at: .tile(tile), to: base))
        #expect(added.features[tile].contains(.spikes))
        #expect(added.isValid)
        let removed = try changed(LevelEditing.apply(.spikes, at: .edge(tile: tile, side: .north, isBoundary: false), to: added))
        #expect(removed.features[tile].isEmpty)
        #expect(LevelEditing.apply(.spikes, at: .tile(base.entrance.tile), to: base) == .rejected("Spikes can't go on the entrance or exit tile."))
        #expect(LevelEditing.apply(.spikes, at: .tile(base.exit.tile), to: base) == .rejected("Spikes can't go on the entrance or exit tile."))
    }

    @Test func lockToolLocksTiles() throws {
        let tile = Tile(x: 3, y: 3)
        let spiked = try changed(LevelEditing.apply(.spikes, at: .tile(tile), to: base))
        let locked = try changed(LevelEditing.apply(.locks, at: .tile(tile), to: spiked))
        #expect(locked.features.isLocked(tile))
        #expect(locked.features[tile].contains(.spikes))
        // Edges near a tile still cycle the wall lock.
        let edgeLocked = try changed(LevelEditing.apply(.locks, at: .edge(tile: tile, side: .north, isBoundary: false), to: locked))
        #expect(edgeLocked.edges.lock(Edge(tile: tile, side: .north)) == .wall)
        #expect(edgeLocked.features.isLocked(tile))
        let unlocked = try changed(LevelEditing.apply(.locks, at: .tile(tile), to: locked))
        #expect(!unlocked.features.isLocked(tile))
    }

    @Test func doorsCantOpenOntoSpikes() throws {
        let spiked = try changed(LevelEditing.apply(.spikes, at: .tile(Tile(x: 0, y: 4)), to: base))
        let outcome = LevelEditing.apply(.entrance, at: .edge(tile: Tile(x: 0, y: 4), side: .west, isBoundary: true), to: spiked)
        #expect(outcome == .rejected("Doors can't open onto a spike or plate tile."))
    }

    @Test func resizeKeepsSpikes() throws {
        let spiked = try changed(LevelEditing.apply(.spikes, at: .tile(Tile(x: 2, y: 2)), to: base))
        let resized = LevelEditing.resize(spiked, width: 5, height: 5)
        #expect(resized.features[Tile(x: 2, y: 2)].contains(.spikes))
        #expect(resized.features.width == 5)
    }

    @Test func paintSetsEveryEdgeInTheStroke() throws {
        let edges = (0 ..< 4).map { Edge(tile: Tile(x: $0, y: 2), side: .north) }
        let painted = try changed(LevelEditing.paint(edges, present: true, in: base))
        #expect(edges.allSatisfy { painted.edges.hasWall($0) })
        let erased = try changed(LevelEditing.paint(edges, present: false, in: painted))
        #expect(erased.edges.wallCount == 0)
        #expect(LevelEditing.paint(edges, present: false, in: base) == .unchanged)
    }

    @Test func resizeKeepsTheLevelValid() {
        var level = base
        level.edges.setWall(Edge(tile: Tile(x: 1, y: 1), side: .east), true)
        for (width, height) in [(4, 4), (5, 9), (16, 16), (2, 30)] {
            let resized = LevelEditing.resize(level, width: width, height: height)
            #expect(resized.isValid, "\(width)×\(height): \(resized.issues)")
            #expect((Level.minSide ... Level.maxSide).contains(resized.width))
        }
        #expect(LevelEditing.resize(level, width: 6, height: 6).edges.hasWall(at: Tile(x: 1, y: 1), side: .east))
    }

    @Test func newLevelsAreValid() {
        #expect(LevelEditing.newLevel(id: "level-0001").isValid)
        #expect(LevelEditing.newLevel(id: "level-0002", width: 4, height: 16).isValid)
    }

    @Test func analysisMatchesTheSolver() throws {
        let level = Level.ascii([
            "+-+-+-+-+",
            "|     |M|",
            "+ + + +-+",
            "|       |",
            "+ + + + +",
            "|       |",
            "+ + + + +",
            "|T     E|",
            "+-+-+-+-+",
        ])
        let analysis = DraftAnalysis.make(for: level, weights: .standard)
        let summary = try #require(analysis.summary)
        #expect(summary.moveCount == 4)
        #expect(analysis.theseusPath == [Tile(x: 0, y: 0), Tile(x: 1, y: 0), Tile(x: 2, y: 0), Tile(x: 3, y: 0)])
        #expect(analysis.minotaurPath.count == 1 + 2 * 3)
        #expect(analysis.totalStates == 256)
        var invalid = level
        invalid.minotaurStart = invalid.entrance.tile
        #expect(DraftAnalysis.make(for: invalid, weights: .standard) == .empty)
    }
}

/// The plate tool (`docs/features/weight-plate.md`).
struct PlateEditingTests {
    private let base = LevelEditing.newLevel(id: "plates", width: 6, height: 6)

    private func changed(_ result: (outcome: LevelEditing.Outcome, selected: Tile?)) throws -> Level {
        guard case let .changed(level) = result.outcome else {
            Issue.record("Expected a change, got \(result.outcome)")
            throw PlateEditingError.notChanged
        }

        return level
    }

    @Test func placingAPlateSelectsIt() throws {
        let tile = Tile(x: 2, y: 2)
        let result = LevelEditing.applyPlate(at: .tile(tile), to: base, selected: nil)
        let level = try changed(result)
        #expect(level.features[tile].contains(.plate))
        #expect(result.selected == tile)
    }

    @Test func clickingAnotherPlateSelectsIt() {
        var level = base
        level.features[Tile(x: 1, y: 1)] = .plate
        level.features[Tile(x: 3, y: 3)] = .plate
        let result = LevelEditing.applyPlate(at: .tile(Tile(x: 3, y: 3)), to: level, selected: Tile(x: 1, y: 1))
        #expect(result.outcome == .unchanged)
        #expect(result.selected == Tile(x: 3, y: 3))
    }

    @Test func clickingTheSelectedPlateRemovesItAndItsLinks() throws {
        var level = base
        let plate = Tile(x: 2, y: 2)
        level.features[plate] = .plate
        level.features.setLink(Edge(tile: plate, side: .north), to: plate)
        let result = LevelEditing.applyPlate(at: .tile(plate), to: level, selected: plate)
        let edited = try changed(result)
        #expect(edited.features.plates.isEmpty)
        #expect(edited.features.links.isEmpty)
        #expect(result.selected == nil)
    }

    @Test func edgesLinkAndUnlinkToTheSelectedPlate() throws {
        var level = base
        let plate = Tile(x: 2, y: 2)
        level.features[plate] = .plate
        let hit = BoardHit.edge(tile: Tile(x: 3, y: 3), side: .east, isBoundary: false)
        let linked = try changed(LevelEditing.applyPlate(at: hit, to: level, selected: plate))
        #expect(linked.features.plate(linking: Edge(tile: Tile(x: 3, y: 3), side: .east)) == plate)
        let unlinked = try changed(LevelEditing.applyPlate(at: hit, to: linked, selected: plate))
        #expect(unlinked.features.links.isEmpty)
    }

    @Test func linkingNeedsASelectionAndAnInteriorEdge() {
        var level = base
        level.features[Tile(x: 2, y: 2)] = .plate
        let interior = BoardHit.edge(tile: Tile(x: 3, y: 3), side: .east, isBoundary: false)
        #expect(LevelEditing.applyPlate(at: interior, to: level, selected: nil).outcome == .rejected("Select a plate first, then click edges to link them."))
        let boundary = BoardHit.edge(tile: Tile(x: 5, y: 5), side: .east, isBoundary: true)
        #expect(LevelEditing.applyPlate(at: boundary, to: level, selected: Tile(x: 2, y: 2)).outcome == .rejected("Plates can't link the outer wall or the doors."))
    }

    @Test func platesStayOffDoorTiles() {
        let result = LevelEditing.applyPlate(at: .tile(base.entrance.tile), to: base, selected: nil)
        #expect(result.outcome == .rejected("Plates can't go on the entrance or exit tile."))
    }
}

private enum PlateEditingError: Error {
    case notChanged
}

/// The play board shows plate doors as they are right now.
struct PlateSnapshotTests {
    @Test func pressingAPlateFlipsItsLinkedEdges() {
        var level = LevelEditing.newLevel(id: "snapshot", width: 5, height: 5)
        // Off the Minotaur's start at (2, 2).
        let plate = Tile(x: 1, y: 2)
        let door = Edge(tile: Tile(x: 3, y: 3), side: .east)
        let gate = Edge(tile: Tile(x: 1, y: 3), side: .north)
        level.features[plate] = .plate
        level.features.setLink(door, to: plate)
        level.features.setLink(gate, to: plate)
        level.edges.setWall(door, true)

        var idle = BoardSnapshot(level: level)
        idle.pressPlates()
        #expect(idle.pressedPlates.isEmpty)
        #expect(idle.edges.hasWall(door))
        #expect(!idle.edges.hasWall(gate))

        var pressed = BoardSnapshot(level: level)
        pressed.minotaur = plate
        pressed.pressPlates()
        #expect(pressed.pressedPlates == [plate])
        #expect(!pressed.edges.hasWall(door))
        #expect(pressed.edges.hasWall(gate))
    }
}

/// The Medusa tool (`docs/features/medusa-wall.md`).
struct MedusaEditingTests {
    private let base = LevelEditing.newLevel(id: "medusa", width: 6, height: 6)

    @Test func hangingAFaceBuildsItsWall() {
        let hit = BoardHit.edge(tile: Tile(x: 2, y: 2), side: .north, isBoundary: false)
        guard case let .changed(level) = LevelEditing.apply(.medusa, at: hit, to: base) else {
            Issue.record("Expected a change")
            return
        }

        let face = MedusaFace(tile: Tile(x: 2, y: 2), side: .north)
        #expect(level.features.hasMedusa(face))
        #expect(level.edges.hasWall(face.edge))
        #expect(level.isValid)
        // Clicking again takes the face down but leaves the wall.
        guard case let .changed(removed) = LevelEditing.apply(.medusa, at: hit, to: level) else {
            Issue.record("Expected a change")
            return
        }

        #expect(removed.features.medusas.isEmpty)
        #expect(removed.edges.hasWall(face.edge))
    }

    @Test func bothSidesOfAWallCanHaveFaces() {
        var level = base
        for hit in [BoardHit.edge(tile: Tile(x: 2, y: 2), side: .north, isBoundary: false), .edge(tile: Tile(x: 2, y: 3), side: .south, isBoundary: false)] {
            if case let .changed(next) = LevelEditing.apply(.medusa, at: hit, to: level) {
                level = next
            }
        }
        #expect(level.features.medusas.count == 2)
        #expect(level.isValid)
    }

    @Test func removingTheWallTakesDownItsFaces() {
        var level = base
        let face = MedusaFace(tile: Tile(x: 2, y: 2), side: .east)
        level.edges.setWall(face.edge, true)
        level.features.setMedusa(face, true)
        guard case let .changed(edited) = LevelEditing.apply(.walls, at: .edge(tile: Tile(x: 2, y: 2), side: .east, isBoundary: false), to: level) else {
            Issue.record("Expected a change")
            return
        }

        #expect(edited.features.medusas.isEmpty)
        #expect(edited.isValid)
    }

    @Test func facesStayOffDoorsAndPlateLinks() {
        let door = BoardHit.edge(tile: base.exit.tile, side: base.exit.side, isBoundary: true)
        #expect(LevelEditing.apply(.medusa, at: door, to: base) == .rejected("Medusa can't hang on a door."))
        var level = base
        level.features[Tile(x: 1, y: 1)] = .plate
        level.features.setLink(Edge(tile: Tile(x: 3, y: 3), side: .east), to: Tile(x: 1, y: 1))
        let linked = BoardHit.edge(tile: Tile(x: 3, y: 3), side: .east, isBoundary: false)
        #expect(LevelEditing.apply(.medusa, at: linked, to: level) == .rejected("That wall is a plate's door or gate."))
    }

    @Test func theOuterWallTakesFaces() {
        let hit = BoardHit.edge(tile: Tile(x: 5, y: 2), side: .east, isBoundary: true)
        guard case let .changed(level) = LevelEditing.apply(.medusa, at: hit, to: base) else {
            Issue.record("Expected a change")
            return
        }

        #expect(level.features.hasMedusa(MedusaFace(tile: Tile(x: 5, y: 2), side: .east)))
        #expect(level.isValid)
    }
}
