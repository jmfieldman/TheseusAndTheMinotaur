//
//  GameSceneDelegator.swift
//  Copyright © 2026 Theseus.
//

import AppEnvironment
import CampaignManager
import CampaignManagerImpl
import Foundation
import Inject
import LevelLibraryManager
import LevelLibraryManagerImpl
import LevelPlayUI
import LevelPlayUIImpl
import Logging
import OverworldUI
import OverworldUIImpl
import SaveSlots
import SaveStoreManager
import SaveStoreManagerImpl
import SettingsManager
import SettingsManagerImpl
import TitleUI
import TitleUIImpl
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

        let navigation = UINavigationController(rootViewController: TitleScreenBuilder().build())
        navigation.setNavigationBarHidden(true, animated: false)
        resumeIfRecent(in: navigation)

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = navigation
        window?.makeKeyAndVisible()
    }

    /// iOS: back within 48 hours of the last session, skip the title and go
    /// straight back to where the player was. tvOS always starts at the menu
    /// (`docs/design/game-structure.md#Launching`).
    private func resumeIfRecent(in navigation: UINavigationController) {
        #if DEBUG
        if openFromEnvironment(in: navigation) {
            return
        }
        #endif
        #if os(iOS)
        let campaigns: CampaignManager = Inject()
        guard campaigns.shouldResumeOnLaunch, let slot = campaigns.lastSlot else {
            return
        }

        let location = campaigns.open(slot: slot)
        let level = location.tier == .level ? campaigns.level(for: location) : nil
        navigation.setViewControllers(navigation.viewControllers + OverworldNavigation.screens(for: location, level: level), animated: false)
        #endif
    }

    #if DEBUG
    /// Debug: `THESEUS_OPEN=crete`, `biome:<id>` or `level:<id>` opens that
    /// screen in slot 1 (or the last slot) at launch, for screenshots and
    /// checks on devices without input (the tvOS Simulator).
    private func openFromEnvironment(in navigation: UINavigationController) -> Bool {
        guard let target = ProcessInfo.processInfo.environment["THESEUS_OPEN"] else {
            return false
        }

        let campaigns: CampaignManager = Inject()
        campaigns.open(slot: campaigns.lastSlot ?? 1)
        let parts = target.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.first == "solo", parts.count == 2 {
            // The level alone, without the map under it.
            navigation.pushViewController(LevelPlayScreenBuilder(levelID: parts[1]).build(), animated: false)
            return true
        }
        let location: SlotLocation
        switch parts.first {
        case "biome" where parts.count == 2:
            location = SlotLocation(tier: .biome, biome: parts[1])

        case "level" where parts.count == 2:
            let biome = campaigns.campaign.value?.biome(containing: parts[1])?.id
            location = SlotLocation(tier: .level, biome: biome, level: parts[1])

        default:
            location = SlotLocation(tier: .crete)
        }
        navigation.setViewControllers(navigation.viewControllers + OverworldNavigation.screens(for: location, level: location.level), animated: false)
        return true
    }
    #endif

    /// The app went to the background: remember when, for resuming.
    public func sceneDidEnterBackground(_: UIScene) {
        let campaigns = try? InjectionManager.resolve(CampaignManager.self)
        campaigns?.endSession()
    }

    /// The game's managers and screens.
    static func registerInjections() {
        InjectionManager.unsafeRegister(LevelLibraryManager.self) { LevelLibraryManagerImpl() }
        InjectionManager.unsafeRegister(SaveStoreManager.self) { SaveStoreManagerImpl() }
        InjectionManager.unsafeRegister(SettingsManager.self) { SettingsManagerImpl() }
        InjectionManager.unsafeRegister(CampaignManager.self) { CampaignManagerImpl() }
        BuilderManager.unsafeRegister(TitleScreenBuilder.self) { TitleScreenImpl(builder: $0 as! TitleScreenBuilder) }
        BuilderManager.unsafeRegister(CreteMapScreenBuilder.self) { CreteMapScreenImpl(builder: $0 as! CreteMapScreenBuilder) }
        BuilderManager.unsafeRegister(BiomeMapScreenBuilder.self) { BiomeMapScreenImpl(builder: $0 as! BiomeMapScreenBuilder) }
        BuilderManager.unsafeRegister(LevelPlayScreenBuilder.self) { LevelPlayScreenImpl(builder: $0 as! LevelPlayScreenBuilder) }
        BuilderManager.unsafeRegister(LevelPlayerBuilder.self) { LevelPlayScreenModel(levelID: ($0 as! LevelPlayerBuilder).levelID, canGoBack: true) }
    }

    /// Levels ship read-only inside the app bundle (the repo's `Levels/`
    /// folder, copied at build time).
    static func environment(bundle: Bundle = .main) -> AppEnvironment {
        let campaigns = bundle.url(forResource: "Campaigns", withExtension: nil)
        if let url = bundle.url(forResource: "Levels", withExtension: nil) {
            return AppEnvironment(levelsDirectory: url, campaignsDirectory: campaigns)
        }
        return AppEnvironment.live(bundle: bundle)
    }
}
