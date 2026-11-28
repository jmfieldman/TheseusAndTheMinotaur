//
//  SaveStoreManagerImpl.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import Logging
import SaveSlots
import SaveStoreManager
import SwiftAsyncEx

@MainActor
public final class SaveStoreManagerImpl: SaveStoreManager {
    private let cloud: any CloudKeyValueStore
    private let directory: URL
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let cloudAccount: @Sendable () -> Bool
    private let mutableRevision = MutableProperty(0)
    /// Reconciled slots by key (deletion markers included).
    private var cache: [String: SaveSlot?] = [:]
    private var observer: (any NSObjectProtocol)?

    public private(set) lazy var revision = Property(mirroring: mutableRevision)

    /// - Parameters:
    ///   - cloud: iCloud key-value storage (or a stand-in).
    ///   - directory: the local copies, one JSON file per slot.
    ///   - defaults: this device's own state.
    ///   - now: the clock.
    ///   - cloudAccount: whether an iCloud account is signed in.
    public init(
        cloud: any CloudKeyValueStore = UbiquitousKeyValueStore(),
        directory: URL = SaveStoreManagerImpl.defaultDirectory,
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        cloudAccount: @escaping @Sendable () -> Bool = { FileManager.default.ubiquityIdentityToken != nil },
    ) {
        self.cloud = cloud
        self.directory = directory
        self.defaults = defaults
        self.now = now
        self.cloudAccount = cloudAccount
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if let name = cloud.externalChangeNotification {
            self.observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let keys = notification.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
                MainActor.assumeIsolated {
                    self?.handleExternalChange(keys: keys)
                }
            }
        }
        cloud.synchronize()
    }

    /// `Application Support/Saves`.
    public nonisolated static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Saves", isDirectory: true)
    }

    public var isCloudAvailable: Bool {
        cloudAccount()
    }

    // MARK: Slots

    public func slot(campaign: String, number: Int) -> SaveSlot? {
        let stored = reconciled(SaveSlotKey.key(campaign: campaign, slot: number))
        return stored?.isDeleted == true ? nil : stored
    }

    @discardableResult
    public func save(_ slot: SaveSlot, campaign: String, number: Int) -> SaveSlot {
        var slot = slot
        slot.lastPlayed = now()
        let key = SaveSlotKey.key(campaign: campaign, slot: number)
        // Re-read both copies: the other device may have saved since. The new
        // save comes first so it wins a tie (two saves in the same instant).
        cache[key] = nil
        let merged = reconciled(key).map { SaveSlot.merged(slot, $0) } ?? slot
        store(merged, key: key)
        return merged
    }

    public func delete(campaign: String, number: Int) {
        store(SaveSlot.deleted(at: now()), key: SaveSlotKey.key(campaign: campaign, slot: number))
        if lastSlot(campaign: campaign) == number {
            setLastSlot(nil, campaign: campaign)
        }
    }

    /// The merged local and iCloud copies, written back wherever they
    /// differ. Cached until the other device changes the key.
    private func reconciled(_ key: String) -> SaveSlot? {
        if let cached = cache[key] {
            return cached
        }

        let local = read(localURL(key))
        let remote = cloud.data(forKey: key).flatMap { try? SaveSlot.decode($0) }
        let merged: SaveSlot? =
            switch (local, remote) {
            case let (local?, remote?): SaveSlot.merged(local, remote)
            case let (local?, nil): local
            case let (nil, remote?): remote
            case (nil, nil): nil
            }

        if let merged {
            if merged != local {
                writeLocal(merged, key: key)
            }
            if merged != remote {
                writeCloud(merged, key: key)
            }
        }
        cache[key] = .some(merged)
        return merged
    }

    private func store(_ slot: SaveSlot, key: String) {
        writeLocal(slot, key: key)
        writeCloud(slot, key: key)
        cache[key] = .some(slot)
        mutableRevision.value += 1
    }

    /// Another device changed keys: drop them from the cache, reconcile, and
    /// tell observers.
    func handleExternalChange(keys: [String]) {
        let slotKeys = keys.filter { $0.contains(".slot.") }
        guard !slotKeys.isEmpty else {
            return
        }

        for key in slotKeys {
            cache[key] = nil
            _ = reconciled(key)
        }
        mutableRevision.value += 1
    }

    // MARK: Files

    private func localURL(_ key: String) -> URL {
        directory.appendingPathComponent("\(key).json")
    }

    private func read(_ url: URL) -> SaveSlot? {
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }

        do {
            return try SaveSlot.decode(data)
        } catch {
            Log(.game, .error, "Unreadable save \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    private func writeLocal(_ slot: SaveSlot, key: String) {
        do {
            try slot.encode().write(to: localURL(key), options: .atomic)
        } catch {
            Log(.game, .error, "Couldn't write save \(key): \(error)")
        }
    }

    private func writeCloud(_ slot: SaveSlot, key: String) {
        guard let data = try? slot.encode() else {
            return
        }

        cloud.set(data, forKey: key)
    }

    // MARK: This device

    public func lastSlot(campaign: String) -> Int? {
        let number = defaults.integer(forKey: "lastSlot.\(campaign)")
        return Self.slotNumbers.contains(number) ? number : nil
    }

    public func setLastSlot(_ number: Int?, campaign: String) {
        if let number {
            defaults.set(number, forKey: "lastSlot.\(campaign)")
        } else {
            defaults.removeObject(forKey: "lastSlot.\(campaign)")
        }
    }

    public var lastSessionEnded: Date? {
        get { defaults.object(forKey: "lastSessionEnded") as? Date }
        set { defaults.set(newValue, forKey: "lastSessionEnded") }
    }
}
