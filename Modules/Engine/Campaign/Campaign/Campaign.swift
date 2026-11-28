//
//  Campaign.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import SaveSlots

/// One level as it sits in a campaign.
public struct CampaignLevel: Hashable, Sendable {
    public let level: Level
    /// Its north-west corner on the biome map.
    public let position: MapPoint

    public init(level: Level, position: MapPoint) {
        self.level = level
        self.position = position
    }

    public var id: String {
        level.id
    }

    /// The optimal move count, if the level was solved when saved.
    public var optimalMoves: Int? {
        level.solverSummary?.moveCount
    }
}

/// One biome map with its levels.
public struct CampaignBiome: Hashable, Sendable {
    /// The folder name, relative to the campaign folder.
    public let id: String
    public let name: String
    /// A voxel `BiomeCatalog` id.
    public let style: String
    /// The marker on the Crete map.
    public let position: MapPoint
    public let requires: BiomeGate
    public let window: Int
    public let wreathShare: Double
    public let map: JSONValue?
    /// In difficulty order.
    public let levels: [CampaignLevel]

    public init(id: String, name: String, style: String, position: MapPoint, requires: BiomeGate = BiomeGate(), window: Int = BiomeManifest.defaultWindow, wreathShare: Double = BiomeManifest.defaultWreath, map: JSONValue? = nil, levels: [CampaignLevel]) {
        self.id = id
        self.name = name
        self.style = style
        self.position = position
        self.requires = requires
        self.window = window
        self.wreathShare = wreathShare
        self.map = map
        self.levels = levels
    }

    /// Solves needed for the white wreath.
    public var wreathTarget: Int {
        Int((min(max(wreathShare, 0), 1) * Double(levels.count)).rounded(.up))
    }
}

/// A whole campaign: the Crete map, its biomes and their levels
/// (`docs/design/game-structure.md#Campaign data`). Plain data: the game,
/// the level tool and tests all read it the same way.
public struct Campaign: Hashable, Sendable {
    /// The campaign folder's name; save slots are kept per slug.
    public let slug: String
    public let title: String
    public let start: String
    public let map: JSONValue?
    public let biomes: [CampaignBiome]
    /// The campaign folder, when it was loaded from one.
    public let directory: URL?
    /// Problems met while loading (missing or unreadable files); the parts
    /// they affect are left out. See ``validate()`` for the full check.
    public let loadIssues: [CampaignIssue]

    private let biomeIndex: [String: Int]
    private let levelIndex: [String: LevelPosition]

    /// Where a level sits: biome and order within it.
    public struct LevelPosition: Hashable, Sendable {
        public let biome: Int
        public let index: Int
    }

    public init(slug: String, title: String, start: String, map: JSONValue? = nil, biomes: [CampaignBiome], directory: URL? = nil, loadIssues: [CampaignIssue] = []) {
        self.slug = slug
        self.directory = directory
        self.title = title
        self.start = start
        self.map = map
        self.biomes = biomes
        self.loadIssues = loadIssues

        var biomeIndex: [String: Int] = [:]
        var levelIndex: [String: LevelPosition] = [:]
        for (b, biome) in biomes.enumerated() {
            biomeIndex[biome.id] = biomeIndex[biome.id] ?? b
            for (i, level) in biome.levels.enumerated() where levelIndex[level.id] == nil {
                levelIndex[level.id] = LevelPosition(biome: b, index: i)
            }
        }
        self.biomeIndex = biomeIndex
        self.levelIndex = levelIndex
    }

    public func biome(_ id: String) -> CampaignBiome? {
        biomeIndex[id].map { biomes[$0] }
    }

    public func position(of level: String) -> LevelPosition? {
        levelIndex[level]
    }

    public func level(_ id: String) -> CampaignLevel? {
        levelIndex[id].map { biomes[$0.biome].levels[$0.index] }
    }

    /// The biome a level belongs to.
    public func biome(containing level: String) -> CampaignBiome? {
        levelIndex[level].map { biomes[$0.biome] }
    }

    /// A biome's folder on disk (its levels, boards and map).
    public func folder(of biome: CampaignBiome) -> URL? {
        directory?.appendingPathComponent(biome.id, isDirectory: true)
    }

    /// Where a new game starts: the start biome's first level.
    public var newGameLocation: SlotLocation {
        let first = biome(start)?.levels.first?.id
        return SlotLocation(tier: first == nil ? .crete : .level, biome: start, level: first)
    }
}

// MARK: Loading

public enum CampaignError: Error, Equatable, Sendable {
    case unreadable(path: String, reason: String)

    public var message: String {
        switch self {
        case let .unreadable(path, reason): "Couldn't read \(path): \(reason)"
        }
    }
}

public extension Campaign {
    static let manifestName = "campaign.json"
    static let biomeManifestName = "biome.json"

    /// The campaign slugs under `root`: folders holding a `campaign.json`,
    /// skipping hidden ones and ones starting with `_`. Sorted.
    static func slugs(in root: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter { name in
            !name.hasPrefix(".") && !name.hasPrefix("_")
                && FileManager.default.fileExists(atPath: root.appendingPathComponent(name).appendingPathComponent(manifestName).path)
        }
        .sorted()
    }

    /// Reads a campaign folder. Throws only when `campaign.json` itself is
    /// missing or malformed; anything else becomes a ``loadIssues`` entry.
    static func load(from directory: URL) throws -> Campaign {
        let manifestURL = directory.appendingPathComponent(manifestName)
        let manifest: CampaignManifest
        do {
            manifest = try JSONDecoder().decode(CampaignManifest.self, from: Data(contentsOf: manifestURL))
        } catch {
            throw CampaignError.unreadable(path: manifestName, reason: String(describing: error))
        }

        var issues: [CampaignIssue] = []
        var biomes: [CampaignBiome] = []
        for entry in manifest.biomes {
            let folder = directory.appendingPathComponent(entry.folder)
            let biomePath = "\(entry.folder)/\(biomeManifestName)"
            let biomeManifest: BiomeManifest
            do {
                biomeManifest = try JSONDecoder().decode(BiomeManifest.self, from: Data(contentsOf: folder.appendingPathComponent(biomeManifestName)))
            } catch {
                issues.append(.unreadable(path: biomePath, reason: Self.reason(error)))
                continue
            }

            var levels: [CampaignLevel] = []
            for slot in biomeManifest.levels {
                let path = "\(entry.folder)/\(slot.id).\(LevelCoding.fileExtension)"
                do {
                    let level = try LevelCoding.decode(Data(contentsOf: folder.appendingPathComponent("\(slot.id).\(LevelCoding.fileExtension)")))
                    if level.id != slot.id {
                        issues.append(.levelIDMismatch(path: path, listed: slot.id, found: level.id))
                    }
                    levels.append(CampaignLevel(level: level, position: slot.position))
                } catch {
                    issues.append(.unreadable(path: path, reason: Self.reason(error)))
                }
            }

            biomes.append(CampaignBiome(
                id: entry.folder,
                name: biomeManifest.name,
                style: biomeManifest.style,
                position: entry.position,
                requires: entry.requires ?? BiomeGate(),
                window: biomeManifest.window,
                wreathShare: biomeManifest.wreath,
                map: biomeManifest.map,
                levels: levels,
            ))
        }

        return Campaign(slug: directory.lastPathComponent, title: manifest.title, start: manifest.start, map: manifest.map, biomes: biomes, directory: directory, loadIssues: issues)
    }

    private static func reason(_ error: any Error) -> String {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoSuchFileError {
            return "missing"
        }

        return error.localizedDescription
    }
}
