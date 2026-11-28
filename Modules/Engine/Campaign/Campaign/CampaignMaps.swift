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

/// Saved biome maps: built once from the campaign data, then read as is
/// until regenerated (`theseus-level maps`).
public enum CampaignMaps {
    public enum Status: Equatable, Sendable {
        case current
        case built
    }

    /// Builds and saves the maps that are missing or stale (all of them
    /// with `force`). Returns each biome's status, in order.
    public static func regenerate(_ campaign: Campaign, biomes only: Set<String> = [], force: Bool = false) throws -> [(biome: String, status: Status)] {
        var report: [(biome: String, status: Status)] = []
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
