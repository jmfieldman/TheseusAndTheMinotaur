//
//  CampaignValidation.swift
//  Copyright © 2026 Theseus.
//

/// Something wrong with a campaign's data.
public enum CampaignIssue: Hashable, Sendable {
    case unreadable(path: String, reason: String)
    case levelIDMismatch(path: String, listed: String, found: String)
    case duplicateZone(String)
    case duplicateLevel(String)
    case noZones
    case emptyZone(String)
    case unsolvedLevel(String)
    case badWindow(zone: String?, window: Int)
    case badWidth(Int)
    case levelOutsideWidth(zone: String, level: String)
    case overlappingLevels(zone: String, String, String)
    /// Some of a zone's levels have positions and some don't (all are laid
    /// out automatically).
    case partialPositions(zone: String)

    public var message: String {
        switch self {
        case let .unreadable(path, reason): "\(path): couldn't read (\(reason))"
        case let .levelIDMismatch(path, listed, found): "\(path): listed as “\(listed)” but its id is “\(found)”"
        case let .duplicateZone(id): "zone “\(id)” is listed twice"
        case let .duplicateLevel(id): "level “\(id)” is listed more than once"
        case .noZones: "the campaign has no zones"
        case let .emptyZone(id): "zone “\(id)” has no levels"
        case let .unsolvedLevel(id): "level “\(id)” has no solver summary (solve and save it)"
        case let .badWindow(zone, window): "\(zone.map { "zone “\($0)”" } ?? "the campaign"): window \(window) is negative"
        case let .badWidth(width): "the climb's width \(width) is too small"
        case let .levelOutsideWidth(zone, level): "zone “\(zone)”: level “\(level)” runs past the climb's width"
        case let .overlappingLevels(zone, a, b): "zone “\(zone)”: levels “\(a)” and “\(b)” overlap"
        case let .partialPositions(zone): "zone “\(zone)”: only some levels have positions (give all or none; laid out automatically)"
        }
    }
}

public extension Campaign {
    /// Every problem with the campaign: load problems, then structure.
    /// Empty means the campaign is ready to play.
    func validate() -> [CampaignIssue] {
        var issues = loadIssues
        if zones.isEmpty {
            issues.append(.noZones)
        }
        if width < 6 {
            issues.append(.badWidth(width))
        }
        if window < 0 {
            issues.append(.badWindow(zone: nil, window: window))
        }

        var seenZones = Set<String>()
        var seenLevels = Set<String>()
        for zone in zones {
            if !seenZones.insert(zone.id).inserted {
                issues.append(.duplicateZone(zone.id))
            }
            if zone.levels.isEmpty {
                issues.append(.emptyZone(zone.id))
            }
            if let window = zone.window, window < 0 {
                issues.append(.badWindow(zone: zone.id, window: window))
            }
            for level in zone.levels {
                if !seenLevels.insert(level.id).inserted {
                    issues.append(.duplicateLevel(level.id))
                }
                if level.optimalMoves == nil {
                    issues.append(.unsolvedLevel(level.id))
                }
                if level.position.x < 0 || Int(level.position.x.rounded()) + level.level.width > width {
                    issues.append(.levelOutsideWidth(zone: zone.id, level: level.id))
                }
            }
            issues += overlaps(in: zone)
        }
        return issues
    }

    /// Levels whose boards cover the same tiles.
    private func overlaps(in zone: CampaignZone) -> [CampaignIssue] {
        var issues: [CampaignIssue] = []
        let levels = zone.levels
        for i in levels.indices {
            for j in levels.indices where j > i {
                let a = levels[i], b = levels[j]
                let separate = a.position.x + Double(a.level.width) <= b.position.x
                    || b.position.x + Double(b.level.width) <= a.position.x
                    || a.position.y + Double(a.level.height) <= b.position.y
                    || b.position.y + Double(b.level.height) <= a.position.y
                if !separate {
                    issues.append(.overlappingLevels(zone: zone.id, a.id, b.id))
                }
            }
        }
        return issues
    }
}
