//
//  TitleScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import CampaignManager
import Foundation
import Inject
import LevelPlayUI
import Logging
import OverworldUI
import SaveSlots
import SettingsManager
import SwiftAsyncEx
import SwiftUIEx
import TitleUI
import UIKit

@MainActor
public final class TitleScreenImpl: HostingScreen<TitleScreenModel, TitleView>, TitleScreen {
    public convenience init(builder _: TitleScreenBuilder) {
        self.init(controllerModel: TitleScreenModel())
    }

    #if os(iOS)
    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }
    #endif
}

/// The title menu's logic: which slot Continue opens, the slot picker,
/// settings, and the Debug campaign switch.
@MainActor
public final class TitleScreenModel: HostingScreenModel {
    public weak var viewController: UIViewController?

    private let campaigns: CampaignManager
    private let settings: SettingsManager
    /// Opens a level; `nil` pushes the level screen (tests record it instead).
    private let onPlay: (@MainActor (String) -> Void)?
    private let slotsPresented = MutableProperty(false)

    public private(set) lazy var viewModel = TitleViewModel(
        title: Property(tracking: { [campaigns] in campaigns.campaign.value?.title ?? "No campaign" }),
        slots: campaigns.summaries,
        slotsPresented: Property(mirroring: slotsPresented),
        isCloudAvailable: campaigns.isCloudAvailable,
        campaignSlugs: campaigns.slugs,
        currentCampaign: Property(tracking: { [campaigns] in campaigns.campaign.value?.slug }),
        musicVolume: settings.musicVolume,
        effectsVolume: settings.effectsVolume,
        handedness: settings.handedness,
        continueTask: .weak(self) { `self`, _ in self.continueGame() },
        newGameTask: .weak(self) { `self`, _ in self.slotsPresented.value = true },
        dismissSlotsTask: .weak(self) { `self`, _ in self.slotsPresented.value = false },
        openSlotTask: .weak(self) { `self`, number in self.open(slot: number) },
        deleteSlotTask: .weak(self) { `self`, number in self.campaigns.delete(slot: number) },
        selectCampaignTask: .weak(self) { `self`, slug in self.campaigns.select(slug: slug) },
        musicVolumeTask: .weak(self) { `self`, volume in self.settings.setMusicVolume(volume) },
        effectsVolumeTask: .weak(self) { `self`, volume in self.settings.setEffectsVolume(volume) },
        handednessTask: .weak(self) { `self`, handedness in self.settings.setHandedness(handedness) },
    )

    public init(
        campaigns: CampaignManager = Inject(),
        settings: SettingsManager = Inject(),
        onPlay: (@MainActor (String) -> Void)? = nil,
    ) {
        self.campaigns = campaigns
        self.settings = settings
        self.onPlay = onPlay
    }

    /// Continue: the slot this device last played, else the picker.
    private func continueGame() {
        if let last = campaigns.lastSlot {
            open(slot: last)
        } else {
            slotsPresented.value = true
        }
    }

    /// A slot from the picker: a new game if it's empty, else its game.
    private func open(slot number: Int) {
        slotsPresented.value = false
        let location = campaigns.open(slot: number)
        let level = location.tier == .level ? campaigns.level(for: location) : nil
        if let onPlay {
            if let level = level ?? campaigns.level(for: location) {
                onPlay(level)
            }
            return
        }

        // The map screens above the title, then the level if the slot was
        // in one, so Back walks out through them.
        guard let viewController, let navigation = viewController.navigationController else {
            Log(.game, .error, "Slot \(number): no navigation")
            return
        }

        navigation.setViewControllers([viewController] + OverworldNavigation.screens(for: location, level: level), animated: true)
    }
}
