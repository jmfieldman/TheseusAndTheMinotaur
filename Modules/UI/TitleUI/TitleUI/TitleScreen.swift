//
//  TitleScreen.swift
//  Copyright © 2026 Theseus.
//

import Inject
import UIKit

/// The game's top-level menu: Continue, New Game (the slot picker) and
/// Settings, plus a campaign picker in Debug builds
/// (`docs/design/game-structure.md#Title menu`).
public protocol TitleScreen: UIViewController, MainActorBuildable {}

public struct TitleScreenBuilder: Builder {
    public typealias BuildResult = TitleScreen

    public init() {}
}
