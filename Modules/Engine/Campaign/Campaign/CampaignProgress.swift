//
//  CampaignProgress.swift
//  Copyright © 2026 Theseus.
//

import SaveSlots

/// A level's stars: white for solving it, gold for solving it in the
/// optimal move count.
public enum LevelStars: Int, Comparable, Sendable {
    case unearned
    case white
    case gold

    public static func < (lhs: LevelStars, rhs: LevelStars) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// What a save slot has earned on the climb, and which levels are open
/// (`docs/design/the-climb.md#Progress`). Everything is derived from the
/// slot's level records, so a re-tuned level (a new optimum) updates stars
/// without touching saves.
public struct CampaignProgress: Sendable {
    public let campaign: Campaign
    public let slot: SaveSlot
    /// Solved levels in the whole climb.
    public let solvedCount: Int
    /// The first zone (bottom up) with a window of 0 that isn't fully
    /// solved: nothing above it opens until it is (the tutorial).
    private let gateZone: Int?

    public init(campaign: Campaign, slot: SaveSlot) {
        self.campaign = campaign
        self.slot = slot
        self.solvedCount = campaign.orderedLevels.count { slot.isSolved($0.id) }
        self.gateZone = campaign.zones.indices.first { z in
            campaign.zones[z].window == 0 && !campaign.zones[z].levels.allSatisfy { slot.isSolved($0.id) }
        }
    }

    // MARK: Levels

    public func stars(_ level: String) -> LevelStars {
        campaign.level(level).map { Self.stars($0, slot: slot) } ?? (slot.isSolved(level) ? .white : .unearned)
    }

    /// Stars earned in a zone (white 1, gold 2 each).
    public func starCount(in zone: CampaignZone) -> Int {
        zone.levels.reduce(0) { $0 + Self.stars($1, slot: slot).rawValue }
    }

    public func solvedCount(in zone: CampaignZone) -> Int {
        zone.levels.count { slot.isSolved($0.id) }
    }

    /// Open: solved, or within the window above the solved count (the
    /// zone's window if it sets one), and not above an unfinished strictly
    /// ordered zone.
    public func isOpen(level id: String) -> Bool {
        guard let position = campaign.position(of: id) else {
            return false
        }

        if slot.isSolved(id) {
            return true
        }
        if let gateZone, position.zone > gateZone {
            return false
        }

        let zone = campaign.zones[position.zone]
        if let window = zone.window, window == 0 {
            // In order within the zone.
            return position.index <= solvedCount(in: zone)
        }

        return position.order <= solvedCount + (zone.window ?? campaign.window)
    }

    /// The level to move on to after solving `id`: the next open, unsolved
    /// level above it, else the lowest open, unsolved level anywhere, else
    /// `nil` (zoom out to the climb).
    public func nextLevel(after id: String) -> String? {
        let levels = campaign.orderedLevels
        let start = campaign.position(of: id).map { $0.order + 1 } ?? 0
        let candidates = levels[min(start, levels.count)...] + levels[..<min(start, levels.count)]
        return candidates.first { $0.id != id && !slot.isSolved($0.id) && isOpen(level: $0.id) }?.id
    }

    /// The level the player is on: the lowest open, unsolved one, else the
    /// last level.
    public var currentLevel: String? {
        campaign.orderedLevels.first { !slot.isSolved($0.id) && isOpen(level: $0.id) }?.id ?? campaign.orderedLevels.last?.id
    }

    // MARK: Rules

    static func stars(_ level: CampaignLevel, slot: SaveSlot) -> LevelStars {
        guard let best = slot.best(level.id) else {
            return .unearned
        }

        if let optimal = level.optimalMoves, best <= optimal {
            return .gold
        }

        return .white
    }
}
