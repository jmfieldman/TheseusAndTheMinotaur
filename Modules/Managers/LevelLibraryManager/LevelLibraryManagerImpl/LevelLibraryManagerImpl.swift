//
//  LevelLibraryManagerImpl.swift
//  Copyright © 2026 Theseus.
//

import AppEnvironment
import Foundation
import Inject
import LevelLibraryManager
import LevelModel
import Logging
import SwiftAsyncEx

@MainActor
public final class LevelLibraryManagerImpl: LevelLibraryManager {
    private let appEnvironment: AppEnvironment = Inject()
    private let mutableLevels = MutableProperty<[LevelEntry]>([])
    private let mutableFolders = MutableProperty<[String]>([])
    /// Where each level's file is, by id.
    private var files: [String: URL] = [:]

    public private(set) lazy var levels = Property(mirroring: mutableLevels)
    public private(set) lazy var folders = Property(mirroring: mutableFolders)

    public var directory: URL {
        appEnvironment.levelsDirectory
    }

    private var tree: LevelDirectory {
        LevelDirectory(root: directory)
    }

    public init() {
        try? FileManager.default.createDirectory(at: appEnvironment.levelsDirectory, withIntermediateDirectories: true)
        reload()
    }

    public func reload() {
        let listing = tree.scan()
        var entries: [LevelEntry] = []
        var files: [String: URL] = [:]
        for file in listing.files {
            do {
                let level = try LevelCoding.decode(Data(contentsOf: file.url))
                if let existing = files[level.id] {
                    Log(.library, .error, "Skipping \(file.url.path): \(level.id) is already at \(existing.path)")
                    continue
                }
                files[level.id] = file.url
                entries.append(LevelEntry(level, folder: file.folder))
            } catch {
                Log(.library, .error, "Skipping unreadable level \(file.url.lastPathComponent): \(error)")
            }
        }
        self.files = files
        mutableFolders.value = listing.folders
        mutableLevels.value = entries
    }

    public func load(id: String) throws(LevelLibraryError) -> Level {
        guard let url = files[id], FileManager.default.fileExists(atPath: url.path) else {
            throw .notFound(id: id)
        }

        do {
            return try LevelCoding.decode(Data(contentsOf: url))
        } catch {
            throw .unreadable(id: id, reason: error.localizedDescription)
        }
    }

    public func save(_ level: Level, inFolder folder: String) throws(LevelLibraryError) {
        guard LevelEntry.isValidID(level.id) else {
            throw .invalidID(level.id)
        }

        guard LevelDirectory.isValidFolder(folder) else {
            throw .invalidFolder(folder)
        }

        let target = tree.levelURL(id: level.id, folder: folder)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try LevelCoding.encode(level).write(to: target, options: .atomic)
            Log(.library, .info, "Saved \(level.id) in \(folder.isEmpty ? "the top level" : folder)")
        } catch {
            throw .writeFailed(id: level.id, reason: error.localizedDescription)
        }
        // Saved somewhere new: the old file goes (its voxel board follows).
        if let old = files[level.id], old.standardizedFileURL != target.standardizedFileURL {
            try? FileManager.default.removeItem(at: old)
            moveVoxels(id: level.id, from: old.deletingLastPathComponent(), to: target.deletingLastPathComponent())
        }
        reload()
    }

    public func delete(id: String) throws(LevelLibraryError) {
        guard let url = files[id], FileManager.default.fileExists(atPath: url.path) else {
            throw .notFound(id: id)
        }

        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw .writeFailed(id: id, reason: error.localizedDescription)
        }
        reload()
    }

    public func move(id: String, toFolder folder: String) throws(LevelLibraryError) {
        guard LevelDirectory.isValidFolder(folder) else {
            throw .invalidFolder(folder)
        }

        guard let url = files[id], FileManager.default.fileExists(atPath: url.path) else {
            throw .notFound(id: id)
        }

        let target = tree.levelURL(id: id, folder: folder)
        guard url.standardizedFileURL != target.standardizedFileURL else {
            return
        }

        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: target)
        } catch {
            throw .writeFailed(id: id, reason: error.localizedDescription)
        }
        moveVoxels(id: id, from: url.deletingLastPathComponent(), to: target.deletingLastPathComponent())
        Log(.library, .info, "Moved \(id) to \(folder.isEmpty ? "the top level" : folder)")
        reload()
    }

    public func createFolder(_ folder: String) throws(LevelLibraryError) {
        guard !folder.isEmpty, LevelDirectory.isValidFolder(folder) else {
            throw .invalidFolder(folder)
        }

        do {
            try FileManager.default.createDirectory(at: tree.url(ofFolder: folder), withIntermediateDirectories: true)
        } catch {
            throw .writeFailed(id: folder, reason: error.localizedDescription)
        }
        reload()
    }

    public func makeNewLevelID() -> String {
        let existing = Set(mutableLevels.value.map(\.id))
        var number = existing.count + 1
        while existing.contains(Self.id(number)) {
            number += 1
        }
        return Self.id(number)
    }

    private static func id(_ number: Int) -> String {
        let digits = String(number)
        return "level-" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }

    /// Moves `<id>.voxels` along with its level, if there is one.
    private func moveVoxels(id: String, from source: URL, to destination: URL) {
        let name = id + "." + Self.voxelsExtension
        let from = source.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: from.path) else {
            return
        }

        let to = destination.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: to)
        try? FileManager.default.moveItem(at: from, to: to)
    }

    /// `VoxelBoardFile.fileExtension` (the library doesn't link VoxelBoard).
    private static let voxelsExtension = "voxels"
}
