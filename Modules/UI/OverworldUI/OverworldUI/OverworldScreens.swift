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

    public init(biomeID: String) {
        self.biomeID = biomeID
    }
}

/// Getting around the game's screens.
@MainActor
public enum OverworldNavigation {
    /// The screens above the title for a saved location: the Crete map,
    /// then the biome map, then the level, as far as the location goes.
    public static func screens(for location: SlotLocation, level: String?) -> [UIViewController] {
        var screens: [UIViewController] = [CreteMapScreenBuilder().build()]
        guard location.tier != .crete, let biome = location.biome else {
            return screens
        }

        screens.append(BiomeMapScreenBuilder(biomeID: biome).build())
        if location.tier == .level, let level {
            screens.append(LevelPlayScreenBuilder(levelID: level).build())
        }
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
