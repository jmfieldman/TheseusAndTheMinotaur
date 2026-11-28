//
//  LevelEditing.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import GameRules
import LevelModel
import LevelSolver

/// What a tap on the design board does.
public enum EditTool: String, CaseIterable, Sendable {
    case walls
    case locks
    case spikes
    case plates
    case medusa
    case pit
    case crumbling
    case ice
    case conveyor
    case teleporter
    case toggle
    case gate
    case groove
    case turnstile
    case rotor
    case movingFloor
    case entrance
    case exit
    case minotaur

    public var title: String {
        switch self {
        case .walls: "Walls"
        case .locks: "Locks"
        case .spikes: "Spikes"
        case .plates: "Plates"
        case .medusa: "Medusa"
        case .pit: "Pit"
        case .crumbling: "Crumbling"
        case .ice: "Ice"
        case .conveyor: "Conveyor"
        case .teleporter: "Teleporter"
        case .toggle: "Toggle plate"
        case .gate: "Gate"
        case .groove: "Groove box"
        case .turnstile: "Turnstile"
        case .rotor: "Auto-turnstile"
        case .movingFloor: "Moving floor"
        case .entrance: "Entrance"
        case .exit: "Exit"
        case .minotaur: "Minotaur"
        }
    }

    public var help: String {
        switch self {
        case .walls: "Click or drag across edges to add or remove walls."
        case .locks: "Click an edge to cycle soft → locked wall → locked open. Click a tile's center to lock or unlock its features (a locked empty tile stays empty)."
        case .spikes: "Click a tile to add or remove a spike trap."
        case .plates: "Click a tile to place a weight plate (or select one); click the selected plate to remove it. With a plate selected, click interior edges to link or unlink them: a wall becomes a door that opens while the plate is down, an opening a gate that closes."
        case .medusa: "Click near a wall, inside the tile it should watch, to hang a Medusa face there (or remove it). Theseus is turned to stone if he steps toward a face that sees him; the Minotaur's body blocks her gaze."
        case .pit: "Click a tile to dig or fill a pit. Nobody can walk into a pit."
        case .crumbling: "Click a tile to add or remove a crumbling floor. It falls into the chasm when Theseus leaves it; waiting on it drops him in. The Minotaur walks on it safely."
        case .ice: "Click a tile to add or remove ice. Theseus slides across ice until he reaches plain floor or hits something."
        case .conveyor: "Click a tile to add a conveyor, click again to turn it (east → south → west → north → off). It pushes whoever stands on it one tile each turn."
        case .teleporter: "Click two tiles to link a teleporter pair; click a teleporter to remove its pair. Both actors teleport."
        case .toggle: "Click a tile for plate A of a new group (selected); click again elsewhere for its plate B. With a group selected, click interior edges: first A flips the edge, then A keeps it and B flips it, then unlinked. Click the selected group's plate to remove it."
        case .gate: "Click an interior edge to add or remove a locking gate: open until anyone walks through, then locked for good."
        case .groove: "Click a tile, then another in the same row or column, to lay a groove with its box on the first tile. Click a groove tile to move the box there, or the box to remove the groove."
        case .turnstile: "Click a grid corner to add or remove a turnstile; click the edges around it to add or remove its arms. Theseus pushes an arm round 90° and walks through behind it."
        case .rotor: "Click a grid corner to add an auto-turnstile (clockwise), again for anticlockwise, again to remove. The 2×2 block and its walls turn every turn, carrying actors."
        case .movingFloor: "Click tiles one after another to lay a moving floor's path over pits (each becomes a pit). Click the last tile to take it back; click the first tile to close a loop. With a floor selected, click a tile on its path to add or remove another floor starting there."
        case .entrance: "Click a boundary edge to place Theseus's entrance door."
        case .exit: "Click a boundary edge to place the exit door."
        case .minotaur: "Click a tile to place the Minotaur's start."
        }
    }
}

/// Pure level edits, kept apart from the screen model so they're tested as
/// plain data.
public enum LevelEditing {
    public enum Outcome: Equatable {
        case changed(Level)
        case unchanged
        case rejected(String)
    }

