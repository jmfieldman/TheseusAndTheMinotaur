//
//  MockLevelLibraryManager.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelLibraryManager
import LevelModel
import SwiftAsyncEx

/// An in-memory library with recorded calls.
@MainActor
public final class MockLevelLibraryManager: LevelLibraryManager {
    public var stored: [String: Level] = [:]
    public private(set) var savedIDs: [String] = []
    public private(set) var deletedIDs: [String] = []
    public let mutableLevels = MutableProperty<[LevelEntry]>([])
    public private(set) lazy var levels = Property(mirroring: mutableLevels)
    public let directory = URL(fileURLWithPath: "/dev/null")

    public init(levels: [Level] = []) {
        for level in levels {
            stored[level.id] = level
        }
        reload()
    }

    public func reload() {
        mutableLevels.value = stored.values.map(LevelEntry.init).sorted { $0.id < $1.id }
    }

    public func load(id: String) throws(LevelLibraryError) -> Level {
        guard let level = stored[id] else {
            throw .notFound(id: id)
        }

        return level
    }

    public func save(_ level: Level) throws(LevelLibraryError) {
        guard LevelEntry.isValidID(level.id) else {
            throw .invalidID(level.id)
        }

        stored[level.id] = level
        savedIDs.append(level.id)
        reload()
    }

    public func delete(id: String) throws(LevelLibraryError) {
        guard stored.removeValue(forKey: id) != nil else {
            throw .notFound(id: id)
        }

        deletedIDs.append(id)
        reload()
    }

    public func makeNewLevelID() -> String {
        var number = stored.count + 1
        while stored["level-\(number)"] != nil {
            number += 1
        }
        return "level-\(number)"
    }
}
