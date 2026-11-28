//
//  SettingsManager.swift
//  Copyright © 2026 Theseus.
//

import SwiftAsyncEx

/// Which hand holds the D-pad on iOS.
public enum Handedness: String, CaseIterable, Sendable {
    /// D-pad on the right, action buttons on the left.
    case right
    /// D-pad on the left (the default layout).
    case left
}

/// The player's settings. Per device, never synced
/// (`docs/design/game-structure.md#Settings`).
@MainActor
public protocol SettingsManager: AnyObject, Sendable {
    /// 0…1.
    var musicVolume: Property<Double> { get }
    /// 0…1.
    var effectsVolume: Property<Double> { get }
    var handedness: Property<Handedness> { get }

    func setMusicVolume(_ volume: Double)
    func setEffectsVolume(_ volume: Double)
    func setHandedness(_ handedness: Handedness)
}
