//
//  OverworldScreens.swift
//  Copyright © 2026 Theseus.
//

import Inject
import LevelPlayUI
import QuartzCore
import SaveSlots
import UIKit

/// The Crete map: every biome down a vertically scrolling map
/// (`docs/design/game-structure.md#Maps (decided 2026-11-28)`).
public protocol CreteMapScreen: UIViewController, MainActorBuildable {}

public struct CreteMapScreenBuilder: Builder {
    public typealias BuildResult = CreteMapScreen

    public init() {}
}

/// One biome's map: its levels down a vertically scrolling voxel map.
public protocol BiomeMapScreen: UIViewController, MainActorBuildable {}

public struct BiomeMapScreenBuilder: Builder {
    public typealias BuildResult = BiomeMapScreen

    public let biomeID: String
    /// A level to show straight away (resuming into it).
    public let openLevel: String?

    public init(biomeID: String, openLevel: String? = nil) {
        self.biomeID = biomeID
        self.openLevel = openLevel
    }
}

/// Getting around the game's screens.
@MainActor
public enum OverworldNavigation {
    /// The screens above the title for a saved location: the Crete map,
    /// then the biome map, with the level shown in it if the location is a
    /// level (the biome map hosts its levels).
    public static func screens(for location: SlotLocation, level: String?) -> [UIViewController] {
        var screens: [UIViewController] = [CreteMapScreenBuilder().build()]
        guard location.tier != .crete, let biome = location.biome else {
            return screens
        }

        screens.append(BiomeMapScreenBuilder(biomeID: biome, openLevel: location.tier == .level ? level : nil).build())
        return screens
    }

    /// Crossfades the next push or pop (Crete ↔ biome map).
    public static func fade(_ navigation: UINavigationController?, duration: CFTimeInterval = 0.35) {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        navigation?.view.layer.add(transition, forKey: kCATransition)
    }
}
