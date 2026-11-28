//
//  LevelLibraryManager.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import SwiftAsyncEx

/// One row of the level library.
public struct LevelEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let width: Int
    public let height: Int
    public let summary: SolverSummary?
    public let isGenerated: Bool
    /// The subfolder the file lives in (`/`-separated); `""` at the top level.
    public let folder: String

    public init(id: String, name: String, width: Int, height: Int, summary: SolverSummary?, isGenerated: Bool, folder: String = "") {
        self.id = id
        self.folder = folder
        self.name = name
        self.width = width
        self.height = height
        self.summary = summary
        self.isGenerated = isGenerated
    }

    public init(_ level: Level, folder: String = "") {
        self.init(
            id: level.id,
            name: level.name,
            width: level.width,
            height: level.height,
            summary: level.solverSummary,
            isGenerated: level.generation != nil,
            folder: folder,
        )
    }

    /// The name to show, falling back to the id.
    public var displayName: String {
        name.isEmpty ? id : name
    }
}

public enum LevelLibraryError: Error, Equatable, Sendable {
    case notFound(id: String)
    case unreadable(id: String, reason: String)
    case writeFailed(id: String, reason: String)
    case invalidID(String)
    case invalidFolder(String)

    public var message: String {
        switch self {
        case let .notFound(id): "No level named “\(id)”."
        case let .unreadable(id, reason): "Couldn't read “\(id)”: \(reason)"
        case let .writeFailed(id, reason): "Couldn't save “\(id)”: \(reason)"
        case let .invalidID(id): "“\(id)” isn't a valid level id. Use letters, digits and dashes."
        case let .invalidFolder(folder): "“\(folder)” isn't a valid folder name. Use letters, digits, spaces, dashes and underscores."
        }
    }
}

/// The folder of level JSON files the editor works on (the repo's `Levels/`
/// in development builds). Levels may sit in subfolders (see
/// `LevelDirectory`); ids are unique across all of them.
@MainActor
public protocol LevelLibraryManager: AnyObject, Sendable {
    /// Every level: top-level ones first, then each folder's, sorted by id.
    var levels: Property<[LevelEntry]> { get }
    /// Every subfolder, including empty ones, sorted.
    var folders: Property<[String]> { get }
    var directory: URL { get }

    /// Rescans the folder.
    func reload()
    func load(id: String) throws(LevelLibraryError) -> Level
    /// Writes the level to `<folder>/<id>.json`, replacing any existing
    /// file. A level saved under a new folder moves there.
    func save(_ level: Level, inFolder folder: String) throws(LevelLibraryError)
    func delete(id: String) throws(LevelLibraryError)
    /// Moves a saved level (and its voxel board) to another folder.
    func move(id: String, toFolder folder: String) throws(LevelLibraryError)
    /// Creates an empty subfolder.
    func createFolder(_ folder: String) throws(LevelLibraryError)
    /// An unused id like `level-0007`.
    func makeNewLevelID() -> String
}

public extension LevelLibraryManager {
    /// The folder a saved level is in, or `nil` if it isn't saved.
    func folder(of id: String) -> String? {
        levels.value.first { $0.id == id }?.folder
    }

    /// Saves in place: the level's current folder, or the top level if new.
    func save(_ level: Level) throws(LevelLibraryError) {
        try save(level, inFolder: folder(of: level.id) ?? "")
    }

    /// The directory holding the files of `folder`.
    func directory(ofFolder folder: String) -> URL {
        LevelDirectory(root: directory).url(ofFolder: folder)
    }
}

public extension LevelEntry {
    /// Ids are file names: lowercase letters, digits and dashes.
    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { ($0.isLetter && $0.isLowercase) || $0.isNumber || $0 == "-" }
    }
}
