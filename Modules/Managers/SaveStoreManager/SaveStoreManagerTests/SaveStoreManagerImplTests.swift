//
//  SaveStoreManagerImplTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import SaveSlots
import SaveStoreManager
@testable import SaveStoreManagerImpl
import Testing

/// A clock the tests move by hand.
private final class Clock: @unchecked Sendable {
    var time = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(_ seconds: TimeInterval = 60) {
        time = time.addingTimeInterval(seconds)
    }
}

/// One device: its own folder and defaults, sharing a cloud with others.
@MainActor
private struct Device {
    let store: SaveStoreManagerImpl
    let directory: URL

    init(cloud: InMemoryKeyValueStore, clock: Clock, signedIn: Bool = true) {
        self.directory = FileManager.default.temporaryDirectory.appendingPathComponent("saves-\(ProcessInfo.processInfo.globallyUniqueString)")
        let defaults = UserDefaults(suiteName: "saves-\(ProcessInfo.processInfo.globallyUniqueString)") ?? .standard
        self.store = SaveStoreManagerImpl(cloud: cloud, directory: directory, defaults: defaults, now: { clock.time }, cloudAccount: { signedIn })
    }

    /// The same device after a relaunch (cache gone, files kept).
    func relaunched(cloud: InMemoryKeyValueStore, clock: Clock) -> SaveStoreManagerImpl {
        SaveStoreManagerImpl(cloud: cloud, directory: directory, defaults: .standard, now: { clock.time }, cloudAccount: { true })
    }
}

@MainActor
struct SaveStoreManagerImplTests {
    private let cloud = InMemoryKeyValueStore()
    private let clock = Clock()

    private func game(solves: [String: Int]) -> SaveSlot {
        var slot = SaveSlot(campaign: "test", date: clock.time)
        for (id, moves) in solves {
            slot.recordSolve(id, moves: moves)
        }
        return slot
    }

    @Test func slotsStartEmptyAndSaveLocallyAndToTheCloud() throws {
        let device = Device(cloud: cloud, clock: clock)
        #expect(device.store.slots(campaign: "test") == [nil, nil, nil])

        clock.advance()
        let saved = device.store.save(game(solves: ["a": 5]), campaign: "test", number: 2)
        #expect(saved.lastPlayed == clock.time)
        #expect(device.store.slot(campaign: "test", number: 2) == saved)
        #expect(device.store.slots(campaign: "test").map { $0 != nil } == [false, true, false])
        #expect(device.store.revision.value == 1)

        let cloudCopy = try SaveSlot.decode(#require(cloud.data(forKey: "test.slot.2")))
        #expect(cloudCopy == saved)
        #expect(device.relaunched(cloud: InMemoryKeyValueStore(), clock: clock).slot(campaign: "test", number: 2) == saved)
    }

    @Test func campaignsKeepSeparateSlots() {
        let device = Device(cloud: cloud, clock: clock)
        device.store.save(game(solves: ["a": 5]), campaign: "test", number: 1)
        #expect(device.store.slot(campaign: "main", number: 1) == nil)
    }

    @Test func progressFromTwoDevicesMerges() {
        let phone = Device(cloud: cloud, clock: clock)
        let tv = Device(cloud: cloud, clock: clock)

        clock.advance()
        phone.store.save(game(solves: ["a": 5]), campaign: "test", number: 1)
        // The TV reads the phone's game, plays on, and saves.
        var onTV = tv.store.slot(campaign: "test", number: 1) ?? game(solves: [:])
        onTV.recordSolve("b", moves: 7)
        onTV.location = SlotLocation(tier: .biome, biome: "stone")
        clock.advance()
        tv.store.save(onTV, campaign: "test", number: 1)

        // Meanwhile the phone, which hasn't heard of the TV's save, solves "c".
        var onPhone = phone.store.slot(campaign: "test", number: 1) ?? game(solves: [:])
        #expect(onPhone.solvedLevels == ["a"])
        onPhone.recordSolve("c", moves: 2)
        onPhone.location = SlotLocation(tier: .crete)
        clock.advance()
        phone.store.save(onPhone, campaign: "test", number: 1)

        // The change notifications arrive.
        tv.store.handleExternalChange(keys: ["test.slot.1"])
        phone.store.handleExternalChange(keys: ["test.slot.1", "unrelated"])
        for store in [phone.store, tv.store] {
            let slot = store.slot(campaign: "test", number: 1)
            #expect(slot?.solvedLevels == ["a", "b", "c"])
            #expect(slot?.location == SlotLocation(tier: .crete))
        }
    }

    @Test func offlineProgressMergesWhenTheCloudComesBack() {
        let offlineCloud = InMemoryKeyValueStore()
        let phone = Device(cloud: offlineCloud, clock: clock, signedIn: false)
        #expect(!phone.store.isCloudAvailable)
        clock.advance()
        phone.store.save(game(solves: ["a": 5]), campaign: "test", number: 1)

        // Another device saved to the real cloud in the meantime.
        let tv = Device(cloud: cloud, clock: clock)
        clock.advance()
        tv.store.save(game(solves: ["b": 3]), campaign: "test", number: 1)

        // Back online: the phone relaunches against the real cloud.
        let back = phone.relaunched(cloud: cloud, clock: clock)
        #expect(back.slot(campaign: "test", number: 1)?.solvedLevels == ["a", "b"])
        let cloudCopy = cloud.data(forKey: "test.slot.1").flatMap { try? SaveSlot.decode($0) }
        #expect(cloudCopy?.solvedLevels == ["a", "b"])
    }

    @Test func deletionReachesTheOtherDevice() {
        let phone = Device(cloud: cloud, clock: clock)
        let tv = Device(cloud: cloud, clock: clock)
        clock.advance()
        phone.store.save(game(solves: ["a": 5]), campaign: "test", number: 3)
        phone.store.setLastSlot(3, campaign: "test")
        #expect(tv.store.slot(campaign: "test", number: 3) != nil)

        clock.advance()
        phone.store.delete(campaign: "test", number: 3)
        #expect(phone.store.slot(campaign: "test", number: 3) == nil)
        #expect(phone.store.lastSlot(campaign: "test") == nil)

        tv.store.handleExternalChange(keys: ["test.slot.3"])
        #expect(tv.store.slot(campaign: "test", number: 3) == nil)

        // A new game in that slot afterwards is a normal slot again.
        clock.advance()
        tv.store.save(game(solves: [:]), campaign: "test", number: 3)
        #expect(tv.store.slot(campaign: "test", number: 3) != nil)
    }

    @Test func deviceStateStaysOnTheDevice() {
        let device = Device(cloud: cloud, clock: clock)
        #expect(device.store.lastSlot(campaign: "test") == nil)
        device.store.setLastSlot(2, campaign: "test")
        #expect(device.store.lastSlot(campaign: "test") == 2)
        #expect(device.store.lastSlot(campaign: "main") == nil)
        device.store.setLastSlot(nil, campaign: "test")
        #expect(device.store.lastSlot(campaign: "test") == nil)

        #expect(device.store.lastSessionEnded == nil)
        device.store.lastSessionEnded = clock.time
        #expect(device.store.lastSessionEnded == clock.time)
        #expect(cloud.data(forKey: "lastSlot.test") == nil)
    }
}
