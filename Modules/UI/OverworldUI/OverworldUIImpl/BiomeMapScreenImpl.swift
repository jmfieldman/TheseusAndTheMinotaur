//
//  BiomeMapScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import Campaign
import CampaignManager
import DesignSystem
import Foundation
import Inject
import LevelPlayUI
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
public final class BiomeMapScreenImpl: HostingScreen<BiomeMapScreenModel, BiomeMapView>, BiomeMapScreen {
    public convenience init(builder: BiomeMapScreenBuilder) {
        self.init(controllerModel: BiomeMapScreenModel(biomeID: builder.biomeID))
    }

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        controllerModel.appeared()
    }
}

/// How a level shows on its map.
public enum MapLevelState: Equatable, Sendable {
    case locked
    case open
    case solved
    case gold
}

/// A level's marker on the map: where it is (tiles) and how it stands.
public struct MapLevelBadge: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var state: MapLevelState
    /// The level to play next.
    public var isNext: Bool
}

/// The biome map's logic: which map to show, each level's state, and
/// opening a level.
@MainActor
public final class BiomeMapScreenModel: HostingScreenModel {
    public weak var viewController: UIViewController?

    private let campaigns: CampaignManager
    private let biomeID: String
    private let source = MutableProperty<MapSource?>(nil)
    private let onPlay: (@MainActor (String) -> Void)?

    public private(set) lazy var viewModel = BiomeMapViewModel(
        name: campaigns.campaign.value?.biome(biomeID)?.name ?? biomeID,
        source: Property(mirroring: source),
        badges: Property(tracking: { [campaigns, biomeID] in Self.badges(campaigns: campaigns, biomeID: biomeID) }),
        openTask: .weak(self) { `self`, id in self.open(id) },
        backTask: .weak(self) { `self`, _ in self.back() },
    )

    public init(biomeID: String, campaigns: CampaignManager = Inject(), onPlay: (@MainActor (String) -> Void)? = nil) {
        self.biomeID = biomeID
        self.campaigns = campaigns
        self.onPlay = onPlay
        loadMap()
    }

    func appeared() {
        campaigns.updateLocation(SlotLocation(tier: .biome, biome: biomeID))
    }

    /// The saved map if it's current, else one built now (and a warning: run
    /// `theseus-level maps` to save it).
    private func loadMap() {
        guard let campaign = campaigns.campaign.value, let biome = campaign.biome(biomeID) else {
            return
        }

        if let header = CampaignMaps.currentHeader(campaign, biome: biome), let folder = campaign.folder(of: biome) {
            source.value = MapSource(header: header, folder: VoxelMapFile.folder(in: folder))
            return
        }

        Log(.game, .error, "Map for \(biomeID) is missing or stale; building it now. Run `bin/theseus-level maps Campaigns/\(campaign.slug)`.")
        let layout = biome.mapLayout
        let voxelBiome = biome.voxelBiome
        Task {
            let map = await Task.detached(priority: .userInitiated) { MapBoardBuilder().build(layout, biome: voxelBiome) }.value
            self.source.value = MapSource(map: map)
        }
    }

    static func badges(campaigns: CampaignManager, biomeID: String) -> [MapLevelBadge] {
        guard let biome = campaigns.campaign.value?.biome(biomeID) else {
            return []
        }

        let progress = campaigns.progress.value
        var nextFound = false
        return biome.levels.map { level in
            let open = progress?.isOpen(level: level.id) ?? false
            let stars = progress?.stars(level.id) ?? .unearned
            let state: MapLevelState = !open ? .locked : stars == .gold ? .gold : stars == .white ? .solved : .open
            let isNext = !nextFound && state == .open
            nextFound = nextFound || isNext
            return MapLevelBadge(
                id: level.id,
                name: level.level.name.isEmpty ? level.id : level.level.name,
                x: Int(level.position.x.rounded()),
                y: Int(level.position.y.rounded()),
                width: level.level.width,
                height: level.level.height,
                state: state,
                isNext: isNext,
            )
        }
    }

    private func open(_ id: String) {
        guard campaigns.progress.value?.isOpen(level: id) == true else {
            return
        }

        if let onPlay {
            onPlay(id)
        } else {
            viewController?.navigationController?.pushViewController(LevelPlayScreenBuilder(levelID: id).build(), animated: true)
        }
    }

    private func back() {
        let navigation = viewController?.navigationController
        OverworldNavigation.fade(navigation)
        navigation?.popViewController(animated: false)
    }
}

