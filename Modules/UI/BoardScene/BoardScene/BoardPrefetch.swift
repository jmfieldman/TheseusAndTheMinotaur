//
//  BoardPrefetch.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import VoxelBoard

/// Starts meshing a level's board before its screen exists, so the board is
/// ready when the map's zoom ends. The next board scene that loads the same
/// level takes the result.
@MainActor
public enum BoardPrefetch {
    private static var pending: [String: (level: Level, task: Task<PreparedBoard, Never>)] = [:]

    /// Begins preparing `level`'s board from `source` (its saved board).
    public static func start(_ level: Level, source: @escaping @Sendable (Level) -> VoxelBoard) {
        guard pending[level.id]?.level != level else {
            return
        }

        pending[level.id] = (level, Task.detached(priority: .userInitiated) { PreparedBoard(source(level)) })
    }

    /// The prepared board for `level`, if one was started.
    static func take(_ level: Level) -> Task<PreparedBoard, Never>? {
        guard let entry = pending.removeValue(forKey: level.id), entry.level == level else {
            return nil
        }

        return entry.task
    }
}
