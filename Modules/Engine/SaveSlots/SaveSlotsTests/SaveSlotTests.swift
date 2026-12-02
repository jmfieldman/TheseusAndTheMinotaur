//
//  SaveSlotTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
@testable import SaveSlots
import Testing

private let early = Date(timeIntervalSince1970: 1_800_000_000)
private let late = early.addingTimeInterval(3600.25)

struct JSONValueTests {
    @Test func roundTripsEveryKind() throws {
        let value: JSONValue = ["a": 1, "b": true, "c": "text", "d": [1, 2.5, nil], "e": ["nested": false]]
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == value)
    }

    @Test func numbersStayNumbersAndBoolsStayBools() throws {
        let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"one": 1, "zero": 0, "yes": true}"#.utf8))
        #expect(decoded["one"] == .number(1))
        #expect(decoded["zero"]?.int == 0)
        #expect(decoded["yes"] == .bool(true))
        #expect(JSONValue.number(2.5).int == nil)
    }
}

struct SaveSlotTests {
    @Test func aNewSlotHasItsCampaignAndDates() {
        let slot = SaveSlot(campaign: "test", date: early)
        #expect(slot.campaign == "test")
        #expect(slot.version == SaveSlot.currentVersion)
        #expect(slot.created == early)
        #expect(slot.lastPlayed == early)
        #expect(slot.location == nil)
        #expect(slot.solvedLevels.isEmpty)
    }

    @Test func solvesKeepTheBest() {
        var slot = SaveSlot(campaign: "test", date: early)
        slot.recordSolve("a", moves: 12)
        slot.recordSolve("a", moves: 15)
        #expect(slot.best("a") == 12)
        slot.recordSolve("a", moves: 9)
        #expect(slot.best("a") == 9)
        #expect(slot.isSolved("a") && !slot.isSolved("b"))
        #expect(slot.solvedLevels == ["a"])
    }

    @Test func unknownKeysSurviveARoundTrip() throws {
        var slot = SaveSlot(campaign: "test", date: early)
        slot["future"] = ["feature": true]
        slot.levels = ["a": ["best": 7, "pickups": 3]]
        slot.recordSolve("a", moves: 6)
        let decoded = try SaveSlot.decode(slot.encode())
        #expect(decoded == slot)
        #expect(decoded["future"]?["feature"] == .bool(true))
        #expect(decoded.levels["a"]?["pickups"]?.int == 3)
        #expect(decoded.best("a") == 6)
        #expect(decoded.lastPlayed == early)
    }

    @Test func locationsRoundTrip() throws {
        var slot = SaveSlot(campaign: "test", date: early)
        let inLevel = SlotLocation(tier: .level, zone: "stone", level: "stone-04", history: "EEW.N", cursor: 3)
        slot.location = inLevel
        #expect(try SaveSlot.decode(slot.encode()).location == inLevel)

        slot.location = SlotLocation(tier: .climb)
        #expect(slot.location == SlotLocation(tier: .climb))
        #expect(slot["location"]?["history"] == nil)
    }

    @Test func oldMapLocationsReadAsTheClimb() {
        #expect(SlotLocation(json: ["tier": "crete"]) == SlotLocation(tier: .climb))
        #expect(SlotLocation(json: ["tier": "biome", "biome": "stone"]) == SlotLocation(tier: .climb, zone: "stone"))
        #expect(SlotLocation(json: ["tier": "level", "biome": "stone", "level": "s1"])?.zone == "stone")
    }

    @Test func slotKeysArePerCampaign() {
        #expect(SaveSlotKey.key(campaign: "main", slot: 2) == "main.slot.2")
        #expect(SaveSlotKey.count == 3)
    }
}

struct SaveSlotMergeTests {
    private func slot(at date: Date, solves: [String: Int], location: SlotLocation) -> SaveSlot {
        var slot = SaveSlot(campaign: "test", date: date)
        for (id, moves) in solves {
            slot.recordSolve(id, moves: moves)
        }
        slot.location = location
        return slot
    }

    @Test func progressIsAUnionAndLocationComesFromTheNewer() {
        let phone = slot(at: early, solves: ["a": 10, "b": 8], location: SlotLocation(tier: .level, zone: "x", level: "b", history: "NN", cursor: 2))
        var tv = slot(at: late, solves: ["a": 12, "c": 5], location: SlotLocation(tier: .climb))
        tv.created = late

        for merged in [SaveSlot.merged(phone, tv), SaveSlot.merged(tv, phone)] {
            #expect(merged.best("a") == 10)
            #expect(merged.best("b") == 8)
            #expect(merged.best("c") == 5)
            #expect(merged.location == SlotLocation(tier: .climb))
            #expect(merged.lastPlayed == late)
            #expect(merged.created == early)
        }
    }

    @Test func unknownKeysComeFromTheNewerAndFillFromTheOlder() {
        var older = SaveSlot(campaign: "test", date: early)
        older["onlyOld"] = 1
        older["both"] = "old"
        older.levels = ["a": ["best": 4, "note": "old"]]
        var newer = SaveSlot(campaign: "test", date: late)
        newer["both"] = "new"
        newer.levels = ["a": ["best": 6]]
        newer.values["version"] = 2

        let merged = SaveSlot.merged(older, newer)
        #expect(merged["both"] == "new")
        #expect(merged["onlyOld"] == 1)
        #expect(merged.levels["a"] == ["best": 4, "note": "old"])
        #expect(merged.version == 2)
    }

    @Test func mergingIsIdempotent() {
        let a = slot(at: early, solves: ["a": 3], location: SlotLocation(tier: .climb))
        #expect(SaveSlot.merged(a, a) == a)
    }
}

struct SaveSlotDeletionTests {
    @Test func aDeletionWinsOverOlderPlay() {
        var played = SaveSlot(campaign: "test", date: early)
        played.recordSolve("a", moves: 3)
        let deleted = SaveSlot.deleted(at: late)
        #expect(deleted.isDeleted && !played.isDeleted)
        #expect(SaveSlot.merged(played, deleted) == deleted)
        #expect(SaveSlot.merged(deleted, played) == deleted)
    }

    @Test func aNewGameAfterTheDeletionWins() {
        let deleted = SaveSlot.deleted(at: early)
        let fresh = SaveSlot(campaign: "test", date: late)
        #expect(SaveSlot.merged(deleted, fresh) == fresh)
    }
}
