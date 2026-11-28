//
//  MechanismEditing.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import GameRules
import LevelModel

/// What a mechanism tool has picked between clicks.
public enum MechanismSelection: Hashable, Sendable {
    /// The first end of a teleporter pair.
    case teleporter(Tile)
    /// A toggle group being edited.
    case toggleGroup(Int)
    /// The first tile of a groove.
    case groove(Tile)
    /// A moving floor being laid (index into `movingFloors`).
    case floor(Int)
}

extension LevelEditing {
    /// The tools that keep a selection between clicks.
    static let selectingTools: Set<EditTool> = [.teleporter, .toggle, .groove, .movingFloor]

    /// Why the walls tool may not change `edge`, if a mechanism owns it.
    static func mechanismOwner(of edge: Edge, in level: Level) -> String? {
        let mechanisms = level.features.mechanisms
        if mechanisms.turnstiles.contains(where: { $0.pivot.arms.contains(edge) }) {
            return "That edge is a turnstile's; use the Turnstile tool."
        }
        if mechanisms.isGate(edge) {
            return "That edge is a locking gate; use the Gate tool."
        }
        return nil
    }

    /// A click with one of the newer mechanics' tools, given what the tool
    /// had selected. Returns the edit and the selection afterward.
    public static func applyMechanism(_ tool: EditTool, at hit: BoardHit, to level: Level, selection: MechanismSelection?) -> (outcome: Outcome, selection: MechanismSelection?) {
        switch tool {
        case .pit: (toggleKind(.pit, at: hit, in: level), nil)
        case .crumbling: (toggleKind(.crumbling, at: hit, in: level), nil)
        case .ice: (toggleKind(.ice, at: hit, in: level), nil)
        case .conveyor: (turnConveyor(at: hit, in: level), nil)
        case .teleporter: editTeleporter(at: hit, in: level, selection: selection)
        case .toggle: editToggle(at: hit, in: level, selection: selection)
        case .gate: (editGate(at: hit, in: level), nil)
        case .groove: editGroove(at: hit, in: level, selection: selection)
        case .turnstile: (editTurnstile(at: hit, in: level), nil)
        case .rotor: (editRotor(at: hit, in: level), nil)
        case .movingFloor: editFloor(at: hit, in: level, selection: selection)
        default: (.unchanged, nil)
        }
    }

    private static func placeable(_ tile: Tile, in level: Level) -> String? {
        if tile == level.entrance.tile || tile == level.exit.tile {
            return "Not on the entrance or exit tile."
        }
        return nil
    }

    private static func toggleKind(_ kind: TileFeatures, at hit: BoardHit, in level: Level) -> Outcome {
        guard case let .tile(tile) = hit else {
            return .unchanged
        }

        if let reason = placeable(tile, in: level) {
            return .rejected(reason)
        }
        if kind == .pit, tile == level.minotaurStart {
            return .rejected("The Minotaur starts on that tile.")
        }
        if level.features.mechanisms.movingFloors.contains(where: { $0.path.contains(tile) }) {
            return .rejected("That tile is on a moving floor's path; use the Moving floor tool.")
        }
        var edited = level
        edited.features[tile].formSymmetricDifference(kind)
        return .changed(edited)
    }

    private static func turnConveyor(at hit: BoardHit, in level: Level) -> Outcome {
        guard case let .tile(tile) = hit else {
            return .unchanged
        }

        if let reason = placeable(tile, in: level) {
            return .rejected(reason)
        }
        var edited = level
        let order: [Direction?] = [.east, .south, .west, .north, nil]
        let current = level.features.conveyor(at: tile)
        let next = current.flatMap { direction in order.firstIndex(of: direction).map { order[$0 + 1] } } ?? .east
        edited.features.setConveyor(tile, next)
        return .changed(edited)
    }

    private static func editTeleporter(at hit: BoardHit, in level: Level, selection: MechanismSelection?) -> (Outcome, MechanismSelection?) {
        guard case let .tile(tile) = hit else {
            return (.unchanged, selection)
        }

        if level.features[tile].contains(.teleporter) {
            var edited = level
            edited.features[tile].remove(.teleporter)
            return (.changed(edited), nil)
        }
        if let reason = placeable(tile, in: level) {
            return (.rejected(reason), selection)
        }
        if case let .teleporter(first) = selection, first != tile {
            var edited = level
            edited.features.pairTeleporters(first, tile)
            return (.changed(edited), nil)
        }
        return (.unchanged, .teleporter(tile))
    }

