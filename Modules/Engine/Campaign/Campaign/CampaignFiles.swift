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

/// `campaign.json`: the climb (`docs/design/the-climb.md#Data`).
public struct CampaignManifest: Hashable, Codable, Sendable {
    public var title: String
    /// Zone folders, bottom to top (the first holds the first level).
    public var zones: [String]
    /// The climb's width in tiles, the same for every zone.
    public var width: Int
    /// The unlock window over the whole climb.
    public var window: Int
    /// Varies the ground of every zone; change it to reroll the climb.
    public var seed: Int

    public static let defaultWidth = 20
    public static let defaultWindow = 3

    public init(title: String, zones: [String], width: Int = defaultWidth, window: Int = defaultWindow, seed: Int = 0) {
        self.title = title
        self.zones = zones
        self.width = width
        self.window = window
        self.seed = seed
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decode(String.self, forKey: .title)
        self.zones = try container.decode([String].self, forKey: .zones)
        self.width = try container.decodeIfPresent(Int.self, forKey: .width) ?? Self.defaultWidth
        self.window = try container.decodeIfPresent(Int.self, forKey: .window) ?? Self.defaultWindow
        self.seed = try container.decodeIfPresent(Int.self, forKey: .seed) ?? 0
    }
}

/// `zone.json`: one zone of the climb.
public struct ZoneManifest: Hashable, Codable, Sendable {
    public struct Slot: Hashable, Codable, Sendable {
        public var id: String
        /// The level's north-west corner within the zone, tiles (y down
        /// from the zone's top). Leave every level's out to have the zone
        /// laid out automatically (``ZoneLayout``).
        public var position: MapPoint?

        public init(id: String, position: MapPoint? = nil) {
            self.id = id
            self.position = position
        }
    }

    public var name: String
    /// A voxel `BiomeCatalog` id: the look of the zone's ground and levels.
    public var style: String
    /// Levels in play order (the first is the lowest).
    public var levels: [Slot]
    /// Overrides the campaign's unlock window inside this zone (0 = strictly
    /// in order, for the tutorial).
    public var window: Int?
    /// The mechanics this zone teaches (for level design and generation).
    public var introduces: [String]?

    public init(name: String, style: String, levels: [Slot], window: Int? = nil, introduces: [String]? = nil) {
        self.name = name
        self.style = style
        self.levels = levels
        self.window = window
        self.introduces = introduces
    }
}
