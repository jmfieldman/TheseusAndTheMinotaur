//
//  ClimbImageExport.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import Campaign
import Foundation
@testable import OverworldUIImpl
import Testing

/// `make climb-images`: bakes each campaign's climb images (`<campaign>/climb/`)
/// under `THESEUS_CLIMB_BAKE` (the repo's `Campaigns/`) when they're missing
/// or stale, through the game's own scene on the Mac. Run `make maps` first:
/// the images are of the saved map segments. Skipped in normal test runs.
struct ClimbImageExport {
    static let folder = ProcessInfo.processInfo.environment["THESEUS_CLIMB_BAKE"].map { URL(fileURLWithPath: $0) }
    static let force = ProcessInfo.processInfo.environment["THESEUS_CLIMB_BAKE_FORCE"] == "1"

    @Test(.enabled(if: folder != nil), .timeLimit(.minutes(30)))
    @MainActor
    func bakeEveryCampaign() async throws {
        let root = try #require(Self.folder)
        for slug in Campaign.slugs(in: root) {
            let campaign = try Campaign.load(from: root.appendingPathComponent(slug))
            let source = try #require(ClimbScreenModel.savedSource(campaign), "\(slug): map segments are missing or stale; run make maps")
            guard Self.force || source.images == nil, let folder = ClimbScreenModel.imagesFolder(campaign) else {
                continue
            }

            let levels = Dictionary(campaign.orderedLevels.map { ($0.id, $0.level) }) { first, _ in first }
            try await ClimbImageBaker.bake(source, levels: levels, to: folder)
        }
    }
}
