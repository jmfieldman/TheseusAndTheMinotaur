//
//  OverworldScreens.swift
//  Copyright © 2026 Theseus.
//

import Inject
import LevelPlayUI
import QuartzCore
import SaveSlots
import UIKit

/// The climb: every level of the campaign on one vertically scrolling map,
/// the first at the bottom (`docs/design/the-climb.md`). Levels are played
/// in the climb's own scene.
public protocol ClimbScreen: UIViewController, MainActorBuildable {}

public struct ClimbScreenBuilder: Builder {
    public typealias BuildResult = ClimbScreen

    /// A level to play straight away (resuming into it).
    public let openLevel: String?

    public init(openLevel: String? = nil) {
        self.openLevel = openLevel
    }
}

/// Getting around the game's screens.
@MainActor
public enum OverworldNavigation {
    /// The screens above the title for a saved location: the climb, playing
    /// the level if the location is one.
    public static func screens(for location: SlotLocation, level: String?) -> [UIViewController] {
        [ClimbScreenBuilder(openLevel: location.tier == .level ? level : nil).build()]
    }

    /// Crossfades the next push or pop (title ↔ climb).
    public static func fade(_ navigation: UINavigationController?, duration: CFTimeInterval = 0.35) {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        navigation?.view.layer.add(transition, forKey: kCATransition)
    }
}