    private static func editToggle(at hit: BoardHit, in level: Level, selection: MechanismSelection?) -> (Outcome, MechanismSelection?) {
        var selectedGroup: Int?
        if case let .toggleGroup(group) = selection {
            selectedGroup = group
        }
        switch hit {
        case let .tile(tile):
            if let plate = level.features.togglePlate(at: tile) {
                guard plate.group == selectedGroup else {
                    return (.unchanged, .toggleGroup(plate.group))
                }

                // Remove it; a lone B left behind becomes A.
                var edited = level
                edited.features.setTogglePlate(nil, at: tile)
                for other in edited.features.togglePlates(in: plate.group) where other.role == .b {
                    edited.features.setTogglePlate(TogglePlate(tile: other.tile, group: plate.group, role: .a), at: other.tile)
                }
                if edited.features.togglePlates(in: plate.group).isEmpty {
                    edited.features.mechanisms.toggleLinks.removeAll { $0.group == plate.group }
                    return (.changed(edited), nil)
                }
                return (.changed(edited), .toggleGroup(plate.group))
            }
            if let reason = placeable(tile, in: level) {
                return (.rejected(reason), selection)
            }
            var edited = level
            if let group = selectedGroup, level.features.togglePlates(in: group).count == 1 {
                edited.features.setTogglePlate(TogglePlate(tile: tile, group: group, role: .b), at: tile)
                return (.changed(edited), .toggleGroup(group))
            }
            let groups = level.features.togglePlates.map(\.group) + level.features.mechanisms.toggleLinks.map(\.group)
            let group = (groups.max() ?? -1) + 1
            edited.features.setTogglePlate(TogglePlate(tile: tile, group: group, role: .a), at: tile)
            return (.changed(edited), .toggleGroup(group))

        case let .edge(tile, side, isBoundary):
            guard !isBoundary else {
                return (.rejected("Toggle plates can't link the outer wall or the doors."), selection)
            }

            guard let group = selectedGroup else {
                return (.rejected("Select a toggle group first (click one of its plates), then click edges."), selection)
            }

            let edge = Edge(tile: tile, side: side)
            if level.features.plate(linking: edge) != nil || level.features.mechanisms.isGate(edge) || !level.features.medusas(on: edge).isEmpty
                || level.features.mechanisms.reservedEdges.contains(edge)
            {
                return (.rejected("Another mechanism uses that edge."), selection)
            }
            var edited = level
            let rest = level.edges.hasWall(edge)
            var links = level.features.mechanisms.toggleLinks
            if let index = links.firstIndex(where: { $0.edge.edge == edge }) {
                if links[index].group != group {
                    links[index] = ToggleLink(group: group, edge: edge, wallWhenA: !rest)
                } else if links[index].wallWhenA != rest {
                    // A keeps it as drawn; B flips it.
                    links[index].wallWhenA = rest
                } else {
                    links.remove(at: index)
                }
            } else {
                links.append(ToggleLink(group: group, edge: edge, wallWhenA: !rest))
            }
            edited.features.mechanisms.toggleLinks = links
            return (.changed(edited), selection)

        case .corner:
            return (.unchanged, selection)
        }
    }

    private static func editGate(at hit: BoardHit, in level: Level) -> Outcome {
        guard case let .edge(tile, side, isBoundary) = hit, !isBoundary else {
            return .unchanged
        }

        let edge = Edge(tile: tile, side: side)
        var edited = level
        if level.features.mechanisms.isGate(edge) {
            edited.features.mechanisms.gates.removeAll { $0.edge == edge }
            return .changed(edited)
        }
        if level.features.plate(linking: edge) != nil || level.features.mechanisms.toggleLink(on: edge) != nil
            || level.features.mechanisms.reservedEdges.contains(edge)
        {
            return .rejected("Another mechanism uses that edge.")
        }
        // A gate is an open doorway.
        edited = (try? setWall(edge, false, in: edited).changedLevel) ?? edited
        edited.features.mechanisms.gates.append(EdgeRecord(edge))
        return .changed(edited)
    }

