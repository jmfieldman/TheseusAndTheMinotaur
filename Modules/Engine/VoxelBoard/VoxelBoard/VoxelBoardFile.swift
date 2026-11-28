//
//  VoxelBoardFile.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// Reads and writes ``VoxelBoard`` files (`<level id>.voxels`, saved next
/// to the level's JSON).
///
/// Layout: the magic `TVXB`, a little-endian `UInt32` format version, a
/// `UInt32` header length, a JSON header (everything but voxels), then the
/// board and piece volumes as run-length `(count, cell)` pairs, compressed
/// together with LZFSE.
public enum VoxelBoardFile {
    public static let formatVersion: UInt32 = 1
    public static let fileExtension = "voxels"
    static let magic = Data("TVXB".utf8)

    public enum Failure: Error, Equatable {
        case notABoard
        case unsupportedVersion(UInt32)
        case corrupt(String)
    }

    struct VolumeHeader: Codable {
        var size: SIMD3<Int>
        var origin: SIMD3<Int>
    }

    struct PieceHeader: Codable {
        var role: VoxelPiece.Role
        var volume: VolumeHeader
        var pivot: SIMD3<Float>
    }

    struct Header: Codable {
        var levelID: String
        var levelFingerprint: String
        var generatorVersion: Int
        var biomeID: String
        var seed: Int
        var width: Int
        var height: Int
        var boardOrigin: SIMD2<Int>
        var atmosphere: Atmosphere
        var volume: VolumeHeader
        var pieces: [PieceHeader]
        var lights: [VoxelLight]
        var effects: [AmbientEffect]
    }

