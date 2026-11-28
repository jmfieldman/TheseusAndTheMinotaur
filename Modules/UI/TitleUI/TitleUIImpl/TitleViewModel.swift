//
//  TitleViewModel.swift
//  Copyright © 2026 Theseus.
//

import CampaignManager
import Observation
import SettingsManager
import SwiftAsyncEx

/// What the title view reads, and what it can ask for.
@Observable @MainActor
public final class TitleViewModel {
    public let title: Property<String>
    /// The three slots, `nil` for empty ones.
    public let slots: Property<[SlotSummary?]>
    public let slotsPresented: Property<Bool>
    /// When false, the menu warns that saves stay on this device.
    public let isCloudAvailable: Bool
    /// Debug: the campaigns to switch between.
    public let campaignSlugs: [String]
    public let currentCampaign: Property<String?>

    public let musicVolume: Property<Double>
    public let effectsVolume: Property<Double>
    public let handedness: Property<Handedness>

    public let continueTask: SerialTask<Void, Void>
    public let newGameTask: SerialTask<Void, Void>
    public let dismissSlotsTask: SerialTask<Void, Void>
    public let openSlotTask: SerialTask<Int, Void>
    public let deleteSlotTask: SerialTask<Int, Void>
    public let selectCampaignTask: SerialTask<String, Void>
    public let musicVolumeTask: SerialTask<Double, Void>
    public let effectsVolumeTask: SerialTask<Double, Void>
    public let handednessTask: SerialTask<Handedness, Void>

    public init(
        title: Property<String> = .constant("Theseus"),
        slots: Property<[SlotSummary?]> = .constant([nil, nil, nil]),
        slotsPresented: Property<Bool> = .constant(false),
        isCloudAvailable: Bool = true,
        campaignSlugs: [String] = [],
        currentCampaign: Property<String?> = .constant(nil),
        musicVolume: Property<Double> = .constant(0.8),
        effectsVolume: Property<Double> = .constant(1),
        handedness: Property<Handedness> = .constant(.left),
        continueTask: SerialTask<Void, Void> = SerialTask { _ in },
        newGameTask: SerialTask<Void, Void> = SerialTask { _ in },
        dismissSlotsTask: SerialTask<Void, Void> = SerialTask { _ in },
        openSlotTask: SerialTask<Int, Void> = SerialTask { _ in },
        deleteSlotTask: SerialTask<Int, Void> = SerialTask { _ in },
        selectCampaignTask: SerialTask<String, Void> = SerialTask { _ in },
        musicVolumeTask: SerialTask<Double, Void> = SerialTask { _ in },
        effectsVolumeTask: SerialTask<Double, Void> = SerialTask { _ in },
        handednessTask: SerialTask<Handedness, Void> = SerialTask { _ in },
    ) {
        self.title = title
        self.slots = slots
        self.slotsPresented = slotsPresented
        self.isCloudAvailable = isCloudAvailable
        self.campaignSlugs = campaignSlugs
        self.currentCampaign = currentCampaign
        self.musicVolume = musicVolume
        self.effectsVolume = effectsVolume
        self.handedness = handedness
        self.continueTask = continueTask
        self.newGameTask = newGameTask
        self.dismissSlotsTask = dismissSlotsTask
        self.openSlotTask = openSlotTask
        self.deleteSlotTask = deleteSlotTask
        self.selectCampaignTask = selectCampaignTask
        self.musicVolumeTask = musicVolumeTask
        self.effectsVolumeTask = effectsVolumeTask
        self.handednessTask = handednessTask
    }
}
