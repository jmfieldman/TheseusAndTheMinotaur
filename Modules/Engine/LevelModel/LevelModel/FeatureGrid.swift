//
//  FeatureGrid.swift
//  Copyright © 2026 Theseus.
//

/// Environmental features on one tile. An option set, so a tile *can* hold
/// several features; the generator never stacks them (see
/// `docs/features/feature-catalog.md`), but the data model allows it.
public struct TileFeatures: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// A spike trap (`docs/features/spike-trap.md`).
    public static let spikes = TileFeatures(rawValue: 1 << 0)
    /// A weight plate: down while occupied, flipping its linked edges
    /// (`docs/features/weight-plate.md`).
    public static let plate = TileFeatures(rawValue: 1 << 1)

    /// Every feature kind, with the name used in level files.
    public static let named: [(TileFeatures, String)] = [(.spikes, "spikes"), (.plate, "plate")]

    public var names: [String] {
        Self.named.filter { contains($0.0) }.map(\.1)
    }
}

/// A weight plate's link to one interior edge. The edge's own wall bit is
/// the link's rest state: a wall at rest is a door (opens while the plate
/// is down), an opening a gate (closes while it's down).
public struct PlateLink: Hashable, Sendable {
    public let plate: Tile
    public let edge: Edge

    public init(plate: Tile, edge: Edge) {
        self.plate = plate
        self.edge = edge
    }
}

/// A Medusa face hung on the `side` wall of `tile`, looking into `tile` and
/// on in the direction `side.opposite` (`docs/features/medusa-wall.md`).
/// A wall can carry a face on each of its two sides.
public struct MedusaFace: Hashable, Sendable, CustomStringConvertible {
    public let tile: Tile
    public let side: Direction

    public init(tile: Tile, side: Direction) {
        self.tile = tile
        self.side = side
    }

    /// The way the gaze travels.
    public var gaze: Direction {
        side.opposite
    }

    /// The wall the face hangs on.
    public var edge: Edge {
        Edge(tile: tile, side: side)
    }

    public var description: String {
        "medusa \(tile).\(side.name)"
    }
}

/// The features of every tile on a board, one byte per tile, plus a
/// generator lock per tile and the weight plates' edge links. A locked
/// tile's contents (features, or emptiness, and a plate's links) are never
/// changed by the generator; see `docs/features/feature-locks-and-limits.md`.
public struct FeatureGrid: Hashable, Sendable {
    public let width: Int
    public let height: Int
    @usableFromInline var cells: [UInt8]
    @usableFromInline var locks: [Bool]
    /// Plate links, at most one per edge, sorted by plate then edge.
    public private(set) var links: [PlateLink] = []
    /// Medusa faces, sorted by tile then side.
    public private(set) var medusas: [MedusaFace] = []

    public init(width: Int, height: Int) {
        precondition(width > 0 && height > 0, "FeatureGrid needs a positive size")
        self.width = width
        self.height = height
        self.cells = [UInt8](repeating: 0, count: width * height)
        self.locks = [Bool](repeating: false, count: width * height)
    }

    /// Whether the generator must leave `tile` exactly as it is.
    @inlinable
    public func isLocked(_ tile: Tile) -> Bool {
        contains(tile) && locks[tile.x + tile.y * width]
    }

    public mutating func setLocked(_ tile: Tile, _ locked: Bool) {
        if contains(tile) {
            locks[tile.x + tile.y * width] = locked
        }
    }

    /// Every locked tile, row by row.
    public var lockedTiles: [Tile] {
        var tiles: [Tile] = []
        for y in 0 ..< height {
            for x in 0 ..< width where locks[x + y * width] {
                tiles.append(Tile(x: x, y: y))
            }
        }
        return tiles
    }

    @inlinable
    public func contains(_ tile: Tile) -> Bool {
        tile.x >= 0 && tile.y >= 0 && tile.x < width && tile.y < height
    }

    /// The features on `tile` (empty off the board). Removing a plate
    /// removes its links.
    public subscript(tile: Tile) -> TileFeatures {
        get {
            contains(tile) ? TileFeatures(rawValue: cells[tile.x + tile.y * width]) : []
        }
        set {
            if contains(tile) {
                cells[tile.x + tile.y * width] = newValue.rawValue
                if !newValue.contains(.plate) {
                    links.removeAll { $0.plate == tile }
                }
            }
        }
    }

    // MARK: Plates

    /// Every weight plate, row by row.
    public var plates: [Tile] {
        tiles(with: .plate)
    }

    /// The edges linked to the plate on `plate`.
    public func links(of plate: Tile) -> [Edge] {
        links.filter { $0.plate == plate }.map(\.edge)
    }

    /// The plate linked to `edge`, if any.
    public func plate(linking edge: Edge) -> Tile? {
        links.first { $0.edge == edge }?.plate
    }

    /// Links `edge` to the plate on `plate` (moving it off any other plate),
    /// or unlinks it when `plate` is `nil`. Ignored unless `plate` holds a
    /// plate and `edge` is interior.
    public mutating func setLink(_ edge: Edge, to plate: Tile?) {
        links.removeAll { $0.edge == edge }
        guard let plate, self[plate].contains(.plate), contains(edge.tile), contains(edge.neighbor) else {
            return
        }

        links.append(PlateLink(plate: plate, edge: edge))
        links.sort(by: Self.linkOrder)
    }

