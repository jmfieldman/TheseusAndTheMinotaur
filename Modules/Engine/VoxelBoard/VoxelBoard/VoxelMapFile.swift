//
//  VoxelMapFile.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// What a saved map is, without its voxels: enough to lay out the map
/// screen and decide which chunks to load.
public struct VoxelMapHeader: Sendable, Equatable, Codable {
    public var id: String
    /// Hex, as ``VoxelMap/fingerprint``.
    public var fingerprint: String
    public var generatorVersion: Int
    public var biomeID: String
    /// Tiles.
    public var width: Int
    public var height: Int
    public var atmosphere: Atmosphere
    public var levels: [MapLevel]
    public var chunkCount: Int
    /// Chunk height, tiles (the last may be shorter).
    public var chunkTiles: Int

    public init(_ map: VoxelMap) {
        self.id = map.id
        self.fingerprint = String(map.fingerprint, radix: 16)
        self.generatorVersion = map.generatorVersion
        self.biomeID = map.biomeID
        self.width = map.width
        self.height = map.height
        self.atmosphere = map.atmosphere
        self.levels = map.levels
        self.chunkCount = map.chunks.count
        self.chunkTiles = MapBoardBuilder.chunkTiles
    }

    /// Whether it was built from this layout by this generator.
    public func isCurrent(for layout: MapLayout, biome: any Biome) -> Bool {
        generatorVersion == MapBoardBuilder.combinedVersion && fingerprint == String(MapBoardBuilder.contentHash(layout, biome: biome), radix: 16)
    }
}

/// Saves a ``VoxelMap`` as a folder: `map.json` (the header) and one
/// `chunk-NN.voxels` per chunk (``VoxelBoardFile``). A biome keeps its map
/// in `<biome folder>/map/`.
public enum VoxelMapFile {
    public static let folderName = "map"
    public static let headerName = "map.json"

    public static func folder(in biomeFolder: URL) -> URL {
        biomeFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    static func levelPiecesURL(_ level: String, in folder: URL) -> URL {
        folder.appendingPathComponent("level-\(level).\(VoxelBoardFile.fileExtension)")
    }

    /// A level's moving pieces (``VoxelMap/levelPieces``).
    public static func readLevelPieces(_ level: String, in folder: URL) throws -> VoxelBoard {
        try VoxelBoardFile.decode(Data(contentsOf: levelPiecesURL(level, in: folder)))
    }

    static func chunkURL(_ index: Int, in folder: URL) -> URL {
        folder.appendingPathComponent(String(format: "chunk-%02d.%@", index, VoxelBoardFile.fileExtension))
    }

    /// Writes the map, replacing any map saved there before.
    public static func write(_ map: VoxelMap, to folder: URL) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: folder.path) {
            try manager.removeItem(at: folder)
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, chunk) in map.chunks.enumerated() {
            try VoxelBoardFile.encode(chunk).write(to: chunkURL(index, in: folder), options: .atomic)
        }
        for (level, pieces) in map.levelPieces {
            try VoxelBoardFile.encode(pieces).write(to: levelPiecesURL(level, in: folder), options: .atomic)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(VoxelMapHeader(map)).write(to: folder.appendingPathComponent(headerName), options: .atomic)
    }

    public static func readHeader(in folder: URL) throws -> VoxelMapHeader {
        try JSONDecoder().decode(VoxelMapHeader.self, from: Data(contentsOf: folder.appendingPathComponent(headerName)))
    }

    public static func readChunk(_ index: Int, in folder: URL) throws -> VoxelBoard {
        try VoxelBoardFile.decode(Data(contentsOf: chunkURL(index, in: folder)))
    }

    /// The whole map.
    public static func read(in folder: URL) throws -> VoxelMap {
        let header = try readHeader(in: folder)
        let chunks = try (0 ..< header.chunkCount).map { try readChunk($0, in: folder) }
        var levelPieces: [String: VoxelBoard] = [:]
        for level in header.levels {
            levelPieces[level.id] = try? readLevelPieces(level.id, in: folder)
        }
        return VoxelMap(
            id: header.id,
            fingerprint: UInt64(header.fingerprint, radix: 16) ?? 0,
            generatorVersion: header.generatorVersion,
            biomeID: header.biomeID,
            width: header.width,
            height: header.height,
            atmosphere: header.atmosphere,
            levels: header.levels,
            chunks: chunks,
            levelPieces: levelPieces,
        )
    }
}
