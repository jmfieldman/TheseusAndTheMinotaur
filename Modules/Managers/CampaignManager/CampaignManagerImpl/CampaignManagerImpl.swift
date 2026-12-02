//
//  CampaignManagerImpl.swift
//  Copyright © 2026 Theseus.
//

import AppEnvironment
import Campaign
import CampaignManager
import Foundation
import Inject
import Logging
import SaveSlots
import SaveStoreManager
import SwiftAsyncEx

@MainActor
public final class CampaignManagerImpl: CampaignManager {
    /// The campaign Release builds play.
    public static let mainSlug = "main"
    /// How long after the last session iOS resumes straight into the game.
    public static let resumeWindow: TimeInterval = 48 * 60 * 60

    private let directory: URL?
    private let store: any SaveStoreManager
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let allowsSelection: Bool

    private let mutableCampaign = MutableProperty<Campaign?>(nil)
    private let mutableActiveSlot = MutableProperty<Int?>(nil)
    private let mutableProgress = MutableProperty<CampaignProgress?>(nil)
    private let mutableSummaries = MutableProperty<[SlotSummary?]>([nil, nil, nil])

    public let slugs: [String]
    public private(set) lazy var campaign = Property(mirroring: mutableCampaign)
    public private(set) lazy var activeSlot = Property(mirroring: mutableActiveSlot)
    public private(set) lazy var progress = Property(mirroring: mutableProgress)
    public private(set) lazy var summaries = Property(mirroring: mutableSummaries)

    /// The active slot's data.
    private var slot: SaveSlot?

    /// - Parameters:
    ///   - directory: the campaign folders.
    ///   - allowsSelection: whether `select(slug:)` may pick a campaign other
    ///     than `main` (Debug builds).
    public init(
        directory: URL?,
        store: any SaveStoreManager,
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        allowsSelection: Bool,
    ) {
        self.directory = directory
        self.store = store
        self.defaults = defaults
        self.now = now
        self.allowsSelection = allowsSelection
        self.slugs = directory.map(Campaign.slugs(in:)) ?? []

        let chosen = allowsSelection ? defaults.string(forKey: "debug.campaign") : nil
        let slug = [chosen, Self.mainSlug].compactMap(\.self).first { slugs.contains($0) } ?? slugs.first
        if let slug {
            load(slug)
        }

        Task.observe(bindTo: self, expression: { [store] in store.revision.value }) { [weak self] _ in
            self?.refresh()
        }
    }

    /// The game's manager: campaigns from the environment, slots from the
    /// save store. Debug builds may switch campaigns.
    public convenience init() {
        let environment: AppEnvironment = Inject()
        let store: SaveStoreManager = Inject()
        #if DEBUG
        let allowsSelection = true
        #else
        let allowsSelection = false
        #endif
        self.init(directory: environment.campaignsDirectory, store: store, allowsSelection: allowsSelection)
    }

    // MARK: Campaigns

    public func select(slug: String) {
        guard allowsSelection, slugs.contains(slug) else {
            return
        }

        defaults.set(slug, forKey: "debug.campaign")
        mutableActiveSlot.value = nil
        slot = nil
        load(slug)
    }

    private func load(_ slug: String) {
        guard let directory else {
            return
        }

        do {
            let campaign = try Campaign.load(from: directory.appendingPathComponent(slug))
            for issue in campaign.validate() {
                Log(.game, .error, "Campaign \(slug): \(issue.message)")
            }
            mutableCampaign.value = campaign
        } catch {
            Log(.game, .error, "Campaign \(slug): \((error as? CampaignError)?.message ?? "\(error)")")
            mutableCampaign.value = nil
        }
        refresh()
    }

    // MARK: Slots

    public var isCloudAvailable: Bool {
        store.isCloudAvailable
    }

    public var lastSlot: Int? {
        guard let campaign = campaign.value, let number = store.lastSlot(campaign: campaign.slug) else {
            return nil
        }

        return store.slot(campaign: campaign.slug, number: number) == nil ? nil : number
    }

    @discardableResult
    public func open(slot number: Int) -> SlotLocation {
        guard let campaign = campaign.value else {
            return SlotLocation(tier: .climb)
        }

        var slot = store.slot(campaign: campaign.slug, number: number) ?? SaveSlot(campaign: campaign.slug, date: now())
        if slot.location == nil {
            slot.location = campaign.newGameLocation
        }
        self.slot = store.save(slot, campaign: campaign.slug, number: number)
        store.setLastSlot(number, campaign: campaign.slug)
        mutableActiveSlot.value = number
        refresh()
        return self.slot?.location ?? campaign.newGameLocation
    }

    public func delete(slot number: Int) {
        guard let campaign = campaign.value else {
            return
        }

        store.delete(campaign: campaign.slug, number: number)
        if activeSlot.value == number {
            mutableActiveSlot.value = nil
            slot = nil
        }
        refresh()
    }

    public var location: SlotLocation? {
        slot?.location
    }

    public func updateLocation(_ location: SlotLocation) {
        mutate { $0.location = location }
    }

    public func recordSolve(level: String, moves: Int) {
        mutate { $0.recordSolve(level, moves: moves) }
    }

    private func mutate(_ change: (inout SaveSlot) -> Void) {
        guard let campaign = campaign.value, let number = activeSlot.value, var slot else {
            return
        }

        change(&slot)
        self.slot = store.save(slot, campaign: campaign.slug, number: number)
        refresh()
    }

    /// Re-reads the slots (after a change here or on another device).
    private func refresh() {
        guard let campaign = campaign.value else {
            mutableSummaries.value = [nil, nil, nil]
            mutableProgress.value = nil
            return
        }

        var summaries: [SlotSummary?] = []
        for number in 1 ... SaveSlotKey.count {
            let stored = store.slot(campaign: campaign.slug, number: number)
            summaries.append(stored.map { Self.summary(of: $0, number: number, in: campaign) })
            if number == activeSlot.value {
                slot = stored
            }
        }
        mutableSummaries.value = summaries
        if activeSlot.value != nil, slot == nil {
            // Deleted on another device.
            mutableActiveSlot.value = nil
        }
        mutableProgress.value = slot.map { CampaignProgress(campaign: campaign, slot: $0) }
    }

    static func summary(of slot: SaveSlot, number: Int, in campaign: Campaign) -> SlotSummary {
        let progress = CampaignProgress(campaign: campaign, slot: slot)
        let levels = campaign.orderedLevels
        let level = slot.location?.level ?? progress.currentLevel
        return SlotSummary(
            number: number,
            zoneName: level.flatMap { campaign.zone(containing: $0) }?.name ?? slot.location?.zone.flatMap { campaign.zone($0) }?.name,
            solved: progress.solvedCount,
            total: levels.count,
            goldStars: levels.count { progress.stars($0.id) == .gold },
            lastPlayed: slot.lastPlayed,
        )
    }

    // MARK: Files

    public func folder(ofLevel id: String) -> URL? {
        guard let directory, let campaign = campaign.value, let zone = campaign.zone(containing: id) else {
            return nil
        }

        return directory.appendingPathComponent(campaign.slug).appendingPathComponent(zone.id)
    }

    // MARK: Sessions

    public func endSession() {
        store.lastSessionEnded = now()
    }

    public var shouldResumeOnLaunch: Bool {
        guard let ended = store.lastSessionEnded, lastSlot != nil else {
            return false
        }

        return now().timeIntervalSince(ended) < Self.resumeWindow
    }
}