    /// Applies a click with `tool` at `hit`.
    public static func apply(_ tool: EditTool, at hit: BoardHit, to level: Level) -> Outcome {
        switch tool {
        case .walls:
            guard case let .edge(tile, side, isBoundary) = hit, !isBoundary else {
                return .unchanged
            }

            let edge = Edge(tile: tile, side: side)
            if let reason = mechanismOwner(of: edge, in: level) {
                return .rejected(reason)
            }
            return setWall(edge, !level.edges.hasWall(edge), in: level)

        case .locks:
            if case let .tile(tile) = hit {
                // A tile lock freezes whatever is on the tile (or keeps it empty).
                var edited = level
                edited.features.setLocked(tile, !level.features.isLocked(tile))
                return .changed(edited)
            }
            guard case let .edge(tile, side, isBoundary) = hit, !isBoundary else {
                return .unchanged
            }

            let edge = Edge(tile: tile, side: side)
            var edited = level
            let next: WallLock =
                switch level.edges.lock(edge) {
                case .soft: .wall
                case .wall: .open
                case .open: .soft
                }
            edited.edges.setLock(edge, next)
            return .changed(edited)

        case .entrance, .exit:
            guard let door = door(for: hit, in: level) else {
                return .rejected("Doors go on the board's outer edge.")
            }

            var edited = level
            if tool == .entrance {
                guard door.tile != level.exit.tile else {
                    return .rejected("The entrance can't share the exit's tile.")
                }

                guard door.tile != level.minotaurStart else {
                    return .rejected("The Minotaur starts on that tile.")
                }

                guard level.features[door.tile].isEmpty else {
                    return .rejected("Doors can't open onto a spike or plate tile.")
                }

                guard !level.features.hasMedusa(MedusaFace(tile: door.tile, side: door.side)) else {
                    return .rejected("A Medusa face hangs on that wall.")
                }

                edited.entrance = door
            } else {
                guard door.tile != level.entrance.tile else {
                    return .rejected("The exit can't share the entrance's tile.")
                }

                guard door.tile != level.minotaurStart else {
                    return .rejected("The Minotaur starts on that tile.")
                }

                guard level.features[door.tile].isEmpty else {
                    return .rejected("Doors can't open onto a spike or plate tile.")
                }

                guard !level.features.hasMedusa(MedusaFace(tile: door.tile, side: door.side)) else {
                    return .rejected("A Medusa face hangs on that wall.")
                }

                edited.exit = door
            }
            return edited == level ? .unchanged : .changed(edited)

        case .plates:
            // Plate edits need the selection; see ``applyPlate(at:to:selected:)``.
            return applyPlate(at: hit, to: level, selected: nil).outcome

        case .pit, .crumbling, .ice, .conveyor, .teleporter, .toggle, .gate, .groove, .turnstile, .rotor, .movingFloor:
            return applyMechanism(tool, at: hit, to: level, selection: nil).outcome

        case .medusa:
            guard case let .edge(tile, side, _) = hit else {
                return .rejected("Click near a wall to hang a Medusa face on it.")
            }

            let face = MedusaFace(tile: tile, side: side)
            var edited = level
            if level.features.hasMedusa(face) {
                edited.features.setMedusa(face, false)
                return .changed(edited)
            }
            let door = Door(tile: tile, side: side)
            guard door != level.entrance, door != level.exit else {
                return .rejected("Medusa can't hang on a door.")
            }

            guard level.features.plate(linking: face.edge) == nil else {
                return .rejected("That wall is a plate's door or gate.")
            }

            // Hanging a face builds its wall.
            if !level.edges.hasWall(face.edge) {
                edited = (try? setWall(face.edge, true, in: edited).level) ?? edited
            }
            edited.features.setMedusa(face, true)
            return .changed(edited)

        case .spikes:
            let tile = hit.tile
            guard tile != level.entrance.tile, tile != level.exit.tile else {
                return .rejected("Spikes can't go on the entrance or exit tile.")
            }

            var edited = level
            edited.features[tile].formSymmetricDifference(.spikes)
            return .changed(edited)

        case .minotaur:
            let tile = hit.tile
            guard tile != level.entrance.tile, tile != level.exit.tile else {
                return .rejected("The Minotaur can't start on a door tile.")
            }

            guard tile != level.minotaurStart else {
                return .unchanged
            }

            var edited = level
            edited.minotaurStart = tile
            return .changed(edited)
        }
    }

