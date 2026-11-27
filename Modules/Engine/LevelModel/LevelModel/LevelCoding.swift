//
//  LevelCoding.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// Reading and writing level files.
public enum LevelCoding {
    /// File extension for level files.
    public static let fileExtension = "json"

    /// Encodes a level as stable, pretty-printed JSON (sorted keys, so files
    /// diff cleanly in git).
    public static func encode(_ level: Level) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(level)
    }

    public static func decode(_ data: Data) throws -> Level {
        try JSONDecoder().decode(Level.self, from: data)
    }
}
