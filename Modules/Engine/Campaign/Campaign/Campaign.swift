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
    /// Its north-west corner within its zone, tiles.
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

/// One zone of the climb: a run of levels with a look.
public struct CampaignZone: Hashable, Sendable {
    /// The folder name, relative to the campaign folder.
    public let id: String
    public let name: String
    /// A voxel `BiomeCatalog` id.
    public let style: String
    /// Overrides the campaign's window inside the zone.
    public let window: Int?
    public let introduces: [String]
    /// In play order (the first is the lowest).
    public let levels: [CampaignLevel]

    public init(id: String, name: String, style: String, window: Int? = nil, introduces: [String] = [], levels: [CampaignLevel]) {
        self.id = id
        self.name = name
        self.style = style
        self.window = window
        self.introduces = introduces
        self.levels = levels
    }
}

/// A whole campaign: one climb of zones, bottom to top, holding every level
/// (`docs/design/the-climb.md`). Plain data: the game, the level tool and
/// tests all read it the same way.
public struct Campaign: Hashable, Sendable {
    /// The campaign folder's name; save slots are kept per slug.
    public let slug: String
    public let title: String
    /// Bottom to top.
    public let zones: [CampaignZone]
    /// The climb's width, tiles.
    public let width: Int
    /// The unlock window over the whole climb.
    public let window: Int
    public let seed: Int
    /// The campaign folder, when it was loaded from one.
    public let directory: URL?
    /// Problems met while loading (missing or unreadable files); the parts
    /// they affect are left out. See ``validate()`` for the full check.
    public let loadIssues: [CampaignIssue]
    /// Every level in play order (bottom to top).
    public let orderedLevels: [CampaignLevel]

    private let zoneIndex: [String: Int]
    private let levelIndex: [String: LevelPosition]

    /// Where a level sits: its zone, its index in the zone, and its place in
    /// the whole climb's play order.
    public struct LevelPosition: Hashable, Sendable {
        public let zone: Int
        public let index: Int
        public let order: Int
    }

    public init(slug: String, title: String, zones: [CampaignZone], width: Int = CampaignManifest.defaultWidth, window: Int = CampaignManifest.defaultWindow, seed: Int = 0, directory: URL? = nil, loadIssues: [CampaignIssue] = []) {
        self.slug = slug
        self.title = title
        self.zones = zones
        self.width = width
        self.window = window
        self.seed = seed
        self.directory = directory
        self.loadIssues = loadIssues

        var zoneIndex: [String: Int] = [:]
        var levelIndex: [String: LevelPosition] = [:]
        var ordered: [CampaignLevel] = []
        for (z, zone) in zones.enumerated() {
            zoneIndex[zone.id] = zoneIndex[zone.id] ?? z
            for (i, level) in zone.levels.enumerated() where levelIndex[level.id] == nil {
                levelIndex[level.id] = LevelPosition(zone: z, index: i, order: ordered.count)
                ordered.append(level)
            }
        }
        self.zoneIndex = zoneIndex
        self.levelIndex = levelIndex
        self.orderedLevels = ordered
    }

    public func zone(_ id: String) -> CampaignZone? {
        zoneIndex[id].map { zones[$0] }
    }

    public func position(of level: String) -> LevelPosition? {
        levelIndex[level]
    }

    public func level(_ id: String) -> CampaignLevel? {
        levelIndex[id].map { zones[$0.zone].levels[$0.index] }
    }

    /// The zone a level belongs to.
    public func zone(containing level: String) -> CampaignZone? {
        levelIndex[level].map { zones[$0.zone] }
    }

    /// A zone's folder on disk (its levels, boards and map segment).
    public func folder(of zone: CampaignZone) -> URL? {
        directory?.appendingPathComponent(zone.id, isDirectory: true)
    }

    /// Where a new game starts: the first level, at the bottom.
    public var newGameLocation: SlotLocation {
        guard let first = orderedLevels.first, let zone = zone(containing: first.id) else {
            return SlotLocation(tier: .climb)
        }

        return SlotLocation(tier: .level, zone: zone.id, level: first.id)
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
    static let zoneManifestName = "zone.json"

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
        var zones: [CampaignZone] = []
        for folderName in manifest.zones {
            let folder = directory.appendingPathComponent(folderName)
            let zonePath = "\(folderName)/\(zoneManifestName)"
            let zoneManifest: ZoneManifest
            do {
                zoneManifest = try JSONDecoder().decode(ZoneManifest.self, from: Data(contentsOf: folder.appendingPathComponent(zoneManifestName)))
            } catch {
                issues.append(.unreadable(path: zonePath, reason: Self.reason(error)))
                continue
            }

            var loaded: [(level: Level, position: MapPoint?)] = []
            for slot in zoneManifest.levels {
                let path = "\(folderName)/\(slot.id).\(LevelCoding.fileExtension)"
                do {
                    let level = try LevelCoding.decode(Data(contentsOf: folder.appendingPathComponent("\(slot.id).\(LevelCoding.fileExtension)")))
                    if level.id != slot.id {
                        issues.append(.levelIDMismatch(path: path, listed: slot.id, found: level.id))
                    }
                    loaded.append((level, slot.position))
                } catch {
                    issues.append(.unreadable(path: path, reason: Self.reason(error)))
                }
            }

            // Positions: all given, or (none given) laid out automatically.
            let given = loaded.compactMap(\.position)
            if !given.isEmpty, given.count < loaded.count {
                issues.append(.partialPositions(zone: folderName))
            }
            let positions = given.count == loaded.count
                ? given
                : ZoneLayout.place(loaded.map(\.level), width: manifest.width, seed: Self.layoutSeed(campaign: manifest.seed, zone: folderName))
            let levels = zip(loaded, positions).map { CampaignLevel(level: $0.level, position: $1) }

            zones.append(CampaignZone(
                id: folderName,
                name: zoneManifest.name,
                style: zoneManifest.style,
                window: zoneManifest.window,
                introduces: zoneManifest.introduces ?? [],
                levels: levels,
            ))
        }

        return Campaign(
            slug: directory.lastPathComponent,
            title: manifest.title,
            zones: zones,
            width: manifest.width,
            window: manifest.window,
            seed: manifest.seed,
            directory: directory,
            loadIssues: issues,
        )
    }

    /// The seed a zone's automatic layout uses.
    static func layoutSeed(campaign seed: Int, zone: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in "layout:\(zone)".utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100_0000_01B3
        }
        return h ^ UInt64(bitPattern: Int64(seed))
    }

    private static func reason(_ error: any Error) -> String {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoSuchFileError {
            return "missing"
        }

        return error.localizedDescription
    }
}