    private static func editGroove(at hit: BoardHit, in level: Level, selection: MechanismSelection?) -> (Outcome, MechanismSelection?) {
        guard case let .tile(tile) = hit else {
            return (.unchanged, selection)
        }

        var edited = level
        if let index = level.features.mechanisms.groove(at: tile) {
            let groove = level.features.mechanisms.grooves[index]
            if groove.boxTile == tile {
                edited.features.mechanisms.grooves.remove(at: index)
            } else {
                edited.features.mechanisms.grooves[index].box = groove.tiles.firstIndex(of: tile) ?? groove.box
            }
            return (.changed(edited), nil)
        }
        guard case let .groove(start) = selection, start != tile else {
            return (.unchanged, .groove(tile))
        }

        guard start.x == tile.x || start.y == tile.y else {
            return (.rejected("A groove runs straight along a row or a column."), nil)
        }

        let direction: Direction = start.y == tile.y ? .east : .north
        let origin = Tile(x: min(start.x, tile.x), y: min(start.y, tile.y))
        let length = abs(start.x - tile.x) + abs(start.y - tile.y) + 1
        let box = abs(start.x - origin.x) + abs(start.y - origin.y)
        edited.features.mechanisms.grooves.append(Groove(start: origin, direction: direction, length: length, box: box))
        return (.changed(edited), nil)
    }

    private static func editTurnstile(at hit: BoardHit, in level: Level) -> Outcome {
        var edited = level
        switch hit {
        case let .corner(pivot):
            if let index = level.features.mechanisms.turnstiles.firstIndex(where: { $0.pivot == pivot }) {
                edited.features.mechanisms.turnstiles.remove(at: index)
                return .changed(edited)
            }
            // Start with the north arm, clearing any walls on the arms.
            for arm in pivot.arms {
                edited = (try? setWall(arm, false, in: edited).changedLevel) ?? edited
            }
            edited.features.mechanisms.turnstiles.append(Turnstile(pivot: pivot, arms: Direction.north.bit))
            return .changed(edited)

        case let .edge(tile, side, false):
            let edge = Edge(tile: tile, side: side)
            guard let index = level.features.mechanisms.turnstiles.firstIndex(where: { $0.pivot.arms.contains(edge) }) else {
                return .rejected("Click a grid corner to place a turnstile first.")
            }

            let turnstile = level.features.mechanisms.turnstiles[index]
            guard let direction = Direction.allCases.first(where: { turnstile.pivot.arm($0) == edge }) else {
                return .unchanged
            }

            let arms = turnstile.arms ^ direction.bit
            if arms == 0 {
                edited.features.mechanisms.turnstiles.remove(at: index)
            } else {
                edited.features.mechanisms.turnstiles[index].arms = arms
            }
            return .changed(edited)

        default:
            return .unchanged
        }
    }

    private static func editRotor(at hit: BoardHit, in level: Level) -> Outcome {
        guard case let .corner(pivot) = hit else {
            return .rejected("Click a grid corner to place an auto-turnstile.")
        }

        var edited = level
        if let index = level.features.mechanisms.rotors.firstIndex(where: { $0.pivot == pivot }) {
            if level.features.mechanisms.rotors[index].clockwise {
                edited.features.mechanisms.rotors[index].clockwise = false
            } else {
                edited.features.mechanisms.rotors.remove(at: index)
            }
            return .changed(edited)
        }
        edited.features.mechanisms.rotors.append(Rotor(pivot: pivot, clockwise: true))
        return .changed(edited)
    }

