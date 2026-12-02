//
//  ClimbLayout.swift
//  Copyright © 2026 Theseus.
//

/// Stacks a climb's zones into map segments (`docs/design/the-climb.md`).
///
/// Every zone is one ``MapLayout`` built and saved on its own. Its frame,
/// top to bottom:
///
/// - `band` rows it builds but crops (the zone above saves them, blended);
///   none for the top zone;
/// - `topPad` rows of ground (``MapLayout/topRoom`` for the top zone,
///   ``zonePad`` otherwise);
/// - its levels, at their zone-local positions;
/// - `bottomPad` rows: ``zonePad`` then the transition band, which blends
///   into the zone below (``MapLayout/bottomRoom`` for the first zone).
///
/// The saved segments, stacked, make the whole climb with no gaps.
public enum ClimbLayout {
    /// The transition band between zones, tiles.
    public static let band = 6
    /// Ground between a zone's levels and its band, tiles.
    public static let zonePad = 3

    /// One zone's input: levels at zone-local tile positions (y down from
    /// the zone's first row of levels), bottom zone first.
    public struct Zone: Sendable {
        public var id: String
        public var biome: any Biome
        /// In play order; the first is the lowest.
        public var entries: [MapLayout.Entry]

        public init(id: String, biome: any Biome, entries: [MapLayout.Entry]) {
            self.id = id
            self.biome = biome
            self.entries = entries
        }
    }

    /// One zone's place in the climb.
    public struct Segment: Sendable {
        public var id: String
        public var biome: any Biome
        /// What to build (its frame includes the cropped rows).
        public var layout: MapLayout
        /// The saved segment's top row in the climb (0 = the climb's top).
        public var top: Int
        /// The saved height, tiles.
        public var height: Int
        /// Added to a zone-local level y to get its row in the climb.
        public var levelOffset: Int
    }

    /// The segments, bottom zone first, and the climb's height.
    public static func segments(_ zones: [Zone], width: Int, seed: Int = 0) -> (segments: [Segment], height: Int) {
        let count = zones.count
        // Frames first (cropTop, pads, heights), then positions top down.
        struct Frame {
            var cropTop, topPad, bottomPad, content: Int
            var saved: Int {
                topPad + content + bottomPad
            }
        }
        let frames = zones.indices.map { z in
            let content = zones[z].entries.map { $0.y + $0.level.height }.max() ?? 0
            return Frame(
                cropTop: z < count - 1 ? band : 0,
                topPad: z == count - 1 ? MapLayout.topRoom : zonePad,
                bottomPad: z == 0 ? MapLayout.bottomRoom : zonePad + band,
                content: content,
            )
        }
        let height = frames.reduce(0) { $0 + $1.saved }

        // Frame layouts without blends or links.
        var layouts: [MapLayout] = []
        var tops: [Int] = []
        var top = height
        for (z, zone) in zones.enumerated() {
            let f = frames[z]
            top -= f.saved
            tops.append(top)
            let shift = f.cropTop + f.topPad
            layouts.append(MapLayout(
                id: zone.id,
                width: width,
                height: f.cropTop + f.saved,
                entries: zone.entries.map { MapLayout.Entry(level: $0.level, x: $0.x, y: $0.y + shift) },
                seed: seed,
                cropTop: f.cropTop,
            ))
        }

        // The path from each zone's last level to the next zone's first,
        // drawn by both, each in its own frame.
        var segments: [Segment] = []
        for z in zones.indices {
            var layout = layouts[z]
            if z > 0 {
                layout.blend = MapLayout.Blend(biome: zones[z - 1].biome, below: layouts[z - 1], rows: band)
                if let from = layouts[z - 1].entries.last, let to = layout.entries.first {
                    layout.links.append((moved(from, from: tops[z - 1] - layouts[z - 1].cropTop, to: tops[z] - layout.cropTop), to))
                }
            }
            if z < count - 1, let from = layout.entries.last, let to = layouts[z + 1].entries.first {
                layout.links.append((from, moved(to, from: tops[z + 1] - layouts[z + 1].cropTop, to: tops[z] - layout.cropTop)))
            }
            let f = frames[z]
            segments.append(Segment(id: zones[z].id, biome: zones[z].biome, layout: layout, top: tops[z], height: f.saved, levelOffset: tops[z] + f.topPad))
        }
        return (segments, height)
    }

    /// An entry from one frame (whose row 0 is climb row `from`) in another.
    private static func moved(_ entry: MapLayout.Entry, from: Int, to: Int) -> MapLayout.Entry {
        MapLayout.Entry(level: entry.level, x: entry.x, y: entry.y + from - to)
    }
}
