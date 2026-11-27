//
//  LevelPlayScreen.swift
//  Copyright © 2026 Theseus.
//

import Inject
import UIKit

/// The game's level screen: one level on the orthographic board, with the
/// move counter, controls, and the win and death overlays.
public protocol LevelPlayScreen: UIViewController, MainActorBuildable {}

public struct LevelPlayScreenBuilder: Builder {
    public typealias BuildResult = LevelPlayScreen

    /// The level to play; `nil` plays the first level in the library.
    public let levelID: String?

    public init(levelID: String? = nil) {
        self.levelID = levelID
    }
}
