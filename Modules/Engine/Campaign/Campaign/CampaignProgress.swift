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

/// A biome's wreaths: white for solving its share of levels, gold for a gold
/// star on every level.
public struct BiomeWreaths: Hashable, Sendable {
    public var white: Bool
    public var gold: Bool

    public init(white: Bool, gold: Bool) {
        self.white = white
        self.gold = gold
    }

    public var count: Int {
        (white ? 1 : 0) + (gold ? 1 : 0)
    }
}

/// What a save slot has earned in a campaign, and what's open
/// (`docs/design/game-structure.md#Progress rules (decided 2026-11-28)`).
/// Everything is derived from the slot's level records, so a re-tuned level
/// (a new optimum) updates stars without touching saves.
public struct CampaignProgress: Sendable {
    public let campaign: Campaign
    public let slot: SaveSlot
    /// Wreaths across the whole campaign.
    public let wreathCount: Int
    public let goldWreathCount: Int

    public init(campaign: Campaign, slot: SaveSlot) {
        self.campaign = campaign
        self.slot = slot
        var total = 0, gold = 0
        for biome in campaign.biomes {
            let wreaths = Self.wreaths(of: biome, slot: slot)
            total += wreaths.count
            gold += wreaths.gold ? 1 : 0
        }
        self.wreathCount = total
        self.goldWreathCount = gold
    }

    // MARK: Levels

    public func stars(_ level: String) -> LevelStars {
        campaign.level(level).map { Self.stars($0, slot: slot) } ?? (slot.isSolved(level) ? .white : .unearned)
    }

    public func solvedCount(in biome: CampaignBiome) -> Int {
        biome.levels.count { slot.isSolved($0.id) }
    }

    /// Stars earned in a biome (white 1, gold 2 each).
    public func starCount(in biome: CampaignBiome) -> Int {
        biome.levels.reduce(0) { $0 + Self.stars($1, slot: slot).rawValue }
    }

    /// Open: its biome is open, and it's solved or within the biome's
    /// window past the solved count.
    public func isOpen(level id: String) -> Bool {
        guard let position = campaign.position(of: id) else {
            return false
        }

        let biome = campaign.biomes[position.biome]
        guard isOpen(biome: biome.id) else {
            return false
        }

        return slot.isSolved(id) || position.index <= solvedCount(in: biome) + biome.window
    }

    /// The level to pan to after solving `id`: the next open, unsolved level
    /// in the biome's order (wrapping around), or `nil` to zoom out to the
    /// biome map.
    public func nextLevel(after id: String) -> String? {
        guard let position = campaign.position(of: id) else {
            return nil
        }

        let levels = campaign.biomes[position.biome].levels
        let order = levels[(position.index + 1)...] + levels[..<position.index]
        return order.first { !slot.isSolved($0.id) && isOpen(level: $0.id) }?.id
    }

    // MARK: Biomes

    public func wreaths(of biome: CampaignBiome) -> BiomeWreaths {
        Self.wreaths(of: biome, slot: slot)
    }

    public func isOpen(biome id: String) -> Bool {
        guard let biome = campaign.biome(id) else {
            return false
        }

        return id == campaign.start || (wreathCount >= biome.requires.wreaths && goldWreathCount >= biome.requires.gold)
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

    static func wreaths(of biome: CampaignBiome, slot: SaveSlot) -> BiomeWreaths {
        guard !biome.levels.isEmpty else {
            return BiomeWreaths(white: false, gold: false)
        }

        let solved = biome.levels.count { slot.isSolved($0.id) }
        let allGold = biome.levels.allSatisfy { stars($0, slot: slot) == .gold }
        return BiomeWreaths(white: solved >= biome.wreathTarget, gold: allGold)
    }
}
