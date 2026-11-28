//
//  VoxelBoardExport.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import Testing
import VoxelBoard

/// `make voxels`: saves a `<id>.voxels` board next to every level JSON in
/// `THESEUS_VOXEL_EXPORT` (the repo's `Levels/`), so each level looks the
/// same for everyone. Current boards are left alone; a stale one is rebuilt
/// in the biome it was saved with. Skipped in normal test runs.
struct VoxelBoardExport {
    static let folder = ProcessInfo.processInfo.environment["THESEUS_VOXEL_EXPORT"].map { URL(fileURLWithPath: $0) }

    @Test(.enabled(if: folder != nil))
    func exportBoardsForEveryLevel() throws {
        let folder = try #require(Self.folder)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == LevelCoding.fileExtension {
            let level = try LevelCoding.decode(Data(contentsOf: file))
            let target = VoxelBoardFile.url(for: level.id, in: folder)
            if let data = try? Data(contentsOf: target), let saved = try? VoxelBoardFile.decode(data), VoxelBoardFile.isCurrent(saved, for: level) {
                continue
            }

            let board = VoxelBoardFile.loadOrBuild(level, folder: folder)
            try VoxelBoardFile.encode(board).write(to: target, options: .atomic)
        }
    }
}
