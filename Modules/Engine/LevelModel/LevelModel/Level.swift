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
    /// Environmental features per tile (spikes, …). Same size as `edges`.
    public var features: FeatureGrid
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
        features: FeatureGrid? = nil,
        solverSummary: SolverSummary? = nil,
        generation: GenerationInfo? = nil,
    ) {
        self.formatVersion = Self.currentFormatVersion
        self.id = id
        self.name = name
        self.notes = notes
        self.edges = edges ?? EdgeGrid(width: width, height: height)
        self.features = features ?? FeatureGrid(width: width, height: height)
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

    /// Resizes walls and features together.
    public mutating func resize(width newWidth: Int, height newHeight: Int) {
        edges = edges.resized(width: newWidth, height: newHeight)
        features = features.resized(width: newWidth, height: newHeight)
    }

    /// The boundary sides that `tile` touches (empty for interior tiles).
    public func boundarySides(of tile: Tile) -> [Direction] {
        Direction.allCases.filter { !contains(tile.moved($0)) }
    }
}

// MARK: - Codable

/// Hand-written so fields added later (like `features`) decode from older
/// files with defaults.
public extension Level {
    private enum CodingKeys: String, CodingKey {
        case formatVersion
        case id
        case name
        case notes
        case edges
        case features
        case mechanisms
        case entrance
        case exit
        case minotaurStart
        case isMinotaurStartPinned
        case solverSummary
        case generation
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        self.edges = try container.decode(EdgeGrid.self, forKey: .edges)
        let records = try container.decodeIfPresent([FeatureGrid.Record].self, forKey: .features) ?? []
        do {
            self.features = try FeatureGrid(width: edges.width, height: edges.height, records: records)
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .features, in: container, debugDescription: "\(error)")
        }
        features.mechanisms = try container.decodeIfPresent(Mechanisms.self, forKey: .mechanisms) ?? Mechanisms()
        self.entrance = try container.decode(Door.self, forKey: .entrance)
        self.exit = try container.decode(Door.self, forKey: .exit)
        self.minotaurStart = try container.decode(Tile.self, forKey: .minotaurStart)
        self.isMinotaurStartPinned = try container.decodeIfPresent(Bool.self, forKey: .isMinotaurStartPinned) ?? false
        self.solverSummary = try container.decodeIfPresent(SolverSummary.self, forKey: .solverSummary)
        self.generation = try container.decodeIfPresent(GenerationInfo.self, forKey: .generation)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(notes, forKey: .notes)
        try container.encode(edges, forKey: .edges)
        try container.encode(features.records, forKey: .features)
        if !features.mechanisms.isEmpty {
            try container.encode(features.mechanisms, forKey: .mechanisms)
        }
        try container.encode(entrance, forKey: .entrance)
        try container.encode(exit, forKey: .exit)
        try container.encode(minotaurStart, forKey: .minotaurStart)
        try container.encode(isMinotaurStartPinned, forKey: .isMinotaurStartPinned)
        try container.encodeIfPresent(solverSummary, forKey: .solverSummary)
        try container.encodeIfPresent(generation, forKey: .generation)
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
    /// Minotaur steps blocked or diverted by raised spikes.
    public var minotaurSpikeBlocks: Int
    /// Minotaur steps changed by weight-plate doors.
    public var minotaurPlateSteps: Int
    /// Optimal-route turns where the player faced a real choice
    /// (`docs/levels/decision-interest.md`).
    public var decisionTurns: Int
    /// Trap options (survive the turn, can never win) at those turns.
    public var trapOptions: Int
    /// States reachable from the start by legal, non-fatal turns.
    public var reachableStates: Int
    /// Reachable states from which Theseus can never win.
    public var doomedStates: Int
    /// Spikes the best route never uses.
    public var unusedSpikes: Int
    /// Weight plates the best route never uses.
    public var unusedPlates: Int
    /// Route turns where a Medusa face forbade a move the walls allow.
    public var gazeTurns: Int
    /// Medusa faces the best route never feels.
    public var unusedMedusas: Int
    /// Newer mechanisms the best route never uses.
    public var unusedMechanisms: Int

