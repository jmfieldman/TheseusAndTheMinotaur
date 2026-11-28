//
//  SaveSlotMerge.swift
//  Copyright © 2026 Theseus.
//

import Foundation

public extension SaveSlot {
    /// Two copies of one slot (two devices, or offline play) made one.
    ///
    /// Progress is a union, so nothing is lost: a level solved in either
    /// copy is solved, and its best is the smaller. Everything else
    /// (`location` above all, and keys this build doesn't know) comes from
    /// the copy played most recently; ties go to `a`. `created` is the
    /// earlier, `version` the higher.
    ///
    /// A deletion marker wins over anything played before it; a game played
    /// after the deletion (in a slot reused since) wins over the marker.
    static func merged(_ a: SaveSlot, _ b: SaveSlot) -> SaveSlot {
        let aTime = a.lastPlayed ?? .distantPast
        let bTime = b.lastPlayed ?? .distantPast
        let (newer, older) = bTime > aTime ? (b, a) : (a, b)
        if newer.isDeleted || older.isDeleted {
            return newer
        }

        var result = newer
        for (key, value) in older.values where result.values[key] == nil {
            result.values[key] = value
        }

        var levels = older.levels
        for (id, record) in newer.levels {
            levels[id] = mergeRecord(newer: record, older: levels[id])
        }
        result.levels = levels

        let createdDates = [a.created, b.created].compactMap(\.self)
        result.created = createdDates.min()
        result.values["version"] = JSONValue(max(a.version, b.version))
        return result
    }

    private static func mergeRecord(newer: JSONValue, older: JSONValue?) -> JSONValue {
        guard var merged = newer.object, let older = older?.object else {
            return newer
        }

        for (key, value) in older where merged[key] == nil {
            merged[key] = value
        }
        let bests = [newer["best"]?.int, older["best"]?.int].compactMap(\.self)
        if let best = bests.min() {
            merged["best"] = JSONValue(best)
        }
        return .object(merged)
    }
}
