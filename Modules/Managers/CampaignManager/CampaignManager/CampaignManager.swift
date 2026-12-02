//
//  CampaignManager.swift
//  Copyright © 2026 Theseus.
//

import Campaign
import Foundation
import SaveSlots
import SwiftAsyncEx

/// What a slot card shows in the slot picker.
public struct SlotSummary: Hashable, Sendable {
    public var number: Int
    /// The zone the player is in (or last was).
    public var zoneName: String?
    public var solved: Int
    public var total: Int
    public var goldStars: Int
    public var lastPlayed: Date?

    public init(number: Int, zoneName: String?, solved: Int, total: Int, goldStars: Int, lastPlayed: Date?) {
        self.number = number
        self.zoneName = zoneName
        self.solved = solved
        self.total = total
        self.goldStars = goldStars
        self.lastPlayed = lastPlayed
    }
}

/// The current campaign and the slot being played: the game's progress
/// state between the title screen, the maps and the level screen
/// (`docs/design/game-structure.md`).
@MainActor
public protocol CampaignManager: AnyObject, Sendable {
    /// Every bundled campaign's slug.
    var slugs: [String] { get }
    /// The current campaign (`nil` if none could be loaded).
    var campaign: Property<Campaign?> { get }
    /// Debug builds: switch campaigns (remembered on this device).
    func select(slug: String)

    /// The slot being played, 1…3.
    var activeSlot: Property<Int?> { get }
    /// What's earned and open in the active slot.
    var progress: Property<CampaignProgress?> { get }
    /// Whether iCloud is signed in (saves sync).
    var isCloudAvailable: Bool { get }

    /// Cards for the slot picker, `nil` for empty slots. Updates when a slot
    /// changes here or on another device.
    var summaries: Property<[SlotSummary?]> { get }
    /// The slot this device last played in the current campaign, if it
    /// still holds a game.
    var lastSlot: Int? { get }
    /// Opens a slot: a new game if it's empty, otherwise the game in it.
    /// Returns where to go.
    @discardableResult
    func open(slot number: Int) -> SlotLocation
    func delete(slot number: Int)

    /// Where the active slot is, saved as the player moves.
    var location: SlotLocation? { get }
    func updateLocation(_ location: SlotLocation)
    /// Records a solved level in the active slot.
    func recordSolve(level: String, moves: Int)

    /// The folder holding a campaign level's file and voxel board.
    func folder(ofLevel id: String) -> URL?

    /// Called when the app goes to the background.
    func endSession()
    /// iOS: skip the title and resume when the last session ended less
    /// than 48 hours ago on this device.
    var shouldResumeOnLaunch: Bool { get }
}

public extension CampaignManager {
    /// The level a location plays: its level, or for the climb the level
    /// the player is on (the lowest open, unsolved one).
    func level(for location: SlotLocation) -> String? {
        guard let campaign = campaign.value else {
            return nil
        }

        if let level = location.level, campaign.level(level) != nil {
            return level
        }

        return progress.value?.currentLevel ?? campaign.orderedLevels.first?.id
    }
}
