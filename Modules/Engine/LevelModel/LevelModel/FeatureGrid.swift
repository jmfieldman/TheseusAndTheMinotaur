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

    /// Every feature kind, with the name used in level files.
    public static let named: [(TileFeatures, String)] = [(.spikes, "spikes")]

    public var names: [String] {
        Self.named.filter { contains($0.0) }.map(\.1)
    }
}

/// The features of every tile on a board, one byte per tile.
public struct FeatureGrid: Hashable, Sendable {
    public let width: Int
    public let height: Int
    @usableFromInline var cells: [UInt8]

    public init(width: Int, height: Int) {
        precondition(width > 0 && height > 0, "FeatureGrid needs a positive size")
        self.width = width
        self.height = height
        self.cells = [UInt8](repeating: 0, count: width * height)
    }

    @inlinable
    public func contains(_ tile: Tile) -> Bool {
        tile.x >= 0 && tile.y >= 0 && tile.x < width && tile.y < height
    }

    /// The features on `tile` (empty off the board).
    @inlinable
    public subscript(tile: Tile) -> TileFeatures {
        get {
            contains(tile) ? TileFeatures(rawValue: cells[tile.x + tile.y * width]) : []
        }
        set {
            if contains(tile) {
                cells[tile.x + tile.y * width] = newValue.rawValue
            }
        }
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

    /// A copy resized to `width` × `height`, keeping features that still fit.
    public func resized(width newWidth: Int, height newHeight: Int) -> FeatureGrid {
        var grid = FeatureGrid(width: newWidth, height: newHeight)
        for tile in occupiedTiles where grid.contains(tile) {
            grid[tile] = self[tile]
        }
        return grid
    }
}

// MARK: - Codable

/// Stored as a sparse list: `[{ "x": 2, "y": 3, "kinds": ["spikes"] }]`.
extension FeatureGrid {
    struct Record: Codable {
        var x: Int
        var y: Int
        var kinds: [String]
    }

    var records: [Record] {
        occupiedTiles.map { Record(x: $0.x, y: $0.y, kinds: self[$0].names) }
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
        }
    }
}

enum FeatureDecodingError: Error {
    case unknownKind(String)
}
