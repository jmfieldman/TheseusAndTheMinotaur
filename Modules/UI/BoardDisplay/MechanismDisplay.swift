//
//  MechanismDisplay.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// The newer mechanics as the board draws them, in their current state
/// (`docs/engineering/mechanics-build-log.md`).
public struct MechanismDisplay: Equatable, Sendable {
    /// Chasm tiles right now: pits with no floor over them, collapsed floors.
    public var chasms: [Tile] = []
    /// Crumbling floors still standing.
    public var crumbling: [Tile] = []
    public var ice: [Tile] = []
    public var conveyors: [ConveyorBelt] = []
    public var teleporters: [TeleporterPair] = []
    public var togglePlates: [TogglePlate] = []
    public var toggleLinks: [ToggleLink] = []
    /// The plate pressed last in each toggle group (absent: at rest).
    public var lastPressed: [Int: ToggleRole] = [:]
    public var gates: [Edge] = []
    public var lockedGates: Set<Edge> = []
    /// Grooves with `box` at the box's current offset.
    public var grooves: [Groove] = []
    /// Manual turnstiles with their current arms.
    public var turnstiles: [Turnstile] = []
    public var rotors: [Rotor] = []
    /// Moving floors' paths.
    public var floorPaths: [MovingFloor] = []
    /// Where the moving floors are now.
    public var floors: [Tile] = []
    /// Tiles the current tool has selected (drawn with a ring).
    public var selectedTiles: [Tile] = []

    public init() {}

    /// A level's mechanisms at the start.
    public init(level: Level) {
        let features = level.features
        let mechanisms = features.mechanisms
        let floorTiles = Set(mechanisms.movingFloors.map { $0.tile(after: 0) })
        self.chasms = features.tiles(with: .pit).filter { !floorTiles.contains($0) }
        self.crumbling = features.tiles(with: .crumbling)
        self.ice = features.tiles(with: .ice)
        self.conveyors = features.conveyors
        self.teleporters = features.teleporters
        self.togglePlates = features.togglePlates
        self.toggleLinks = mechanisms.toggleLinks
        self.gates = mechanisms.gates.map(\.edge)
        self.grooves = mechanisms.grooves
        self.turnstiles = mechanisms.turnstiles
        self.rotors = mechanisms.rotors
        self.floorPaths = mechanisms.movingFloors
        self.floors = mechanisms.movingFloors.map { $0.tile(after: 0) }
    }

    public var isEmpty: Bool {
        self == MechanismDisplay()
    }

    /// The tint index of a toggle group (shared by its plates and links).
    public func toggleTintIndex(_ group: Int) -> Int {
        let groups = Array(Set(togglePlates.map(\.group)).union(toggleLinks.map(\.group))).sorted()
        return groups.firstIndex(of: group) ?? 0
    }
}
