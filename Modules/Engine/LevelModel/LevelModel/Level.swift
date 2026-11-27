//
//  Level.swift
//  Copyright © 2026 Theseus.
//

/// One puzzle, as authored in the level editor and stored in a level file.
///
/// The level is purely logical; nothing here describes how it looks. Theseus
/// starts on the ``entrance`` tile. He wins by reaching the ``exit`` tile and
/// surviving the Minotaur's reply, after which the game lets him step out
/// through the exit door (that final step counts as a move but isn't modeled
/// here). See `docs/game/core-rules.md`.
public struct Level: Hashable, Codable, Sendable, Identifiable {
    /// The level file format this code writes.
    public static let currentFormatVersion = 1
    /// Smallest allowed board side.
    public static let minSide = 4
    /// Largest allowed board side (positions must fit in 4 bits).
    public static let maxSide = 16

    public var formatVersion: Int
    public var id: String
    public var name: String
    public var notes: String
    /// Interior walls and generator locks; also holds the board size.
    public var edges: EdgeGrid
    /// Theseus's start tile and the door he enters through.
    public var entrance: Door
    /// The tile Theseus must reach alive, and the door he leaves through.
    public var exit: Door
    public var minotaurStart: Tile
    /// When true the generator never moves the Minotaur's start.
    public var isMinotaurStartPinned: Bool
    /// The last solver result, cached for display. Never authoritative:
    /// re-solve when it matters.
    public var solverSummary: SolverSummary?
    /// How the level was generated, if it was.
    public var generation: GenerationInfo?

    public var width: Int {
        edges.width
    }

    public var height: Int {
        edges.height
    }

    public init(
        id: String,
        name: String = "",
        notes: String = "",
        width: Int,
        height: Int,
        entrance: Door,
        exit: Door,
        minotaurStart: Tile,
        isMinotaurStartPinned: Bool = false,
        edges: EdgeGrid? = nil,
        solverSummary: SolverSummary? = nil,
        generation: GenerationInfo? = nil,
    ) {
        self.formatVersion = Self.currentFormatVersion
        self.id = id
        self.name = name
        self.notes = notes
        self.edges = edges ?? EdgeGrid(width: width, height: height)
        self.entrance = entrance
        self.exit = exit
        self.minotaurStart = minotaurStart
        self.isMinotaurStartPinned = isMinotaurStartPinned
        self.solverSummary = solverSummary
        self.generation = generation
    }

    @inlinable
    public func contains(_ tile: Tile) -> Bool {
        tile.x >= 0 && tile.y >= 0 && tile.x < width && tile.y < height
    }

    /// The boundary sides that `tile` touches (empty for interior tiles).
    public func boundarySides(of tile: Tile) -> [Direction] {
        Direction.allCases.filter { !contains(tile.moved($0)) }
    }
}

/// A cached snapshot of what the solver found for a level's start.
public struct SolverSummary: Hashable, Codable, Sendable {
    /// Turns until Theseus stands on the exit tile having survived the reply.
    public var turnsToExit: Int
    /// The player-facing optimal move count: `turnsToExit` plus the step out.
    public var moveCount: Int
    /// Pessimistic interest of the optimal route (see `LevelSolver`).
    public var interest: Int
    /// Optimal-route turns in which the Minotaur moved at least once.
    public var minotaurActiveTurns: Int
    /// Minotaur steps forfeited to walls along the optimal route.
    public var minotaurBlockedSteps: Int
    /// Waits in the optimal route.
    public var waits: Int

    public init(turnsToExit: Int, interest: Int, minotaurActiveTurns: Int, minotaurBlockedSteps: Int, waits: Int) {
        self.turnsToExit = turnsToExit
        self.moveCount = turnsToExit + 1
        self.interest = interest
        self.minotaurActiveTurns = minotaurActiveTurns
        self.minotaurBlockedSteps = minotaurBlockedSteps
        self.waits = waits
    }
}

/// Provenance of a generated level.
public struct GenerationInfo: Hashable, Codable, Sendable {
    public var seed: UInt64
    public var generations: Int
    public var fitness: Int

    public init(seed: UInt64, generations: Int, fitness: Int) {
        self.seed = seed
        self.generations = generations
        self.fitness = fitness
    }
}
