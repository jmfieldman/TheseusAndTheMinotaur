//
//  LevelWorkspaceScreen.swift
//  Copyright © 2026 Theseus.
//

import Inject
import UIKit

/// The level editor's single window: the level library, the design board,
/// the play board and the generator.
public protocol LevelWorkspaceScreen: UIViewController, MainActorBuildable {}

public struct LevelWorkspaceScreenBuilder: Builder {
    public typealias BuildResult = LevelWorkspaceScreen

    public init() {}
}
