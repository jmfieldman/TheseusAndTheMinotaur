//
//  CampaignMaps.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import VoxelBoard

public extension CampaignZone {
    /// The voxel biome the zone's ground and levels are drawn in.
    var voxelBiome: any Biome {
        BiomeCatalog.biome(id: style) ?? BiomeCatalog.fallback
    }
}

public extension Campaign {
    /// The climb's segments, bottom zone first (``ClimbLayout``).
    var climb: (segments: [ClimbLayout.Segment], height: Int) {
        let zones = zones.map { zone in
            ClimbLayout.Zone(
                id: zone.id,
                biome: zone.voxelBiome,
                entries: zone.levels.map { MapLayout.Entry(level: $0.level, x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded())) },
            )
        }
        return ClimbLayout.segments(zones, width: width, seed: seed)
    }

    /// Where a zone's map segment is saved: `<zone>/map/`.
    func mapFolder(of zone: CampaignZone) -> URL? {
        folder(of: zone).map(VoxelMapFile.folder(in:))
    }
}

/// Saved map segments: built once from the campaign data, then read as is
/// until regenerated (`theseus-level maps`).
public enum CampaignMaps {
    public enum Status: Equatable, Sendable {
        case current
        case built
    }

    /// Builds and saves the zone segments that are missing or stale (all of
    /// them with `force`). Returns each zone's status, bottom first.
    public static func regenerate(_ campaign: Campaign, zones only: Set<String> = [], force: Bool = false) throws -> [(zone: String, status: Status)] {
        var report: [(zone: String, status: Status)] = []
        for (zone, segment) in zip(campaign.zones, campaign.climb.segments) where only.isEmpty || only.contains(zone.id) {
            guard let folder = campaign.mapFolder(of: zone) else {
                continue
            }

            if !force, let header = try? VoxelMapFile.readHeader(in: folder), header.isCurrent(for: segment.layout, biome: segment.biome) {
                report.append((zone.id, .current))
                continue
            }

            let map = MapBoardBuilder().build(segment.layout, biome: segment.biome)
            try VoxelMapFile.write(map, to: folder)
            report.append((zone.id, .built))
        }
        return report
    }

    /// Each zone's saved segment header if it's current, else nil, bottom
    /// zone first.
    public static func currentHeaders(_ campaign: Campaign) -> [VoxelMapHeader?] {
        zip(campaign.zones, campaign.climb.segments).map { zone, segment in
            guard let folder = campaign.mapFolder(of: zone), let header = try? VoxelMapFile.readHeader(in: folder),
                  header.isCurrent(for: segment.layout, biome: segment.biome)
            else {
                return nil
            }

            return header
        }
    }
}
