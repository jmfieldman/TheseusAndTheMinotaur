//
//  LevelPlayScreen.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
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

/// The screen a level screen is embedded in (the biome map), which owns the
/// transitions: it fades the level in once its board is drawn, and handles
/// leaving and moving on. Without a host, the level screen pops itself and
/// loads the next level in place.
@MainActor
public protocol LevelHost: AnyObject {
    /// The level's board is drawn: safe to show.
    func levelIsReady(_ level: String)
    /// Where the level's camera looks once laid out: aim the map there.
    func levelFraming(_ level: String, _ framing: BoardFraming)
    /// The player left `level` (Back, Menu).
    func leaveLevel(_ level: String)
    /// The player won `level` and asked for `next`.
    func playNext(after level: String, next: String)
}