    private static func editFloor(at hit: BoardHit, in level: Level, selection: MechanismSelection?) -> (Outcome, MechanismSelection?) {
        guard case let .tile(tile) = hit else {
            return (.unchanged, selection)
        }

        var edited = level
        var floors = level.features.mechanisms.movingFloors
        func adjacent(_ a: Tile, _ b: Tile) -> Bool {
            abs(a.x - b.x) + abs(a.y - b.y) == 1
        }
        func commit(_ selection: MechanismSelection?) -> (Outcome, MechanismSelection?) {
            // Every path tile is a pit; tiles no path uses any more are filled.
            let onPaths = Set(floors.flatMap(\.path))
            for old in level.features.mechanisms.movingFloors.flatMap(\.path) where !onPaths.contains(old) {
                edited.features[old].remove(.pit)
            }
            for path in onPaths {
                edited.features[path] = .pit
            }
            edited.features.mechanisms.movingFloors = floors
            return (.changed(edited), selection)
        }

        if case let .floor(index) = selection, index < floors.count {
            let path = floors[index].path
            if tile == path.last {
                floors[index].path.removeLast()
                if floors[index].path.isEmpty {
                    floors.remove(at: index)
                    return commit(nil)
                }
                floors[index].start = min(floors[index].start, max(0, floors[index].period - 1))
                floors[index].loops = floors[index].loops && floors[index].path.count >= 3
                return commit(.floor(index))
            }
            if tile == path.first, path.count >= 3, let last = path.last, adjacent(tile, last) {
                floors[index].loops.toggle()
                return commit(.floor(index))
            }
            if let position = path.firstIndex(of: tile) {
                // Another floor on the same path, starting at this tile.
                if let twin = floors.firstIndex(where: { $0.path == path && $0.start == position && $0 != floors[index] }) {
                    floors.remove(at: twin)
                } else {
                    floors.append(MovingFloor(path: path, loops: floors[index].loops, start: position))
                }
                return commit(.floor(index))
            }
            if let last = path.last, adjacent(tile, last), !floors[index].loops {
                if let reason = placeable(tile, in: level) {
                    return (.rejected(reason), selection)
                }
                guard tile != level.minotaurStart, level.features[tile].subtracting(.pit).isEmpty else {
                    return (.rejected("A moving floor's path needs empty tiles."), selection)
                }

                floors[index].path.append(tile)
                return commit(.floor(index))
            }
        }
        if let index = floors.firstIndex(where: { $0.path.contains(tile) }) {
            return (.unchanged, .floor(index))
        }
        if let reason = placeable(tile, in: level) {
            return (.rejected(reason), selection)
        }
        guard tile != level.minotaurStart, level.features[tile].subtracting(.pit).isEmpty else {
            return (.rejected("A moving floor's path needs empty tiles."), selection)
        }

        floors.append(MovingFloor(path: [tile], loops: false, start: 0))
        return commit(.floor(floors.count - 1))
    }
}

public extension LevelEditing {
    /// Fills `snapshot` with the mechanisms as they stand in `state`: every
    /// wall read live from the rules (toggles, gates, turnstiles,
    /// auto-turnstiles, plate doors), chasms, boxes, floors and pressed plates.
    static func showLiveMechanisms(of level: Level, compiled: CompiledLevel, state: GameState, in snapshot: inout BoardSnapshot) {
        guard let mechanics = compiled.mechanics else {
            return
        }

        let mech = state.mech
        let theseus = Int(state.theseus)
        let minotaur = Int(state.minotaur)
        var edges = level.edges
        for edge in edges.interiorEdges {
            let tile = compiled.tileIndex(edge.tile)
            let wall = compiled.liveMask(tile, theseus: theseus, minotaur: minotaur, mech: mech) & edge.side.bit != 0
            edges.setWall(edge, wall)
        }
        snapshot.edges = edges

        var display = MechanismDisplay(level: level)
        let chasms = (0 ..< compiled.tileCount).filter { compiled.isChasm($0, mech: mech) }
        display.chasms = chasms.map(compiled.tile(at:))
        display.crumbling = display.crumbling.filter { !compiled.isChasm(compiled.tileIndex($0), mech: mech) }
        display.lastPressed = mechanics.lastPressed(mech)
        display.lockedGates = Set(display.gates.enumerated().filter { mechanics.isGateLocked($0.offset, mech) }.map(\.element))
        for index in display.grooves.indices {
            if let box = mechanics.box(ofGroove: index, mech) {
                display.grooves[index].box = box.offset
            }
        }
        for index in display.turnstiles.indices {
            display.turnstiles[index].arms = mechanics.turnstileArms(index, mech)
        }
        let phase = mechanics.phase(mech)
        display.floors = display.floorPaths.map { $0.tile(after: phase) }
        snapshot.mechanisms = display

        // Weight plates under Theseus, the Minotaur or a box are down.
        let boxes = display.grooves.map(\.boxTile)
        let occupied = Set([compiled.tile(at: theseus), compiled.tile(at: minotaur)] + boxes)
        snapshot.pressedPlates = Set(snapshot.plates.filter { occupied.contains($0) })
    }
}

extension LevelEditing.Outcome {
    /// The edited level, or a throw when nothing changed.
    var changedLevel: Level {
        get throws {
            guard case let .changed(level) = self else {
                throw MechanismEditError.notChanged
            }

            return level
        }
    }
}

private enum MechanismEditError: Error {
    case notChanged
}
