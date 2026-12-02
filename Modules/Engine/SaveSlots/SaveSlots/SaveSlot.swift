//
//  SaveSlot.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// One save slot: an open JSON dictionary with typed accessors for the keys
/// the game knows (`docs/design/game-structure.md#Save data`).
///
/// Keys a build doesn't know are kept as they are, so an older build never
/// drops what a newer one wrote. Anything derivable (stars, wreaths, which
/// levels are open) is computed from this, not stored.
public struct SaveSlot: Hashable, Sendable {
    public var values: [String: JSONValue]

    /// The layout version this build writes.
    public static let currentVersion = 1

    public init(values: [String: JSONValue] = [:]) {
        self.values = values
    }

    /// A fresh game in `campaign`, created and last played at `date`.
    public init(campaign: String, date: Date) {
        self.values = ["version": JSONValue(Self.currentVersion), "campaign": .string(campaign)]
        self.created = date
        self.lastPlayed = date
    }

    public subscript(key: String) -> JSONValue? {
        get { values[key] }
        set { values[key] = newValue }
    }

    /// A deleted slot: a marker kept in place of the slot, so a device that
    /// still has the old copy doesn't bring it back when it syncs.
    public static func deleted(at date: Date) -> SaveSlot {
        var slot = SaveSlot(values: ["deleted": true])
        slot.lastPlayed = date
        return slot
    }

    /// Whether this is a deletion marker (an empty slot).
    public var isDeleted: Bool {
        values["deleted"]?.bool == true
    }

    // MARK: Known keys

    public var version: Int {
        values["version"]?.int ?? 0
    }

    /// The campaign slug the slot belongs to.
    public var campaign: String? {
        values["campaign"]?.string
    }

    public var created: Date? {
        get { values["created"]?.string.flatMap(SlotDate.parse) }
        set { values["created"] = newValue.map { .string(SlotDate.format($0)) } }
    }

    public var lastPlayed: Date? {
        get { values["lastPlayed"]?.string.flatMap(SlotDate.parse) }
        set { values["lastPlayed"] = newValue.map { .string(SlotDate.format($0)) } }
    }

    /// Where the player is. `nil` for a game that hasn't been entered yet.
    public var location: SlotLocation? {
        get { values["location"].flatMap(SlotLocation.init(json:)) }
        set { values["location"] = newValue?.json }
    }

    /// Per-level records, keyed by level id. A level is solved when it has
    /// a record with a `best` move count.
    public var levels: [String: JSONValue] {
        get { values["levels"]?.object ?? [:] }
        set { values["levels"] = .object(newValue) }
    }

    /// The fewest moves a level was solved in.
    public func best(_ level: String) -> Int? {
        levels[level]?["best"]?.int
    }

    public func isSolved(_ level: String) -> Bool {
        best(level) != nil
    }

    public var solvedLevels: Set<String> {
        Set(levels.compactMap { id, record in record["best"]?.int == nil ? nil : id })
    }

    /// Records a solve, keeping the best move count.
    public mutating func recordSolve(_ level: String, moves: Int) {
        var record = levels[level]?.object ?? [:]
        let best = record["best"]?.int.map { min($0, moves) } ?? moves
        record["best"] = JSONValue(best)
        levels[level] = .object(record)
    }

    // MARK: Files

    /// Sorted-key JSON, so equal slots encode to equal bytes.
    public func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(values)
    }

    public static func decode(_ data: Data) throws -> SaveSlot {
        try SaveSlot(values: JSONDecoder().decode([String: JSONValue].self, from: data))
    }
}

/// Where a slot's player is: on the climb (the map of every level), or
/// inside a level with its exact history (`docs/design/the-climb.md`).
public struct SlotLocation: Hashable, Sendable {
    public enum Tier: String, Sendable {
        case climb
        case level
    }

    public var tier: Tier
    /// The zone of the level (informational; the level id decides).
    public var zone: String?
    public var level: String?
    /// Every turn of the level's session as action letters (`N E S W .`),
    /// including turns undone but still redoable.
    public var history: String
    /// How many of those turns are current (the undo cursor).
    public var cursor: Int

    public init(tier: Tier, zone: String? = nil, level: String? = nil, history: String = "", cursor: Int = 0) {
        self.tier = tier
        self.zone = zone
        self.level = level
        self.history = history
        self.cursor = cursor
    }

    public init?(json: JSONValue) {
        guard let name = json["tier"]?.string else {
            return nil
        }

        // Saves from before the climb were on the Crete or a biome map.
        let tier = Tier(rawValue: name) ?? (["crete", "biome"].contains(name) ? .climb : nil)
        guard let tier else {
            return nil
        }

        self.init(
            tier: tier,
            zone: json["zone"]?.string ?? json["biome"]?.string,
            level: json["level"]?.string,
            history: json["history"]?.string ?? "",
            cursor: json["cursor"]?.int ?? 0,
        )
    }

    public var json: JSONValue {
        var object: [String: JSONValue] = ["tier": .string(tier.rawValue)]
        object["zone"] = zone.map(JSONValue.string)
        object["level"] = level.map(JSONValue.string)
        if tier == .level {
            object["history"] = .string(history)
            object["cursor"] = JSONValue(cursor)
        }
        return .object(object)
    }
}

/// Slot dates: ISO 8601 with fractional seconds, so ordering survives a
/// round trip.
enum SlotDate {
    static func format(_ date: Date) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    }

    static func parse(_ text: String) -> Date? {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) {
            return date
        }

        return try? Date.ISO8601FormatStyle().parse(text)
    }
}

/// Where slots live: one key per slot, per campaign.
public enum SaveSlotKey {
    /// Slots per campaign.
    public static let count = 3

    /// `"<campaign slug>.slot.<1…3>"`.
    public static func key(campaign: String, slot: Int) -> String {
        "\(campaign).slot.\(slot)"
    }
}
