//
//  LevelLibraryManagerImplTests.swift
//  Copyright © 2026 Theseus.
//

import AppEnvironment
import Foundation
import Inject
import LevelLibraryManager
import LevelLibraryManagerImpl
import LevelModel
import LevelModelTestHelpers
import Testing

@MainActor
struct LevelLibraryManagerImplTests {
    let directory: URL
    let manager: LevelLibraryManagerImpl

    init() {
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("levels-\(ProcessInfo.processInfo.globallyUniqueString)", isDirectory: true)
        let environment = AppEnvironment(levelsDirectory: directory)
        InjectionManager.resetCurrentContainer()
        InjectionManager.register(AppEnvironment.self) { environment }
        self.manager = LevelLibraryManagerImpl()
    }

    private func level(_ id: String, seed: UInt64 = 1) -> Level {
        var level = Level.random(width: 6, height: 6, density: 0.3, seed: seed)
        level.id = id
        level.name = "Level \(id)"
        return level
    }

    @Test func startsEmptyAndCreatesTheFolder() {
        #expect(manager.levels.value.isEmpty)
        #expect(FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func saveLoadRoundTrip() throws {
        let original = level("level-0001")
        try manager.save(original)
        #expect(manager.levels.value.map(\.id) == ["level-0001"])
        #expect(manager.levels.value.first?.displayName == "Level level-0001")
        #expect(try manager.load(id: "level-0001") == original)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("level-0001.json").path))
    }

    @Test func saveReplacesAndListIsSorted() throws {
        try manager.save(level("level-0010", seed: 2))
        try manager.save(level("level-0002", seed: 3))
        var updated = level("level-0010", seed: 4)
        updated.name = "Renamed"
        try manager.save(updated)
        #expect(manager.levels.value.map(\.id) == ["level-0002", "level-0010"])
        #expect(try manager.load(id: "level-0010").name == "Renamed")
    }

    @Test func deleteRemovesTheFile() throws {
        try manager.save(level("level-0001"))
        try manager.delete(id: "level-0001")
        #expect(manager.levels.value.isEmpty)
        #expect(throws: LevelLibraryError.notFound(id: "level-0001")) {
            try manager.load(id: "level-0001")
        }
        #expect(throws: LevelLibraryError.notFound(id: "level-0001")) {
            try manager.delete(id: "level-0001")
        }
    }

    @Test func rejectsInvalidIDs() {
        #expect(throws: LevelLibraryError.invalidID("Bad Name")) {
            try manager.save(level("Bad Name"))
        }
        #expect(LevelEntry.isValidID("level-0001"))
        #expect(!LevelEntry.isValidID("../escape"))
        #expect(!LevelEntry.isValidID(""))
    }

    @Test func newIDsAreUnique() throws {
        #expect(manager.makeNewLevelID() == "level-0001")
        try manager.save(level("level-0001"))
        try manager.save(level("level-0002"))
        #expect(manager.makeNewLevelID() == "level-0003")
    }

    @Test func unreadableFilesAreSkipped() throws {
        try manager.save(level("level-0001"))
        try Data("not json".utf8).write(to: directory.appendingPathComponent("broken.json"))
        manager.reload()
        #expect(manager.levels.value.map(\.id) == ["level-0001"])
    }
}
