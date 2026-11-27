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

    public private(set) lazy var levels = Property(mirroring: mutableLevels)

    public var directory: URL {
        appEnvironment.levelsDirectory
    }

    public init() {
        try? FileManager.default.createDirectory(at: appEnvironment.levelsDirectory, withIntermediateDirectories: true)
        reload()
    }

    public func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var entries: [LevelEntry] = []
        for file in files where file.pathExtension == LevelCoding.fileExtension {
            do {
                let level = try LevelCoding.decode(Data(contentsOf: file))
                entries.append(LevelEntry(level))
            } catch {
                Log(.library, .error, "Skipping unreadable level \(file.lastPathComponent): \(error)")
            }
        }
        mutableLevels.value = entries.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    public func load(id: String) throws(LevelLibraryError) -> Level {
        let url = fileURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw .notFound(id: id)
        }

        do {
            return try LevelCoding.decode(Data(contentsOf: url))
        } catch {
            throw .unreadable(id: id, reason: error.localizedDescription)
        }
    }

    public func save(_ level: Level) throws(LevelLibraryError) {
        guard LevelEntry.isValidID(level.id) else {
            throw .invalidID(level.id)
        }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try LevelCoding.encode(level).write(to: fileURL(level.id), options: .atomic)
            Log(.library, .info, "Saved \(level.id)")
        } catch {
            throw .writeFailed(id: level.id, reason: error.localizedDescription)
        }
        reload()
    }

    public func delete(id: String) throws(LevelLibraryError) {
        let url = fileURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw .notFound(id: id)
        }

        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw .writeFailed(id: id, reason: error.localizedDescription)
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

    private func fileURL(_ id: String) -> URL {
        directory.appendingPathComponent(id).appendingPathExtension(LevelCoding.fileExtension)
    }
}
