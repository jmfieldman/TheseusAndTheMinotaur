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

    public init(id: String, name: String, width: Int, height: Int, summary: SolverSummary?, isGenerated: Bool) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.summary = summary
        self.isGenerated = isGenerated
    }

    public init(_ level: Level) {
        self.init(
            id: level.id,
            name: level.name,
            width: level.width,
            height: level.height,
            summary: level.solverSummary,
            isGenerated: level.generation != nil,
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

    public var message: String {
        switch self {
        case let .notFound(id): "No level named “\(id)”."
        case let .unreadable(id, reason): "Couldn't read “\(id)”: \(reason)"
        case let .writeFailed(id, reason): "Couldn't save “\(id)”: \(reason)"
        case let .invalidID(id): "“\(id)” isn't a valid level id. Use letters, digits and dashes."
        }
    }
}

/// The folder of level JSON files the editor works on (the repo's `Levels/`
/// in development builds).
@MainActor
public protocol LevelLibraryManager: AnyObject, Sendable {
    /// Every level in the folder, sorted by id.
    var levels: Property<[LevelEntry]> { get }
    var directory: URL { get }

    /// Rescans the folder.
    func reload()
    func load(id: String) throws(LevelLibraryError) -> Level
    /// Writes the level to `<id>.json`, replacing any existing file.
    func save(_ level: Level) throws(LevelLibraryError)
    func delete(id: String) throws(LevelLibraryError)
    /// An unused id like `level-0007`.
    func makeNewLevelID() -> String
}

public extension LevelEntry {
    /// Ids are file names: lowercase letters, digits and dashes.
    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { ($0.isLetter && $0.isLowercase) || $0.isNumber || $0 == "-" }
    }
}
