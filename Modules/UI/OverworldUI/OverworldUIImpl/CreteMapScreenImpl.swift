//
//  CreteMapScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import Campaign
import CampaignManager
import DesignSystem
import Foundation
import Inject
import Observation
import OverworldUI
import SaveSlots
import SFSafeSymbols
import SwiftAsyncEx
import SwiftUI
import SwiftUIEx
import UIKit

@MainActor
public final class CreteMapScreenImpl: HostingScreen<CreteMapScreenModel, CreteMapView>, CreteMapScreen {
    public convenience init(builder _: CreteMapScreenBuilder) {
        self.init(controllerModel: CreteMapScreenModel())
    }

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        controllerModel.appeared()
    }
}

/// A biome on the Crete map.
public struct CreteBiomeCard: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var isOpen: Bool
    public var solved: Int
    public var total: Int
    public var whiteWreath: Bool
    public var goldWreath: Bool
    /// Wreaths still needed to open it.
    public var wreathsNeeded: Int
    /// Sky and ground colors (display RGB) for the card.
    public var sky: Int
    public var ground: Int
}

/// The Crete map's logic. For now the biomes are cards down a scrolling
/// column; the voxel island comes later (`docs/design/game-structure.md`).
@MainActor
public final class CreteMapScreenModel: HostingScreenModel {
    public weak var viewController: UIViewController?

    private let campaigns: CampaignManager
    private let onOpen: (@MainActor (String) -> Void)?

    public private(set) lazy var viewModel = CreteMapViewModel(
        title: campaigns.campaign.value?.title ?? "",
        cards: Property(tracking: { [campaigns] in Self.cards(campaigns) }),
        openTask: .weak(self) { `self`, id in self.open(id) },
        backTask: .weak(self) { `self`, _ in self.back() },
    )

    public init(campaigns: CampaignManager = Inject(), onOpen: (@MainActor (String) -> Void)? = nil) {
        self.campaigns = campaigns
        self.onOpen = onOpen
    }

    func appeared() {
        campaigns.updateLocation(SlotLocation(tier: .crete))
    }

    static func cards(_ campaigns: CampaignManager) -> [CreteBiomeCard] {
        guard let campaign = campaigns.campaign.value else {
            return []
        }

        let progress = campaigns.progress.value
        return campaign.biomes.map { biome in
            let wreaths = progress?.wreaths(of: biome) ?? BiomeWreaths(white: false, gold: false)
            let have = progress?.wreathCount ?? 0
            let atmosphere = biome.voxelBiome.atmosphere
            return CreteBiomeCard(
                id: biome.id,
                name: biome.name,
                isOpen: progress?.isOpen(biome: biome.id) ?? (biome.id == campaign.start),
                solved: progress?.solvedCount(in: biome) ?? 0,
                total: biome.levels.count,
                whiteWreath: wreaths.white,
                goldWreath: wreaths.gold,
                wreathsNeeded: max(0, biome.requires.wreaths - have),
                sky: atmosphere.background,
                ground: atmosphere.groundColor,
            )
        }
    }

    private func open(_ id: String) {
        guard campaigns.progress.value?.isOpen(biome: id) == true else {
            return
        }

        if let onOpen {
            onOpen(id)
            return
        }

        let navigation = viewController?.navigationController
        OverworldNavigation.fade(navigation)
        navigation?.pushViewController(BiomeMapScreenBuilder(biomeID: id).build(), animated: false)
    }

    private func back() {
        let navigation = viewController?.navigationController
        OverworldNavigation.fade(navigation)
        navigation?.popViewController(animated: false)
    }
}

@Observable @MainActor
public final class CreteMapViewModel {
    public let title: String
    public let cards: Property<[CreteBiomeCard]>
    public let openTask: SerialTask<String, Void>
    public let backTask: SerialTask<Void, Void>

    public init(
        title: String = "",
        cards: Property<[CreteBiomeCard]> = .constant([]),
        openTask: SerialTask<String, Void> = SerialTask { _ in },
        backTask: SerialTask<Void, Void> = SerialTask { _ in },
    ) {
        self.title = title
        self.cards = cards
        self.openTask = openTask
        self.backTask = backTask
    }
}

/// Crete: earlier biomes at the top, later ones below.
public struct CreteMapView: HostedView {
    let viewModel: CreteMapViewModel

    public init(viewModel: CreteMapViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.32, blue: 0.42), Color(red: 0.05, green: 0.12, blue: 0.2)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    Color.clear.frame(height: 70)
                    ForEach(viewModel.cards.value) { card in
                        Button {
                            viewModel.openTask.fire(card.id)
                        } label: {
                            BiomeCardView(card: card)
                        }
                        .buttonStyle(PressScaleStyle())
                        .disabled(!card.isOpen)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 12) {
                Button {
                    viewModel.backTask.fire()
                } label: {
                    Image(systemSymbol: .chevronLeft)
                        .font(.system(.headline, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Title")
                Text("Crete")
                    .font(.system(.title3, design: .serif, weight: .semibold))
                Spacer()
                Text(viewModel.title)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(GameStyle.secondaryText)
            }
            .foregroundStyle(GameStyle.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
        }
        .environment(\.colorScheme, .dark)
    }
}

struct BiomeCardView: View {
    let card: CreteBiomeCard

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(card.name)
                    .font(.system(.title3, design: .serif, weight: .semibold))
                if card.isOpen {
                    Text("\(card.solved)/\(card.total) solved")
                        .font(.system(.subheadline, design: .rounded).monospacedDigit())
                        .foregroundStyle(GameStyle.secondaryText)
                } else {
                    Label(card.wreathsNeeded == 1 ? "1 more wreath" : "\(card.wreathsNeeded) more wreaths", systemSymbol: .lockFill)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(GameStyle.secondaryText)
                }
            }
            Spacer()
            HStack(spacing: 6) {
                wreath(earned: card.whiteWreath, color: .white)
                wreath(earned: card.goldWreath, color: GameStyle.accent)
            }
        }
        .foregroundStyle(GameStyle.text)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 110)
        .background {
            LinearGradient(colors: [Color(uiColor: UIColor(hex: card.sky)), Color(uiColor: UIColor(hex: card.ground))], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Color.black.opacity(card.isOpen ? 0.25 : 0.6))
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.12)))
    }

    private func wreath(earned: Bool, color: Color) -> some View {
        Image(systemSymbol: .laurelLeading)
            .font(.title2)
            .foregroundStyle(earned ? color : Color.white.opacity(0.2))
    }
}

private extension UIColor {
    convenience init(hex: Int) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
