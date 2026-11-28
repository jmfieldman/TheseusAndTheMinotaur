//
//  CampaignMaps.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import SaveSlots
import VoxelBoard

/// A biome map's layout from `biome.json`: level positions, plus the
/// optional `map` block:
///
/// ```json
/// "map": { "width": 18, "height": 40, "seed": 2, "paths": [[[3, 9], [3, 14], [10, 14]]] }
/// ```
///
/// Width and height default to the levels' extent plus room; paths default
/// to exit-to-entrance between consecutive levels.
public extension CampaignBiome {
    var mapLayout: MapLayout {
        let entries = levels.map { MapLayout.Entry(level: $0.level, x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded())) }
        let fitted = MapLayout.fittedSize(entries)
        let paths: [[SIMD2<Int>]] = map?["paths"]?.array?.compactMap { line in
            line.array?.compactMap { point in
                guard let xy = point.array, xy.count == 2, let x = xy[0].int, let y = xy[1].int else {
                    return nil
                }

                return SIMD2(x, y)
            }
        } ?? []
        return MapLayout(
            id: id,
            width: map?["width"]?.int ?? fitted.width,
            height: map?["height"]?.int ?? fitted.height,
            entries: entries,
            paths: paths,
            seed: map?["seed"]?.int ?? 0,
        )
    }

    /// The voxel biome the map and its levels are drawn in.
    var voxelBiome: any Biome {
        BiomeCatalog.biome(id: style) ?? BiomeCatalog.fallback
    }
}

/// The Crete map's layout from `campaign.json`: each biome's `position` is
/// the center of its podium; the optional `map` block sets `width`,
/// `height` and `seed`.
public extension Campaign {
    var creteLayout: CreteLayout {
        let sites = biomes.map { CreteLayout.Site(id: $0.id, biome: $0.voxelBiome, x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded())) }
        let fitted = CreteLayout.fittedSize(sites)
        return CreteLayout(id: slug, width: map?["width"]?.int ?? fitted.width, height: map?["height"]?.int ?? fitted.height, sites: sites, seed: map?["seed"]?.int ?? 0)
    }

    /// Where the Crete map is saved: `<campaign>/map/`.
    var creteFolder: URL? {
        directory.map(VoxelMapFile.folder(in:))
    }
}

/// Saved biome maps: built once from the campaign data, then read as is
/// until regenerated (`theseus-level maps`).
public enum CampaignMaps {
    public enum Status: Equatable, Sendable {
        case current
        case built
    }

    /// Builds and saves the maps that are missing or stale (all of them
    /// with `force`). Returns each biome's status, in order.
    /// The Crete map is reported as "crete" (it's built unless `only`
    /// names biomes without "crete").
    public static func regenerate(_ campaign: Campaign, biomes only: Set<String> = [], force: Bool = false) throws -> [(biome: String, status: Status)] {
        var report: [(biome: String, status: Status)] = []
        if only.isEmpty || only.contains(creteID), let folder = campaign.creteFolder {
            let layout = campaign.creteLayout
            if !force, let header = try? VoxelMapFile.readHeader(in: folder), header.isCurrent(for: layout) {
                report.append((creteID, .current))
            } else {
                try VoxelMapFile.write(CreteMapBuilder().build(layout), to: folder)
                report.append((creteID, .built))
            }
        }
        for biome in campaign.biomes where only.isEmpty || only.contains(biome.id) {
            guard let folder = campaign.folder(of: biome) else {
                continue
            }

            let mapFolder = VoxelMapFile.folder(in: folder)
            let layout = biome.mapLayout
            if !force, let header = try? VoxelMapFile.readHeader(in: mapFolder), header.isCurrent(for: layout, biome: biome.voxelBiome) {
                report.append((biome.id, .current))
                continue
            }

            let map = MapBoardBuilder().build(layout, biome: biome.voxelBiome)
            try VoxelMapFile.write(map, to: mapFolder)
            report.append((biome.id, .built))
        }
        return report
    }

    /// The name `regenerate` reports the Crete map under.
    public static let creteID = "crete"

    /// The saved Crete map header if it's current, else nil.
    public static func currentCreteHeader(_ campaign: Campaign) -> VoxelMapHeader? {
        guard let folder = campaign.creteFolder, let header = try? VoxelMapFile.readHeader(in: folder), header.isCurrent(for: campaign.creteLayout) else {
            return nil
        }

        return header
    }

    /// The saved map header if it's current for the biome's data, else nil.
    public static func currentHeader(_ campaign: Campaign, biome: CampaignBiome) -> VoxelMapHeader? {
        guard let folder = campaign.folder(of: biome), let header = try? VoxelMapFile.readHeader(in: VoxelMapFile.folder(in: folder)),
              header.isCurrent(for: biome.mapLayout, biome: biome.voxelBiome)
        else {
            return nil
        }

        return header
    }
}