    /// A click with the plate tool, given the selected plate. Returns the
    /// edit and the plate selected afterward.
    ///
    /// - A tile with no plate gets one, selected.
    /// - The selected plate is removed (with its links); another plate is
    ///   selected.
    /// - An interior edge links to the selected plate, moving it off any
    ///   other plate, or unlinks if it was already the selected plate's.
    public static func applyPlate(at hit: BoardHit, to level: Level, selected: Tile?) -> (outcome: Outcome, selected: Tile?) {
        let selected = selected.flatMap { level.features[$0].contains(.plate) ? $0 : nil }
        switch hit {
        case let .tile(tile):
            if level.features[tile].contains(.plate) {
                guard tile == selected else {
                    return (.unchanged, tile)
                }

                var edited = level
                edited.features[tile].remove(.plate)
                return (.changed(edited), nil)
            }
            guard tile != level.entrance.tile, tile != level.exit.tile else {
                return (.rejected("Plates can't go on the entrance or exit tile."), selected)
            }

            guard level.features.plates.count < Level.maxPlates else {
                return (.rejected("A level can have at most \(Level.maxPlates) plates."), selected)
            }

            var edited = level
            edited.features[tile].insert(.plate)
            return (.changed(edited), tile)

        case let .edge(tile, side, isBoundary):
            guard !isBoundary else {
                return (.rejected("Plates can't link the outer wall or the doors."), selected)
            }

            guard let selected else {
                return (.rejected("Select a plate first, then click edges to link them."), nil)
            }

            let edge = Edge(tile: tile, side: side)
            guard level.features.medusas(on: edge).isEmpty else {
                return (.rejected("A Medusa face hangs on that wall."), selected)
            }

            var edited = level
            edited.features.setLink(edge, to: level.features.plate(linking: edge) == selected ? nil : selected)
            return (.changed(edited), selected)

        case .corner:
            return (.unchanged, selected)
        }
    }

    /// Sets every edge in a drag stroke to `present`.
    public static func paint(_ edges: [Edge], present: Bool, in level: Level) -> Outcome {
        var edited = level
        for edge in edges where edited.edges.isInterior(edge) && mechanismOwner(of: edge, in: level) == nil {
            edited = (try? setWall(edge, present, in: edited).level) ?? edited
        }
        return edited == level ? .unchanged : .changed(edited)
    }

    /// Setting a wall against its lock clears the lock to `.soft`. Removing
    /// a wall takes down any Medusa faces hanging on it.
    static func setWall(_ edge: Edge, _ present: Bool, in level: Level) -> Outcome {
        guard level.edges.isInterior(edge), level.edges.hasWall(edge) != present else {
            return .unchanged
        }

        var edited = level
        if edited.edges.lock(edge) != .soft {
            edited.edges.setLock(edge, .soft)
        }
        edited.edges.setWall(edge, present)
        if !present {
            for face in edited.features.medusas(on: edge) {
                edited.features.setMedusa(face, false)
            }
        }
        return .changed(edited)
    }

    /// The door a hit refers to: the boundary edge itself, or the nearest
    /// boundary side of a boundary tile.
    static func door(for hit: BoardHit, in level: Level) -> Door? {
        switch hit {
        case let .edge(tile, side, isBoundary):
            if isBoundary {
                return Door(tile: tile, side: side)
            }
            return level.boundarySides(of: tile).first.map { Door(tile: tile, side: $0) }

        case let .tile(tile):
            return level.boundarySides(of: tile).first.map { Door(tile: tile, side: $0) }

        case .corner:
            return nil
        }
    }

