//
//  SettingsManagerImpl.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import SettingsManager
import SwiftAsyncEx

/// Settings in `UserDefaults`.
@MainActor
public final class SettingsManagerImpl: SettingsManager {
    private enum Key {
        static let music = "settings.musicVolume"
        static let effects = "settings.effectsVolume"
        static let handedness = "settings.handedness"
    }

    private let defaults: UserDefaults
    private let mutableMusic: MutableProperty<Double>
    private let mutableEffects: MutableProperty<Double>
    private let mutableHandedness: MutableProperty<Handedness>

    public private(set) lazy var musicVolume = Property(mirroring: mutableMusic)
    public private(set) lazy var effectsVolume = Property(mirroring: mutableEffects)
    public private(set) lazy var handedness = Property(mirroring: mutableHandedness)

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.mutableMusic = MutableProperty((defaults.object(forKey: Key.music) as? Double) ?? 0.8)
        self.mutableEffects = MutableProperty((defaults.object(forKey: Key.effects) as? Double) ?? 1)
        self.mutableHandedness = MutableProperty(defaults.string(forKey: Key.handedness).flatMap(Handedness.init(rawValue:)) ?? .left)
    }

    public func setMusicVolume(_ volume: Double) {
        let volume = min(max(volume, 0), 1)
        defaults.set(volume, forKey: Key.music)
        mutableMusic.value = volume
    }

    public func setEffectsVolume(_ volume: Double) {
        let volume = min(max(volume, 0), 1)
        defaults.set(volume, forKey: Key.effects)
        mutableEffects.value = volume
    }

    public func setHandedness(_ handedness: Handedness) {
        defaults.set(handedness.rawValue, forKey: Key.handedness)
        mutableHandedness.value = handedness
    }
}
