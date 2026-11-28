//
//  CampaignValidation.swift
//  Copyright © 2026 Theseus.
//

/// Something wrong with a campaign's data.
public enum CampaignIssue: Hashable, Sendable {
    case unreadable(path: String, reason: String)
    case levelIDMismatch(path: String, listed: String, found: String)
    case duplicateBiome(String)
    case duplicateLevel(String)
    case unknownStart(String)
    case emptyBiome(String)
    case unsolvedLevel(String)
    case badWindow(biome: String, window: Int)
    case badWreathShare(biome: String, share: Double)
    case overlappingLevels(biome: String, String, String)
    case unreachableBiome(String)

    public var message: String {
        switch self {
        case let .unreadable(path, reason): "\(path): couldn't read (\(reason))"
        case let .levelIDMismatch(path, listed, found): "\(path): listed as “\(listed)” but its id is “\(found)”"
        case let .duplicateBiome(id): "biome “\(id)” is listed twice"
        case let .duplicateLevel(id): "level “\(id)” is listed more than once"
        case let .unknownStart(id): "the start biome “\(id)” isn't in the campaign"
        case let .emptyBiome(id): "biome “\(id)” has no levels"
        case let .unsolvedLevel(id): "level “\(id)” has no solver summary (solve and save it)"
        case let .badWindow(biome, window): "biome “\(biome)”: window \(window) is negative"
        case let .badWreathShare(biome, share): "biome “\(biome)”: wreath share \(share) isn't in (0, 1]"
        case let .overlappingLevels(biome, a, b): "biome “\(biome)”: levels “\(a)” and “\(b)” overlap on the map"
        case let .unreachableBiome(id): "biome “\(id)” can never open: not enough wreaths before it"
        }
    }
}

public extension Campaign {
    /// Every problem with the campaign: load problems, then structure.
    /// Empty means the campaign is ready to play.
    func validate() -> [CampaignIssue] {
        var issues = loadIssues

        var seenBiomes = Set<String>()
        var seenLevels = Set<String>()
        for biome in biomes {
            if !seenBiomes.insert(biome.id).inserted {
                issues.append(.duplicateBiome(biome.id))
            }
            if biome.levels.isEmpty {
                issues.append(.emptyBiome(biome.id))
            }
            if biome.window < 0 {
                issues.append(.badWindow(biome: biome.id, window: biome.window))
            }
            if !(biome.wreathShare > 0 && biome.wreathShare <= 1) {
                issues.append(.badWreathShare(biome: biome.id, share: biome.wreathShare))
            }
            for level in biome.levels {
                if !seenLevels.insert(level.id).inserted {
                    issues.append(.duplicateLevel(level.id))
                }
                if level.optimalMoves == nil {
                    issues.append(.unsolvedLevel(level.id))
                }
            }
            issues += overlaps(in: biome)
        }

        if biome(start) == nil {
            issues.append(.unknownStart(start))
        } else {
            issues += unreachableBiomes()
        }
        return issues
    }

    /// Levels whose boards cover the same map tiles.
    private func overlaps(in biome: CampaignBiome) -> [CampaignIssue] {
        var issues: [CampaignIssue] = []
        let levels = biome.levels
        for i in levels.indices {
            for j in levels.indices where j > i {
                let a = levels[i], b = levels[j]
                let separate = a.position.x + Double(a.level.width) <= b.position.x
                    || b.position.x + Double(b.level.width) <= a.position.x
                    || a.position.y + Double(a.level.height) <= b.position.y
                    || b.position.y + Double(b.level.height) <= a.position.y
                if !separate {
                    issues.append(.overlappingLevels(biome: biome.id, a.id, b.id))
                }
            }
        }
        return issues
    }

    /// Biomes that stay shut even for a player who earns every wreath of
    /// every biome that opens.
    private func unreachableBiomes() -> [CampaignIssue] {
        var open: Set<String> = [start]
        var changed = true
        while changed {
            changed = false
            let earnable = biomes.filter { open.contains($0.id) && !$0.levels.isEmpty }
            let total = earnable.count * 2
            let gold = earnable.count
            for biome in biomes where !open.contains(biome.id) {
                if total >= biome.requires.wreaths, gold >= biome.requires.gold {
                    open.insert(biome.id)
                    changed = true
                }
            }
        }
        return biomes.filter { !open.contains($0.id) }.map { .unreachableBiome($0.id) }
    }
}