    /// Resizes the board, moving anything that falls off back inside.
    public static func resize(_ level: Level, width: Int, height: Int) -> Level {
        let width = min(max(width, Level.minSide), Level.maxSide)
        let height = min(max(height, Level.minSide), Level.maxSide)
        var edited = level
        edited.resize(width: width, height: height)
        func clamp(_ tile: Tile) -> Tile {
            Tile(x: min(tile.x, width - 1), y: min(tile.y, height - 1))
        }
        // Keeps a door on its side of the board, sliding it along that side.
        func clampDoor(_ door: Door) -> Door {
            var tile = clamp(door.tile)
            switch door.side {
            case .north: tile.y = height - 1
            case .south: tile.y = 0
            case .east: tile.x = width - 1
            case .west: tile.x = 0
            }
            return Door(tile: tile, side: door.side)
        }
        edited.entrance = clampDoor(level.entrance)
        edited.exit = clampDoor(level.exit)
        if edited.exit.tile == edited.entrance.tile {
            edited.exit = Door(tile: Tile(x: width - 1, y: height - 1), side: .east)
            if edited.exit.tile == edited.entrance.tile {
                edited.exit = Door(tile: Tile(x: width - 1, y: 0), side: .east)
            }
        }
        edited.minotaurStart = clamp(level.minotaurStart)
        if edited.minotaurStart == edited.entrance.tile || edited.minotaurStart == edited.exit.tile {
            edited.minotaurStart = Tile(x: width / 2, y: height / 2)
        }
        return edited
    }

    /// A fresh, open level: entrance bottom-left, exit top-right, the
    /// Minotaur in the middle.
    public static func newLevel(id: String, width: Int = 8, height: Int = 8) -> Level {
        Level(
            id: id,
            name: "",
            width: width,
            height: height,
            entrance: Door(tile: Tile(x: 0, y: 0), side: .west),
            exit: Door(tile: Tile(x: width - 1, y: height - 1), side: .east),
            minotaurStart: Tile(x: width / 2, y: height / 2),
        )
    }
}

private extension LevelEditing.Outcome {
    var level: Level {
        get throws {
            guard case let .changed(level) = self else {
                throw OutcomeError.notChanged
            }

            return level
        }
    }
}

private enum OutcomeError: Error {
    case notChanged
}

/// What the solver found for the design board's level.
public struct DraftAnalysis: Equatable, Sendable {
    public var summary: SolverSummary?
    public var theseusPath: [Tile]
    public var minotaurPath: [Tile]
    public var startOptions: [MinotaurStartOption]
    public var winnableStates: Int
    public var totalStates: Int
    public var solveMilliseconds: Double
    /// The solver gave up: too many states.
    public var overflowed = false

    public static let empty = DraftAnalysis(summary: nil, theseusPath: [], minotaurPath: [], startOptions: [], winnableStates: 0, totalStates: 0, solveMilliseconds: 0)

    /// Solves `level` (if it's valid) and extracts what the editor shows.
    public static func make(for level: Level, weights: InterestWeights) -> DraftAnalysis {
        guard level.isValid else {
            return .empty
        }

        let clock = ContinuousClock()
        var table: SolveTable?
        let elapsed = clock.measure {
            table = LevelSolver.solve(level, weights: weights)
        }
        guard let table else {
            return .empty
        }

        let compiled = table.level
        var analysis = DraftAnalysis.empty
        analysis.totalStates = table.stateCount
        analysis.overflowed = table.overflowed
        analysis.winnableStates = table.winnableStateCount
        analysis.solveMilliseconds = Double(elapsed.components.attoseconds) * 1E-15 + Double(elapsed.components.seconds) * 1000
        analysis.startOptions = Array(table.minotaurStartOptions().prefix(6))
        if let solution = table.startSolution {
            analysis.summary = solution.summary
            analysis.theseusPath = [compiled.tile(at: Int(solution.start.theseus))] + solution.records.flatMap { $0.theseusTiles.dropFirst().map { compiled.tile(at: Int($0)) } }
            analysis.minotaurPath = [compiled.tile(at: Int(solution.start.minotaur))] + solution.records.flatMap { $0.minotaurTiles.dropFirst().map { compiled.tile(at: Int($0)) } }
        }
        return analysis
    }
}
