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
    public var storedFolders: [String: String] = [:]
    public private(set) var savedIDs: [String] = []
    public private(set) var deletedIDs: [String] = []
    public let mutableLevels = MutableProperty<[LevelEntry]>([])
    public private(set) lazy var levels = Property(mirroring: mutableLevels)
    public let mutableFolders = MutableProperty<[String]>([])
    public private(set) lazy var folders = Property(mirroring: mutableFolders)
    public let directory = URL(fileURLWithPath: "/dev/null")

    public init(levels: [Level] = []) {
        for level in levels {
            stored[level.id] = level
        }
        reload()
    }

    public func reload() {
        mutableLevels.value = stored.values.map { LevelEntry($0, folder: storedFolders[$0.id] ?? "") }.sorted { ($0.folder, $0.id) < ($1.folder, $1.id) }
        mutableFolders.value = Array(Set(mutableFolders.value).union(storedFolders.values.filter { !$0.isEmpty })).sorted()
    }

    public func load(id: String) throws(LevelLibraryError) -> Level {
        guard let level = stored[id] else {
            throw .notFound(id: id)
        }

        return level
    }

    public func save(_ level: Level, inFolder folder: String) throws(LevelLibraryError) {
        guard LevelEntry.isValidID(level.id) else {
            throw .invalidID(level.id)
        }

        stored[level.id] = level
        storedFolders[level.id] = folder
        savedIDs.append(level.id)
        reload()
    }

    public func delete(id: String) throws(LevelLibraryError) {
        guard stored.removeValue(forKey: id) != nil else {
            throw .notFound(id: id)
        }

        storedFolders[id] = nil
        deletedIDs.append(id)
        reload()
    }

    public func move(id: String, toFolder folder: String) throws(LevelLibraryError) {
        guard stored[id] != nil else {
            throw .notFound(id: id)
        }

        storedFolders[id] = folder
        reload()
    }

    public func createFolder(_ folder: String) throws(LevelLibraryError) {
        guard !folder.isEmpty, LevelDirectory.isValidFolder(folder) else {
            throw .invalidFolder(folder)
        }

        mutableFolders.value = Array(Set(mutableFolders.value + [folder])).sorted()
    }

    public func makeNewLevelID() -> String {
        var number = stored.count + 1
        while stored["level-\(number)"] != nil {
            number += 1
        }
        return "level-\(number)"
    }
}
