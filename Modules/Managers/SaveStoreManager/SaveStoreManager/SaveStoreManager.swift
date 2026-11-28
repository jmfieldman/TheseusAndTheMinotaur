//
//  SaveStoreManager.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import SaveSlots
import SwiftAsyncEx

/// The player's save slots, three per campaign, kept on the device and in
/// iCloud key-value storage so they travel between iPhone and Apple TV
/// (`docs/design/game-structure.md#Save data`).
///
/// Slots are numbered 1…3. Every read and write merges the local and iCloud
/// copies (`SaveSlot.merged`), so progress from either device is never lost.
/// Without iCloud the game plays locally and merges when it comes back.
@MainActor
public protocol SaveStoreManager: AnyObject, Sendable {
    /// Bumps whenever any slot changes, here or from the other device.
    var revision: Property<Int> { get }
    /// Whether an iCloud account is signed in (when it isn't, saves stay
    /// on this device and the game shows a warning).
    var isCloudAvailable: Bool { get }

    /// The slot, or `nil` if it's empty (never used or deleted).
    func slot(campaign: String, number: Int) -> SaveSlot?
    /// Saves a slot, stamped as played now and merged with the stored copies.
    /// Returns what was stored.
    @discardableResult
    func save(_ slot: SaveSlot, campaign: String, number: Int) -> SaveSlot
    /// Empties a slot on every device.
    func delete(campaign: String, number: Int)

    // MARK: This device only

    /// The slot this device last played in a campaign.
    func lastSlot(campaign: String) -> Int?
    func setLastSlot(_ number: Int?, campaign: String)
    /// When this device's last play session ended (for resuming on launch).
    var lastSessionEnded: Date? { get set }
}

public extension SaveStoreManager {
    /// Slot numbers, 1…3.
    static var slotNumbers: ClosedRange<Int> {
        1 ... SaveSlotKey.count
    }

    /// Every slot of a campaign, `nil` for empty ones, in order.
    func slots(campaign: String) -> [SaveSlot?] {
        Self.slotNumbers.map { slot(campaign: campaign, number: $0) }
    }
}
