//
//  GameSceneDelegator.swift
//  Copyright © 2026 Theseus.
//

import AppEnvironment
import Foundation
import Inject
import LevelLibraryManager
import LevelLibraryManagerImpl
import LevelPlayUI
import LevelPlayUIImpl
import Logging
import SaveStoreManager
import SaveStoreManagerImpl
import UIKit

/// The game's real bootstrap, shared by every game platform. `SceneDelegate`
/// in the app target forwards here.
///
/// The game registers its own injections instead of calling the generated
/// `Injection` module, which also registers the editor's screens and the
/// generator: the game must never link editor code (decided 2026-11-27,
/// `docs/engineering/game-app.md`).
@MainActor
public final class GameSceneDelegator {
    var window: UIWindow?

    public init() {}

    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }

        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            return
        }

        #if DEBUG
        InjectionManager.detectResolutionCycles = true
        #endif
        let environment = Self.environment()
        InjectionManager.register(AppEnvironment.self) { environment }
        Self.registerInjections()
        Log(.game, .info, "Levels folder: \(environment.levelsDirectory.path)")

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = LevelPlayScreenBuilder().build()
        window?.makeKeyAndVisible()
    }

    /// The game's managers and screens.
    static func registerInjections() {
        InjectionManager.unsafeRegister(LevelLibraryManager.self) { LevelLibraryManagerImpl() }
        InjectionManager.unsafeRegister(SaveStoreManager.self) { SaveStoreManagerImpl() }
        BuilderManager.unsafeRegister(LevelPlayScreenBuilder.self) { LevelPlayScreenImpl(builder: $0 as! LevelPlayScreenBuilder) }
    }

    /// Levels ship read-only inside the app bundle (the repo's `Levels/`
    /// folder, copied at build time).
    static func environment(bundle: Bundle = .main) -> AppEnvironment {
        if let url = bundle.url(forResource: "Levels", withExtension: nil) {
            return AppEnvironment(levelsDirectory: url)
        }
        return AppEnvironment.live(bundle: bundle)
    }
}