    /// Replaces every link at once (the generator's fast path); links that
    /// aren't valid are dropped, as with ``setLink(_:to:)``.
    public mutating func setLinks(_ newLinks: [PlateLink]) {
        var seen = Set<Edge>()
        links = newLinks.filter { link in
            self[link.plate].contains(.plate) && contains(link.edge.tile) && contains(link.edge.neighbor) && seen.insert(link.edge).inserted
        }
        links.sort(by: Self.linkOrder)
    }

    // MARK: Medusa faces

    /// Whether a face hangs on the `side` wall of `tile`, looking into it.
    public func hasMedusa(_ face: MedusaFace) -> Bool {
        medusas.contains(face)
    }

    /// The faces on either side of `edge`.
    public func medusas(on edge: Edge) -> [MedusaFace] {
        medusas.filter { $0.edge == edge }
    }

    /// Adds or removes a face. Faces off the board are ignored; whether a
    /// wall is there is the level's concern (`Level.issues`).
    public mutating func setMedusa(_ face: MedusaFace, _ present: Bool) {
        medusas.removeAll { $0 == face }
        if present, contains(face.tile) {
            medusas.append(face)
            medusas.sort(by: Self.medusaOrder)
        }
    }

    /// Replaces every face at once (the generator's fast path).
    public mutating func setMedusas(_ faces: [MedusaFace]) {
        medusas = Array(Set(faces.filter { contains($0.tile) })).sorted(by: Self.medusaOrder)
    }

    static func medusaOrder(_ lhs: MedusaFace, _ rhs: MedusaFace) -> Bool {
        (lhs.tile.y, lhs.tile.x, lhs.side.rawValue) < (rhs.tile.y, rhs.tile.x, rhs.side.rawValue)
    }

    static func linkOrder(_ lhs: PlateLink, _ rhs: PlateLink) -> Bool {
        (lhs.plate.y, lhs.plate.x, lhs.edge.tile.y, lhs.edge.tile.x, lhs.edge.side.rawValue)
            < (rhs.plate.y, rhs.plate.x, rhs.edge.tile.y, rhs.edge.tile.x, rhs.edge.side.rawValue)
    }

    /// Every tile with at least one feature, row by row.
    public var occupiedTiles: [Tile] {
        var tiles: [Tile] = []
        for y in 0 ..< height {
            for x in 0 ..< width where cells[x + y * width] != 0 {
                tiles.append(Tile(x: x, y: y))
            }
        }
        return tiles
    }

    /// Tiles that have `feature`.
    public func tiles(with feature: TileFeatures) -> [Tile] {
        occupiedTiles.filter { self[$0].contains(feature) }
    }

    public var isEmpty: Bool {
        cells.allSatisfy { $0 == 0 }
    }

    /// A copy resized to `width` × `height`, keeping features and locks
    /// that still fit.
    public func resized(width newWidth: Int, height newHeight: Int) -> FeatureGrid {
        var grid = FeatureGrid(width: newWidth, height: newHeight)
        for tile in occupiedTiles where grid.contains(tile) {
            grid[tile] = self[tile]
        }
        for tile in lockedTiles where grid.contains(tile) {
            grid.setLocked(tile, true)
        }
        grid.setLinks(links)
        grid.setMedusas(medusas)
        return grid
    }
}

// MARK: - Codable

/// Stored as a sparse list:
/// `[{ "x": 2, "y": 3, "kinds": ["plate"], "locked": true, "links": [{ "x": 2, "y": 4, "side": "east" }] }]`.
/// A locked empty tile has an empty `kinds` list. Links are a plate's
/// normalized edges.
extension FeatureGrid {
    struct LinkRecord: Codable {
        var x: Int
        var y: Int
        var side: Direction
    }

    struct Record: Codable {
        var x: Int
        var y: Int
        var kinds: [String]
        var locked: Bool?
        var links: [LinkRecord]?
        /// Sides of this tile whose walls carry a Medusa face looking in.
        var medusa: [Direction]?
    }

    var records: [Record] {
        var records: [Record] = []
        for y in 0 ..< height {
            for x in 0 ..< width {
                let tile = Tile(x: x, y: y)
                let faces = medusas.filter { $0.tile == tile }.map(\.side)
                guard cells[x + y * width] != 0 || locks[x + y * width] || !faces.isEmpty else {
                    continue
                }

                let linked = links(of: tile).map { LinkRecord(x: $0.tile.x, y: $0.tile.y, side: $0.side) }
                records.append(Record(
                    x: x,
                    y: y,
                    kinds: self[tile].names,
                    locked: isLocked(tile) ? true : nil,
                    links: linked.isEmpty ? nil : linked,
                    medusa: faces.isEmpty ? nil : faces,
                ))
            }
        }
        return records
    }

    init(width: Int, height: Int, records: [Record]) throws {
        self.init(width: width, height: height)
        for record in records {
            var features: TileFeatures = []
            for kind in record.kinds {
                guard let feature = TileFeatures.named.first(where: { $0.1 == kind })?.0 else {
                    throw FeatureDecodingError.unknownKind(kind)
                }

                features.insert(feature)
            }
            self[Tile(x: record.x, y: record.y)] = features
            setLocked(Tile(x: record.x, y: record.y), record.locked ?? false)
        }
        var decoded: [PlateLink] = []
        for record in records {
            for link in record.links ?? [] {
                decoded.append(PlateLink(plate: Tile(x: record.x, y: record.y), edge: Edge(tile: Tile(x: link.x, y: link.y), side: link.side)))
            }
        }
        setLinks(decoded)
        setMedusas(records.flatMap { record in
            (record.medusa ?? []).map { MedusaFace(tile: Tile(x: record.x, y: record.y), side: $0) }
        })
    }
}

enum FeatureDecodingError: Error {
    case unknownKind(String)
}
