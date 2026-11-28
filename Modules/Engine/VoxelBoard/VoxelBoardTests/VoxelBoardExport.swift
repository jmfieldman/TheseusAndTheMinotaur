//
//  VoxelBoardExport.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import Testing
import VoxelBoard

/// `make voxels`: saves a `<id>.voxels` board next to every level JSON in
/// `THESEUS_VOXEL_EXPORT` (the repo's `Levels/`, subfolders included), so each level looks the
/// same for everyone. Current boards are left alone; a stale one is rebuilt
/// in the biome it was saved with, or in its campaign biome's style (the
/// `style` in a `biome.json` beside it). Skipped in normal test runs.
struct VoxelBoardExport {
    static let folder = ProcessInfo.processInfo.environment["THESEUS_VOXEL_EXPORT"].map { URL(fileURLWithPath: $0) }

    @Test(.enabled(if: folder != nil))
    func exportBoardsForEveryLevel() throws {
        let folder = try #require(Self.folder)
        for file in LevelDirectory(root: folder).scan().files {
            // Campaign folders also hold campaign.json and biome.json.
            guard !["campaign.json", "biome.json", VoxelMapFile.headerName].contains(file.url.lastPathComponent) else {
                continue
            }

            let level = try LevelCoding.decode(Data(contentsOf: file.url))
            let directory = file.url.deletingLastPathComponent()
            let target = VoxelBoardFile.url(for: level.id, in: directory)
            let wanted = Self.biomeStyle(in: directory).flatMap(BiomeCatalog.biome(id:))
            if let data = try? Data(contentsOf: target), let saved = try? VoxelBoardFile.decode(data), VoxelBoardFile.isCurrent(saved, for: level),
               wanted == nil || saved.biomeID == wanted?.id
            {
                continue
            }

            let board = VoxelBoardFile.loadOrBuild(level, folder: directory, biome: wanted)
            try VoxelBoardFile.encode(board).write(to: target, options: .atomic)
        }
    }

    /// The `style` of a campaign `biome.json` in `directory`, if there is one.
    static func biomeStyle(in directory: URL) -> String? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("biome.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        return object["style"] as? String
    }
}
