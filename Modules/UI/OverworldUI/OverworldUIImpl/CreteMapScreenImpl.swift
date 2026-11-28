//
//  CreteMapScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import Campaign
import CampaignManager
import DesignSystem
import Foundation
import Inject
import Logging
import Observation
import OverworldUI
import SaveSlots
import SFSafeSymbols
import SwiftAsyncEx
import SwiftUI
import SwiftUIEx
import UIKit
import VoxelBoard

@MainActor
public final class CreteMapScreenImpl: HostingScreen<CreteMapScreenModel, CreteMapView>, CreteMapScreen {
    public convenience init(builder _: CreteMapScreenBuilder) {
        self.init(controllerModel: CreteMapScreenModel())
    }

    #if os(iOS)
    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }
    #endif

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
    /// Its podium on the Crete map, tiles.
    public var x: Int
    public var y: Int
    public var size: Int
}

/// The Crete map's logic: the voxel island (`CreteMapBuilder`) with a marker
/// over each biome's podium (`docs/design/game-structure.md`).
@MainActor
public final class CreteMapScreenModel: HostingScreenModel {
    public weak var viewController: UIViewController?

    private let campaigns: CampaignManager
    private let onOpen: (@MainActor (String) -> Void)?
    private let source = MutableProperty<MapSource?>(nil)

    public private(set) lazy var viewModel = CreteMapViewModel(
        title: campaigns.campaign.value?.title ?? "",
        source: Property(mirroring: source),
        cards: Property(tracking: { [campaigns] in Self.cards(campaigns) }),
        openTask: .weak(self) { `self`, id in self.open(id) },
        backTask: .weak(self) { `self`, _ in self.back() },
    )

    public init(campaigns: CampaignManager = Inject(), onOpen: (@MainActor (String) -> Void)? = nil) {
        self.campaigns = campaigns
        self.onOpen = onOpen
        loadMap()
    }

    /// The saved Crete map if it's current, else one built now (with a
    /// warning: run `theseus-level maps` to save it).
    private func loadMap() {
        guard let campaign = campaigns.campaign.value else {
            return
        }

        if let header = CampaignMaps.currentCreteHeader(campaign), let folder = campaign.creteFolder {
            source.value = MapSource(header: header, folder: folder)
            return
        }

        Log(.game, .error, "The Crete map is missing or stale; building it now. Run `bin/theseus-level maps Campaigns/\(campaign.slug)`.")
        let layout = campaign.creteLayout
        Task {
            let map = await Task.detached(priority: .userInitiated) { CreteMapBuilder().build(layout) }.value
            self.source.value = MapSource(map: map)
        }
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
                x: Int(biome.position.x.rounded()) - CreteMapBuilder.podium / 2,
                y: Int(biome.position.y.rounded()) - CreteMapBuilder.podium / 2,
                size: CreteMapBuilder.podium,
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
    public let source: Property<MapSource?>
    public let cards: Property<[CreteBiomeCard]>
    public let openTask: SerialTask<String, Void>
    public let backTask: SerialTask<Void, Void>

    public init(
        title: String = "",
        source: Property<MapSource?> = .constant(nil),
        cards: Property<[CreteBiomeCard]> = .constant([]),
        openTask: SerialTask<String, Void> = SerialTask { _ in },
        backTask: SerialTask<Void, Void> = SerialTask { _ in },
    ) {
        self.title = title
        self.source = source
        self.cards = cards
        self.openTask = openTask
        self.backTask = backTask
    }
}

/// Crete: earlier biomes at the top, later ones below.
public struct CreteMapView: HostedView {
    let viewModel: CreteMapViewModel
    private let headerHeight: Double = 120

    public init(viewModel: CreteMapViewModel) {
        self.viewModel = viewModel
    }

    /// The row to center on first: the furthest biome that's open.
    private var initialRow: Double {
        let cards = viewModel.cards.value
        let focus = cards.last(where: \.isOpen) ?? cards.first
        return focus.map { Double($0.y) + Double($0.size) / 2 } ?? 0
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if let source = viewModel.source.value {
                MapSceneView(source: source, topInset: headerHeight, initialRow: initialRow) { framing in
                    markers(framing)
                }
            } else {
                GameStyle.background.ignoresSafeArea()
                ProgressView("Building Crete…")
                    .tint(GameStyle.text)
                    .foregroundStyle(GameStyle.text)
                    .frame(maxHeight: .infinity)
            }
            HStack(spacing: 12) {
                #if os(iOS)
                Button {
                    viewModel.backTask.fire()
                } label: {
                    Image(systemSymbol: .chevronLeft)
                        .font(.system(.headline, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Title")
                #endif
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

    /// A tappable marker over each biome's podium, its name and wreaths
    /// above it.
    private func markers(_ framing: MapFraming) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(viewModel.cards.value) { card in
                let topLeft = framing.contentPoint(x: Double(card.x), z: Double(card.y))
                let bottomRight = framing.contentPoint(x: Double(card.x + card.size), z: Double(card.y + card.size))
                let width = bottomRight.x - topLeft.x, height = bottomRight.y - topLeft.y
                Button {
                    viewModel.openTask.fire(card.id)
                } label: {
                    ZStack(alignment: .top) {
                        Color.clear.contentShape(Rectangle())
                        BiomeMarker(card: card)
                            .fixedSize()
                            .offset(y: -56)
                    }
                    .frame(width: max(width, 90), height: max(height, 60))
                }
                .buttonStyle(.plain)
                .disabled(!card.isOpen)
                .accessibilityLabel(card.name)
                .position(x: topLeft.x + width / 2, y: topLeft.y + height / 2)
            }
        }
    }
}

/// A biome's label on Crete: name, progress or what's needed, wreaths.
struct BiomeMarker: View {
    let card: CreteBiomeCard
    /// tvOS: the remote's focus is on it (the map cursor).
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(spacing: 3) {
            Text(card.name)
                .font(.system(.subheadline, design: .serif, weight: .semibold))
            HStack(spacing: 6) {
                if card.isOpen {
                    Text("\(card.solved)/\(card.total)")
                        .font(.system(.caption, design: .rounded).monospacedDigit())
                } else {
                    Label("\(card.wreathsNeeded)", systemSymbol: .lockFill)
                        .font(.system(.caption, design: .rounded))
                }
                Image(systemSymbol: .laurelLeading)
                    .foregroundStyle(card.whiteWreath ? Color.white : Color.white.opacity(0.25))
                Image(systemSymbol: .laurelLeading)
                    .foregroundStyle(card.goldWreath ? GameStyle.accent : Color.white.opacity(0.25))
            }
            .foregroundStyle(GameStyle.secondaryText)
        }
        .foregroundStyle(GameStyle.text)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white, lineWidth: 3)
            }
        }
        .scaleEffect(isFocused ? 1.12 : 1)
        .animation(.easeOut(duration: 0.12), value: isFocused)
        .opacity(card.isOpen ? 1 : 0.75)
    }
}
