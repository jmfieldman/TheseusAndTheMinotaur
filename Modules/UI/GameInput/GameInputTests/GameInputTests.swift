//
//  GameInputTests.swift
//  Copyright © 2026 Theseus.
//

import CoreGraphics
import GameInput
import GameRules
import LevelModel
import Testing

struct InputBufferTests {
    @Test func idleActionsRunAtOnce() {
        var buffer = InputBuffer()
        #expect(buffer.submit(.move(.north)) == .perform(.move(.north)))
        #expect(buffer.pending == nil)
    }

    @Test func busyBuffersTheLastPress() {
        var buffer = InputBuffer()
        buffer.begin()
        #expect(buffer.submit(.move(.north)) == .buffered)
        #expect(buffer.submit(.wait) == .buffered)
        #expect(buffer.pending == .wait)
        #expect(buffer.finish() == .wait)
        #expect(buffer.pending == nil)
        #expect(buffer.isBusy == false)
        #expect(buffer.finish() == nil)
    }

    @Test func clearDropsEverything() {
        var buffer = InputBuffer()
        buffer.begin()
        _ = buffer.submit(.undo)
        buffer.clear()
        #expect(buffer.isBusy == false)
        #expect(buffer.pending == nil)
    }
}

struct GameActionTests {
    @Test func mapsToRuleActions() {
        #expect(GameAction.move(.east).ruleAction == .east)
        #expect(GameAction.wait.ruleAction == .wait)
        #expect(GameAction.undo.ruleAction == nil)
        #expect(GameAction.reset.ruleAction == nil)
    }
}

struct SwipeClassifierTests {
    @Test func classifiesClearSwipes() {
        #expect(SwipeClassifier.direction(of: CGSize(width: 0, height: -80)) == .north)
        #expect(SwipeClassifier.direction(of: CGSize(width: 0, height: 80)) == .south)
        #expect(SwipeClassifier.direction(of: CGSize(width: 80, height: 10)) == .east)
        #expect(SwipeClassifier.direction(of: CGSize(width: -80, height: -10)) == .west)
    }

    @Test func ignoresShortAndDiagonalSwipes() {
        #expect(SwipeClassifier.direction(of: CGSize(width: 10, height: 0)) == nil)
        #expect(SwipeClassifier.direction(of: CGSize(width: 60, height: 55)) == nil)
    }
}

@MainActor
struct HardwareInputTests {
    @Test func keysMapToActions() {
        #expect(HardwareInputMonitor.action(for: .upArrow) == .move(.north))
        #expect(HardwareInputMonitor.action(for: .keyA) == .move(.west))
        #expect(HardwareInputMonitor.action(for: .spacebar) == .wait)
        #expect(HardwareInputMonitor.action(for: .keyZ) == .undo)
        #expect(HardwareInputMonitor.action(for: .keyR) == .reset)
        #expect(HardwareInputMonitor.action(for: .keyQ) == nil)
    }

    @Test func padPositionsMapToDirections() {
        #expect(HardwareInputMonitor.direction(x: 0, y: 0.9) == .north)
        #expect(HardwareInputMonitor.direction(x: -0.8, y: 0.2) == .west)
        #expect(HardwareInputMonitor.direction(x: 0.2, y: 0.1) == nil)
    }
}