    public static func encode(_ board: VoxelBoard) throws -> Data {
        func header(_ v: VoxelVolume) -> VolumeHeader {
            VolumeHeader(size: SIMD3(v.sizeX, v.sizeY, v.sizeZ), origin: v.origin)
        }
        let head = Header(
            levelID: board.levelID,
            levelFingerprint: String(board.levelFingerprint, radix: 16),
            generatorVersion: board.generatorVersion,
            biomeID: board.biomeID,
            seed: board.seed,
            width: board.width,
            height: board.height,
            boardOrigin: board.boardOrigin,
            atmosphere: board.atmosphere,
            volume: header(board.volume),
            pieces: board.pieces.map { PieceHeader(role: $0.role, volume: header($0.volume), pivot: $0.pivot) },
            lights: board.lights,
            effects: board.effects,
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = try encoder.encode(head)

        var runs = Data()
        for volume in [board.volume] + board.pieces.map(\.volume) {
            appendRuns(volume.cells, to: &runs)
        }
        let packed = try (runs as NSData).compressed(using: .lzfse) as Data

        var out = magic
        append(formatVersion, to: &out)
        append(UInt32(json.count), to: &out)
        out.append(json)
        out.append(packed)
        return out
    }

    public static func decode(_ data: Data) throws -> VoxelBoard {
        guard data.count >= 12, data.prefix(4) == magic else {
            throw Failure.notABoard
        }

        let bytes = [UInt8](data)
        let version = readUInt32(bytes, 4)
        guard version == formatVersion else {
            throw Failure.unsupportedVersion(version)
        }

        let jsonLength = Int(readUInt32(bytes, 8))
        guard 12 + jsonLength <= bytes.count else {
            throw Failure.corrupt("header")
        }

        let head = try JSONDecoder().decode(Header.self, from: Data(bytes[12 ..< 12 + jsonLength]))
        let runs = try (Data(bytes[(12 + jsonLength)...]) as NSData).decompressed(using: .lzfse) as Data
        var reader = RunReader(bytes: [UInt8](runs))
        func volume(_ h: VolumeHeader) throws -> VoxelVolume {
            let count = h.size.x * h.size.y * h.size.z
            return try VoxelVolume(h.size.x, h.size.y, h.size.z, origin: h.origin, cells: reader.read(count))
        }
        let board = try volume(head.volume)
        let pieces = try head.pieces.map { try VoxelPiece(role: $0.role, volume: volume($0.volume), pivot: $0.pivot) }
        guard let fingerprint = UInt64(head.levelFingerprint, radix: 16) else {
            throw Failure.corrupt("fingerprint")
        }

        return VoxelBoard(
            levelID: head.levelID,
            levelFingerprint: fingerprint,
            generatorVersion: head.generatorVersion,
            biomeID: head.biomeID,
            seed: head.seed,
            width: head.width,
            height: head.height,
            boardOrigin: head.boardOrigin,
            atmosphere: head.atmosphere,
            volume: board,
            pieces: pieces,
            lights: head.lights,
            effects: head.effects,
        )
    }

    /// Whether a saved board still matches its level and this generator.
    public static func isCurrent(_ board: VoxelBoard, for level: Level) -> Bool {
        board.levelID == level.id
            && board.generatorVersion == VoxelBoard.generatorVersion
            && board.levelFingerprint == VoxelBoardBuilder.contentHash(level)
    }

    /// Where a level's board is saved: `<folder>/<level id>.voxels`.
    public static func url(for levelID: String, in folder: URL) -> URL {
        folder.appendingPathComponent(levelID).appendingPathExtension(fileExtension)
    }

    /// The level's saved board if it is current, else a freshly built one
    /// (stale or missing files are not rewritten here; the editor saves).
    ///
    /// `biome` is the biome the level should be in (a campaign's biome
    /// style); a saved board in another biome counts as stale. Without one,
    /// a stale board is rebuilt in the biome it was saved with.
    public static func loadOrBuild(_ level: Level, folder: URL?, biome wanted: (any Biome)? = nil, builder: VoxelBoardBuilder = VoxelBoardBuilder()) -> VoxelBoard {
        var biome = wanted ?? BiomeCatalog.fallback
        if let folder, let data = try? Data(contentsOf: url(for: level.id, in: folder)), let board = try? decode(data) {
            if isCurrent(board, for: level), wanted == nil || board.biomeID == wanted?.id {
                return board
            }
            if wanted == nil {
                biome = BiomeCatalog.biome(id: board.biomeID) ?? biome
            }
        }
        return builder.build(level, biome: biome)
    }

    // MARK: Bytes

    static func append(_ value: UInt32, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }

    static func appendRuns(_ cells: [UInt32], to data: inout Data) {
        var i = 0
        while i < cells.count {
            let value = cells[i]
            var j = i + 1
            while j < cells.count, cells[j] == value {
                j += 1
            }
            append(UInt32(j - i), to: &data)
            append(value, to: &data)
            i = j
        }
    }

    struct RunReader {
        let bytes: [UInt8]
        var offset = 0
        /// A run can straddle two volumes; the remainder carries over.
        var pending: (count: Int, value: UInt32)?

        init(bytes: [UInt8]) {
            self.bytes = bytes
        }

        mutating func read(_ count: Int) throws -> [UInt32] {
            var cells = [UInt32]()
            cells.reserveCapacity(count)
            while cells.count < count {
                var run: (count: Int, value: UInt32)
                if let pending {
                    run = pending
                    self.pending = nil
                } else {
                    guard offset + 8 <= bytes.count else {
                        throw Failure.corrupt("voxels")
                    }

                    run = (Int(readUInt32(bytes, offset)), readUInt32(bytes, offset + 4))
                    offset += 8
                }
                let take = min(run.count, count - cells.count)
                cells.append(contentsOf: repeatElement(run.value, count: take))
                if take < run.count {
                    pending = (run.count - take, run.value)
                }
            }
            return cells
        }
    }
}

extension VoxelPiece.Role: Codable {
    private enum Keys: String, CodingKey {
        case kind
        case x
        case y
        case side
        case index
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        func tile() throws -> Tile {
            try Tile(x: c.decode(Int.self, forKey: .x), y: c.decode(Int.self, forKey: .y))
        }
        switch kind {
        case "spikes": self = try .spikes(tile())
        case "plate": self = try .plate(tile())
        case "linkedEdge": self = try .linkedEdge(Edge(tile: tile(), side: c.decode(Direction.self, forKey: .side)))
        case "entranceGate": self = .entranceGate
        case "ambient": self = try .ambient(c.decode(Int.self, forKey: .index))
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Unknown piece role '\(kind)'")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        func tile(_ t: Tile) throws {
            try c.encode(t.x, forKey: .x)
            try c.encode(t.y, forKey: .y)
        }
        switch self {
        case let .spikes(t):
            try c.encode("spikes", forKey: .kind)
            try tile(t)

        case let .plate(t):
            try c.encode("plate", forKey: .kind)
            try tile(t)

        case let .linkedEdge(edge):
            try c.encode("linkedEdge", forKey: .kind)
            try tile(edge.tile)
            try c.encode(edge.side, forKey: .side)

        case .entranceGate:
            try c.encode("entranceGate", forKey: .kind)

        case let .ambient(index):
            try c.encode("ambient", forKey: .kind)
            try c.encode(index, forKey: .index)
        }
    }
}
