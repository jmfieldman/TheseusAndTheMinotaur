//
//  CampaignFiles.swift
//  Copyright © 2026 Theseus.
//

import SaveSlots

/// A point on a map, in tiles (x east, y south).
public struct MapPoint: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// What opens a biome: a number of wreaths (white and gold both count) and,
/// optionally, a number of those that must be gold.
public struct BiomeGate: Hashable, Codable, Sendable {
    public var wreaths: Int
    public var gold: Int

    public init(wreaths: Int = 0, gold: Int = 0) {
        self.wreaths = wreaths
        self.gold = gold
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.wreaths = try container.decodeIfPresent(Int.self, forKey: .wreaths) ?? 0
        self.gold = try container.decodeIfPresent(Int.self, forKey: .gold) ?? 0
    }
}

/// `campaign.json`: the Crete map.
public struct CampaignManifest: Hashable, Codable, Sendable {
    public struct Entry: Hashable, Codable, Sendable {
        /// The biome's folder, relative to the campaign folder. It is also
        /// the biome's id.
        public var folder: String
        /// The biome's marker on the Crete map.
        public var position: MapPoint
        public var requires: BiomeGate?

        public init(folder: String, position: MapPoint, requires: BiomeGate? = nil) {
            self.folder = folder
            self.position = position
            self.requires = requires
        }
    }

    public var title: String
    /// The first biome (the tutorial); always open.
    public var start: String
    public var biomes: [Entry]
    /// The Crete map's own glue data (terrain, paths, decor); free-form
    /// until the map renderer defines it.
    public var map: JSONValue?

    public init(title: String, start: String, biomes: [Entry], map: JSONValue? = nil) {
        self.title = title
        self.start = start
        self.biomes = biomes
        self.map = map
    }
}

/// `biome.json`: one biome map.
public struct BiomeManifest: Hashable, Codable, Sendable {
    public struct Slot: Hashable, Codable, Sendable {
        public var id: String
        /// The level's north-west corner on the biome map.
        public var position: MapPoint

        public init(id: String, position: MapPoint) {
            self.id = id
            self.position = position
        }
    }

    public var name: String
    /// A voxel `BiomeCatalog` id: the look of the biome's levels and map.
    public var style: String
    /// Levels in difficulty order.
    public var levels: [Slot]
    /// How many levels past the solved count are open (0 = linear).
    public var window: Int
    /// The share of levels to solve for the white wreath (0 < share ≤ 1).
    public var wreath: Double
    /// The biome map's glue data between the levels; free-form for now.
    public var map: JSONValue?

    public static let defaultWindow = 2
    public static let defaultWreath = 0.6

    public init(name: String, style: String, levels: [Slot], window: Int = defaultWindow, wreath: Double = defaultWreath, map: JSONValue? = nil) {
        self.name = name
        self.style = style
        self.levels = levels
        self.window = window
        self.wreath = wreath
        self.map = map
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.style = try container.decode(String.self, forKey: .style)
        self.levels = try container.decode([Slot].self, forKey: .levels)
        self.window = try container.decodeIfPresent(Int.self, forKey: .window) ?? Self.defaultWindow
        self.wreath = try container.decodeIfPresent(Double.self, forKey: .wreath) ?? Self.defaultWreath
        self.map = try container.decodeIfPresent(JSONValue.self, forKey: .map)
    }
}