@Observable @MainActor
public final class BiomeMapViewModel {
    public let name: String
    public let source: Property<MapSource?>
    public let badges: Property<[MapLevelBadge]>
    public let openTask: SerialTask<String, Void>
    public let backTask: SerialTask<Void, Void>

    public init(
        name: String = "",
        source: Property<MapSource?> = .constant(nil),
        badges: Property<[MapLevelBadge]> = .constant([]),
        openTask: SerialTask<String, Void> = SerialTask { _ in },
        backTask: SerialTask<Void, Void> = SerialTask { _ in },
    ) {
        self.name = name
        self.source = source
        self.badges = badges
        self.openTask = openTask
        self.backTask = backTask
    }

    /// The row to center on first: the next level to play.
    var initialRow: Double {
        let badges = badges.value
        let focus = badges.first(where: \.isNext) ?? badges.last { $0.state != .locked } ?? badges.first
        return focus.map { Double($0.y) + Double($0.height) / 2 } ?? 0
    }
}

/// The biome map: the voxel map scrolling under a header, with a marker
/// over each level (stars, a lock, or a glow on the next one).
public struct BiomeMapView: HostedView {
    let viewModel: BiomeMapViewModel
    private let headerHeight: Double = 120

    public init(viewModel: BiomeMapViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if let source = viewModel.source.value {
                MapSceneView(source: source, topInset: headerHeight, initialRow: viewModel.initialRow) { framing in
                    markers(framing)
                }
            } else {
                GameStyle.background.ignoresSafeArea()
                ProgressView("Building the map…")
                    .tint(GameStyle.text)
                    .foregroundStyle(GameStyle.text)
                    .frame(maxHeight: .infinity)
            }
            header
        }
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        let badges = viewModel.badges.value
        let solved = badges.count { $0.state == .solved || $0.state == .gold }
        let gold = badges.count { $0.state == .gold }
        return HStack(spacing: 12) {
            Button {
                viewModel.backTask.fire()
            } label: {
                Image(systemSymbol: .chevronLeft)
                    .font(.system(.headline, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Crete")
            Text(viewModel.name)
                .font(.system(.title3, design: .serif, weight: .semibold))
            Spacer()
            Label("\(solved)/\(badges.count)", systemSymbol: .starFill)
                .font(.system(.subheadline, design: .rounded).monospacedDigit())
            if gold > 0 {
                Label("\(gold)", systemSymbol: .starFill)
                    .font(.system(.subheadline, design: .rounded).monospacedDigit())
                    .foregroundStyle(GameStyle.accent)
            }
        }
        .foregroundStyle(GameStyle.text)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func markers(_ framing: MapFraming) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(viewModel.badges.value) { badge in
                let topLeft = framing.contentPoint(x: Double(badge.x), z: Double(badge.y))
                let bottomRight = framing.contentPoint(x: Double(badge.x + badge.width), z: Double(badge.y + badge.height))
                let size = CGSize(width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
                Button {
                    viewModel.openTask.fire(badge.id)
                } label: {
                    MarkerOverlay(badge: badge)
                        .frame(width: size.width, height: size.height)
                }
                .buttonStyle(.plain)
                .disabled(badge.state == .locked)
                .accessibilityLabel(badge.name)
                .position(x: topLeft.x + size.width / 2, y: topLeft.y + size.height / 2)
            }
        }
    }
}

/// What sits over a level on the map.
struct MarkerOverlay: View {
    let badge: MapLevelBadge

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 6)
                .fill(badge.state == .locked ? Color.black.opacity(0.5) : Color.clear)
                .contentShape(Rectangle())
            label
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(GameStyle.tint, in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    if badge.isNext {
                        Capsule().stroke(GameStyle.accent, lineWidth: 2)
                    }
                }
                .offset(y: -30)
        }
    }

    @ViewBuilder private var label: some View {
        switch badge.state {
        case .locked:
            Image(systemSymbol: .lockFill)
                .foregroundStyle(GameStyle.secondaryText)

        case .open:
            Text(badge.name)
                .foregroundStyle(GameStyle.text)

        case .solved:
            Label(badge.name, systemSymbol: .starFill)
                .foregroundStyle(GameStyle.text)

        case .gold:
            Label(badge.name, systemSymbol: .starFill)
                .foregroundStyle(GameStyle.accent)
        }
    }
}
