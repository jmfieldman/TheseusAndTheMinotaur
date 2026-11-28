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

/// The screen under a level that plays the next level itself (the biome
/// map pans across to it). Without one, the level screen loads the next
/// level in place.
@MainActor
public protocol LevelSequencer: AnyObject {
    /// The player won `level` and asked for `next`.
    func playNext(after level: String, next: String)
}