    public init(
        turnsToExit: Int,
        interest: Int,
        minotaurActiveTurns: Int,
        minotaurBlockedSteps: Int,
        waits: Int,
        minotaurSpikeBlocks: Int = 0,
        minotaurPlateSteps: Int = 0,
        decisionTurns: Int = 0,
        trapOptions: Int = 0,
        reachableStates: Int = 0,
        doomedStates: Int = 0,
        unusedSpikes: Int = 0,
        unusedPlates: Int = 0,
        gazeTurns: Int = 0,
        unusedMedusas: Int = 0,
        unusedMechanisms: Int = 0,
    ) {
        self.turnsToExit = turnsToExit
        self.moveCount = turnsToExit + 1
        self.interest = interest
        self.minotaurActiveTurns = minotaurActiveTurns
        self.minotaurBlockedSteps = minotaurBlockedSteps
        self.waits = waits
        self.minotaurSpikeBlocks = minotaurSpikeBlocks
        self.minotaurPlateSteps = minotaurPlateSteps
        self.decisionTurns = decisionTurns
        self.trapOptions = trapOptions
        self.reachableStates = reachableStates
        self.doomedStates = doomedStates
        self.unusedSpikes = unusedSpikes
        self.unusedPlates = unusedPlates
        self.gazeTurns = gazeTurns
        self.unusedMedusas = unusedMedusas
        self.unusedMechanisms = unusedMechanisms
    }

    private enum CodingKeys: String, CodingKey {
        case turnsToExit
        case moveCount
        case interest
        case minotaurActiveTurns
        case minotaurBlockedSteps
        case waits
        case minotaurSpikeBlocks
        case minotaurPlateSteps
        case decisionTurns
        case trapOptions
        case reachableStates
        case doomedStates
        case unusedSpikes
        case unusedPlates
        case gazeTurns
        case unusedMedusas
        case unusedMechanisms
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.turnsToExit = try container.decode(Int.self, forKey: .turnsToExit)
        self.moveCount = try container.decode(Int.self, forKey: .moveCount)
        self.interest = try container.decode(Int.self, forKey: .interest)
        self.minotaurActiveTurns = try container.decode(Int.self, forKey: .minotaurActiveTurns)
        self.minotaurBlockedSteps = try container.decode(Int.self, forKey: .minotaurBlockedSteps)
        self.waits = try container.decode(Int.self, forKey: .waits)
        self.minotaurSpikeBlocks = try container.decodeIfPresent(Int.self, forKey: .minotaurSpikeBlocks) ?? 0
        self.minotaurPlateSteps = try container.decodeIfPresent(Int.self, forKey: .minotaurPlateSteps) ?? 0
        self.decisionTurns = try container.decodeIfPresent(Int.self, forKey: .decisionTurns) ?? 0
        self.trapOptions = try container.decodeIfPresent(Int.self, forKey: .trapOptions) ?? 0
        self.reachableStates = try container.decodeIfPresent(Int.self, forKey: .reachableStates) ?? 0
        self.doomedStates = try container.decodeIfPresent(Int.self, forKey: .doomedStates) ?? 0
        self.unusedSpikes = try container.decodeIfPresent(Int.self, forKey: .unusedSpikes) ?? 0
        self.unusedPlates = try container.decodeIfPresent(Int.self, forKey: .unusedPlates) ?? 0
        self.gazeTurns = try container.decodeIfPresent(Int.self, forKey: .gazeTurns) ?? 0
        self.unusedMedusas = try container.decodeIfPresent(Int.self, forKey: .unusedMedusas) ?? 0
        self.unusedMechanisms = try container.decodeIfPresent(Int.self, forKey: .unusedMechanisms) ?? 0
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
