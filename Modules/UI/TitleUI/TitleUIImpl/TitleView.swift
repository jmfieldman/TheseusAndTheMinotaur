//
//  TitleView.swift
//  Copyright © 2026 Theseus.
//

import CampaignManager
import DesignSystem
import SettingsManager
import SFSafeSymbols
import SwiftUI
import SwiftUIEx

/// The title menu (`docs/design/game-structure.md#Title menu`). The Crete
/// map will sit behind it; for now a plain backdrop.
public struct TitleView: HostedView {
    let viewModel: TitleViewModel

    @State private var showsSettings = false
    @Namespace private var focusSpace

    /// The title's point size: bigger across the room on a TV.
    static var titleSize: CGFloat {
        #if os(tvOS)
        110
        #else
        52
        #endif
    }

    public init(viewModel: TitleViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            LinearGradient(colors: [GameStyle.background, .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Spacer()
                Text("Theseus")
                    .font(.system(size: Self.titleSize, weight: .semibold, design: .serif))
                    .foregroundStyle(GameStyle.text)
                Text("and the Minotaur")
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(GameStyle.secondaryText)
                Spacer()
                if !viewModel.isCloudAvailable {
                    Label("iCloud is off: progress stays on this device.", systemSymbol: .icloudSlash)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(GameStyle.secondaryText)
                }
                VStack(spacing: 12) {
                    GameButton("Continue", symbol: .playFill, prominent: true) { viewModel.continueTask.fire() }
                        #if os(tvOS)
                        .prefersDefaultFocus(in: focusSpace)
                        #endif
                    GameButton("New Game", symbol: .plus) { viewModel.newGameTask.fire() }
                    GameButton("Settings", symbol: .gearshape) { showsSettings = true }
                }
                .frame(maxWidth: 320)
                #if os(tvOS)
                .focusScope(focusSpace)
                #endif
                #if DEBUG
                debugCampaignMenu
                #endif
            }
            .padding(24)
        }
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: Binding(get: { viewModel.slotsPresented.value }, set: {
            if !$0 {
                viewModel.dismissSlotsTask.fire()
            }
        })) {
            SlotPicker(viewModel: viewModel)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showsSettings) {
            SettingsSheet(viewModel: viewModel)
                .presentationDetents([.medium])
        }
    }

    #if DEBUG
    private var debugCampaignMenu: some View {
        Menu {
            ForEach(viewModel.campaignSlugs, id: \.self) { slug in
                Button {
                    viewModel.selectCampaignTask.fire(slug)
                } label: {
                    if slug == viewModel.currentCampaign.value {
                        Label(slug, systemSymbol: .checkmark)
                    } else {
                        Text(slug)
                    }
                }
            }
        } label: {
            Text("Campaign: \(viewModel.currentCampaign.value ?? "none") (Debug)")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(GameStyle.secondaryText)
        }
        .padding(.top, 6)
    }
    #endif
}

/// The three save slots. An empty slot starts a new game; a used one
/// continues it, and can be deleted after a confirmation.
struct SlotPicker: View {
    let viewModel: TitleViewModel

    @State private var pendingDelete: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose a slot")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(GameStyle.text)
            Text(viewModel.title.value)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(GameStyle.secondaryText)
            ForEach(Array(viewModel.slots.value.enumerated()), id: \.offset) { index, summary in
                SlotCard(number: index + 1, summary: summary, open: { viewModel.openSlotTask.fire(index + 1) }, delete: { pendingDelete = index + 1 })
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GameStyle.background.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .confirmationDialog(
            "Delete slot \(pendingDelete ?? 0)?",
            isPresented: Binding(get: { pendingDelete != nil }, set: {
                if !$0 {
                    pendingDelete = nil
                }
            }),
            titleVisibility: .visible,
        ) {
            Button("Delete", role: .destructive) {
                if let number = pendingDelete {
                    viewModel.deleteSlotTask.fire(number)
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text("This erases the game in this slot on all your devices. It can't be undone.")
        }
    }
}

struct SlotCard: View {
    let number: Int
    let summary: SlotSummary?
    let open: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 14) {
                    Text("\(number)")
                        .font(.system(.title, design: .serif, weight: .semibold))
                        .foregroundStyle(GameStyle.accent)
                        .frame(width: 30)
                    if let summary {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(summary.biomeName ?? "Crete")
                                .font(.system(.headline, design: .serif))
                            Text("\(summary.solved)/\(summary.total) solved · \(summary.goldStars) gold · \(summary.wreaths) wreaths")
                                .font(.system(.caption, design: .rounded).monospacedDigit())
                                .foregroundStyle(GameStyle.secondaryText)
                            if let date = summary.lastPlayed {
                                Text(date, format: .relative(presentation: .named))
                                    .font(.system(.caption2, design: .rounded))
                                    .foregroundStyle(GameStyle.secondaryText)
                            }
                        }
                    } else {
                        Text("Empty: start a new game")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(GameStyle.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(GameStyle.text)
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            if summary != nil {
                Button(action: delete) {
                    Image(systemSymbol: .trash)
                        .foregroundStyle(GameStyle.secondaryText)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("Delete slot \(number)")
                .padding(.trailing, 8)
            }
        }
        .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct SettingsSheet: View {
    let viewModel: TitleViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Settings")
                .font(.system(.title2, design: .serif, weight: .semibold))
            VolumeControl(title: "Music", value: Binding(get: { viewModel.musicVolume.value }, set: { viewModel.musicVolumeTask.fire($0) }))
            VolumeControl(title: "Sound effects", value: Binding(get: { viewModel.effectsVolume.value }, set: { viewModel.effectsVolumeTask.fire($0) }))
            #if os(iOS)
            VStack(alignment: .leading, spacing: 6) {
                Text("D-pad")
                Picker("D-pad", selection: Binding(get: { viewModel.handedness.value }, set: { viewModel.handednessTask.fire($0) })) {
                    Text("Left").tag(Handedness.left)
                    Text("Right").tag(Handedness.right)
                }
                .pickerStyle(.segmented)
            }
            #endif
            Spacer(minLength: 0)
        }
        .font(.system(.body, design: .rounded))
        .foregroundStyle(GameStyle.text)
        .tint(GameStyle.accent)
        .padding(20)
        .background(GameStyle.background.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }
}

/// A volume setting: a slider on iPhone; on Apple TV (no sliders) − and +
/// buttons in steps of 10%.
struct VolumeControl: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        #if os(tvOS)
        HStack(spacing: 24) {
            Text(title)
            Spacer()
            Button("−") { value = max(0, ((value - 0.1) * 10).rounded() / 10) }
            Text("\(Int((value * 100).rounded()))%")
                .monospacedDigit()
                .frame(minWidth: 90)
            Button("+") { value = min(1, ((value + 0.1) * 10).rounded() / 10) }
        }
        #else
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            Slider(value: $value, in: 0 ... 1)
        }
        #endif
    }
}
