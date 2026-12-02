//
//  LevelPlayScreen.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import Inject
import SwiftAsyncEx
import SwiftUI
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

/// A level's game logic and HUD without a view of its own, for a screen
/// that draws the level in its own scene (the biome map): it plays the
/// player's ``cue``s on the level and shows ``makeOverlay(onInsets:)`` over
/// it.
@MainActor
public protocol LevelPlayer: AnyObject, Sendable {
    /// The level being played.
    var levelID: String? { get }
    /// The choreography to play now.
    var cue: Property<BoardCue?> { get }
    /// Playback rate: above 1 while an input waits in the buffer.
    var playbackSpeed: Property<Double> { get }
    /// Back and Next level go here.
    var host: LevelHost? { get set }
    /// A cue (by token) finished playing.
    func cueFinished(_ token: Int)
    /// The HUD, controls and input, reporting the screen they cover.
    func makeOverlay(onInsets: @escaping (BoardInsets) -> Void) -> AnyView
}

public struct LevelPlayerBuilder: Builder {
    public typealias BuildResult = LevelPlayer

    public let levelID: String

    public init(levelID: String) {
        self.levelID = levelID
    }
}

/// Where a level being played reports leaving and moving on (the biome map,
/// which owns the camera). Without a host, the level screen pops itself and
/// loads the next level in place.
@MainActor
public protocol LevelHost: AnyObject, Sendable {
    /// The player left `level` (Back, Menu).
    func leaveLevel(_ level: String)
    /// The player won `level` and asked for `next`.
    func playNext(after level: String, next: String)
}
