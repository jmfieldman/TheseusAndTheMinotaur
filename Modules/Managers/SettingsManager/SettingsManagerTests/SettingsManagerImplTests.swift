//
//  SettingsManagerImplTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import SettingsManager
import SettingsManagerImpl
import Testing

@MainActor
struct SettingsManagerImplTests {
    private let defaults = UserDefaults(suiteName: "settings-\(ProcessInfo.processInfo.globallyUniqueString)") ?? .standard

    @Test func defaultsAndPersistence() {
        let settings = SettingsManagerImpl(defaults: defaults)
        #expect(settings.musicVolume.value == 0.8)
        #expect(settings.effectsVolume.value == 1)
        #expect(settings.handedness.value == .left)

        settings.setMusicVolume(1.5)
        settings.setEffectsVolume(0.25)
        settings.setHandedness(.right)

        let reopened = SettingsManagerImpl(defaults: defaults)
        #expect(reopened.musicVolume.value == 1)
        #expect(reopened.effectsVolume.value == 0.25)
        #expect(reopened.handedness.value == .right)
    }
}
