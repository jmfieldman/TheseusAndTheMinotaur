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
import LevelModel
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
        self.init(controllerModel: BiomeMapScreenModel(biomeID: builder.biomeID, openLevel: builder.openLevel))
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
/// playing a level in the map's own scene: the camera zooms down to it, the
/// level's game logic (a ``LevelPlayer``) drives the pieces and actors on
/// the map, and its HUD sits over the scene. Back zooms out again; Next
/// level pans to the next one.
@MainActor
public final class BiomeMapScreenModel: HostingScreenModel, LevelHost {
    public weak var viewController: UIViewController?

    private let campaigns: CampaignManager
    private let biomeID: String
    private let source = MutableProperty<MapSource?>(nil)
    private let onPlay: (@MainActor (String) -> Void)?
    private let command = MutableProperty<MapCommand?>(nil)
    /// The level being played, if any.
    private let player = MutableProperty<LevelPlayer?>(nil)
    /// Whether the camera has arrived at that level: until then its HUD is
    /// laid out but hidden (so the zoom aims at the real framing) and its
    /// intro waits.
    private let arrived = MutableProperty(false)
    /// What to do when each camera move ends, by token.
    private var afterCommand: [Int: @MainActor () -> Void] = [:]
    private var commandToken = 0
    /// A level to open as soon as the map is up (resuming into it).
    private var openLevel: String?

    public private(set) lazy var viewModel = BiomeMapViewModel(
        name: campaigns.campaign.value?.biome(biomeID)?.name ?? biomeID,
        source: Property(mirroring: source),
        badges: Property(tracking: { [campaigns, biomeID] in Self.badges(campaigns: campaigns, biomeID: biomeID) }),
        command: Property(mirroring: command),
        levels: Self.levels(campaigns: campaigns, biomeID: biomeID),
        player: Property(mirroring: player),
        arrived: Property(mirroring: arrived),
        openTask: .weak(self) { `self`, id in self.open(id) },
        backTask: .weak(self) { `self`, _ in self.back() },
        commandFinishedTask: .weak(self) { `self`, token in self.afterCommand.removeValue(forKey: token)?() },
    )

    public init(biomeID: String, openLevel: String? = nil, campaigns: CampaignManager = Inject(), onPlay: (@MainActor (String) -> Void)? = nil) {
        self.biomeID = biomeID
        self.openLevel = openLevel
        self.campaigns = campaigns
        self.onPlay = onPlay
        loadMap()
    }

    /// The map is on screen (pushed from Crete, or resumed): open the level
    /// being resumed, else save the map as the player's location.
    func appeared() {
        if let id = openLevel {
            openLevel = nil
            start(id)
            issue(.snap(id)) { [weak self] in
                self?.arrive()
            }
        } else if player.value == nil {
            campaigns.updateLocation(SlotLocation(tier: .biome, biome: biomeID))
        }
    }

    // MARK: Playing a level

    /// Starts a level's game logic before the camera gets there: its HUD
    /// lays out (hidden), so the camera's move aims at the real framing.
    private func start(_ id: String) {
        let level = LevelPlayerBuilder(levelID: id).build()
        level.host = self
        arrived.value = false
        player.value = level
    }

    /// The camera is at the level: show its HUD and play its intro.
    private func arrive() {
        withAnimation(.easeOut(duration: 0.25)) {
            arrived.value = true
        }
    }

    private func stop() {
        withAnimation(.easeIn(duration: 0.2)) {
            arrived.value = false
        }
        player.value = nil
    }

    /// Back from a level: the HUD fades and the map zooms out.
    public func leaveLevel(_ id: String) {
        stop()
        campaigns.updateLocation(SlotLocation(tier: .biome, biome: biomeID))
        issue(.zoomOut(id)) {}
    }

    /// After a win: pan at play zoom to `next`, then play it.
    public func playNext(after level: String, next: String) {
        stop()
        start(next)
        issue(.travel(from: level, to: next)) { [weak self] in
            self?.arrive()
        }
    }

    private func issue(_ kind: MapCommand.Kind, then action: @escaping @MainActor () -> Void) {
        commandToken += 1
        afterCommand[commandToken] = action
        command.value = MapCommand(token: commandToken, kind: kind)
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

    /// The biome's levels by id (for their moving pieces on the map).
    static func levels(campaigns: CampaignManager, biomeID: String) -> [String: Level] {
        let levels = campaigns.campaign.value?.biome(biomeID)?.levels ?? []
        return Dictionary(levels.map { ($0.id, $0.level) }) { first, _ in first }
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
        guard campaigns.progress.value?.isOpen(level: id) == true, player.value == nil else {
            return
        }

        if let onPlay {
            onPlay(id)
            return
        }

        // Zoom down to the level, then play it there.
        start(id)
        issue(.zoomIn(id)) { [weak self] in
            self?.arrive()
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
    /// The camera move to run.
    public let command: Property<MapCommand?>
    /// The biome's levels by id.
    public let levels: [String: Level]
    /// The level being played, if any.
    public let player: Property<LevelPlayer?>
    /// The camera has arrived at it (its HUD shows, its intro plays).
    public let arrived: Property<Bool>
    public let openTask: SerialTask<String, Void>
    public let backTask: SerialTask<Void, Void>
    public let commandFinishedTask: SerialTask<Int, Void>

    public init(
        name: String = "",
        source: Property<MapSource?> = .constant(nil),
        badges: Property<[MapLevelBadge]> = .constant([]),
        command: Property<MapCommand?> = .constant(nil),
        levels: [String: Level] = [:],
        player: Property<LevelPlayer?> = .constant(nil),
        arrived: Property<Bool> = .constant(false),
        openTask: SerialTask<String, Void> = SerialTask { _ in },
        backTask: SerialTask<Void, Void> = SerialTask { _ in },
        commandFinishedTask: SerialTask<Int, Void> = SerialTask { _ in },
    ) {
        self.name = name
        self.source = source
        self.badges = badges
        self.command = command
        self.levels = levels
        self.player = player
        self.arrived = arrived
        self.openTask = openTask
        self.backTask = backTask
        self.commandFinishedTask = commandFinishedTask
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
    /// What the level HUD and controls cover, points, and the screen height.
    @State private var levelInsets = BoardInsets()
    @State private var screenHeight: Double = 1

    public init(viewModel: BiomeMapViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if let source = viewModel.source.value {
                MapSceneView(
                    source: source,
                    topInset: headerHeight,
                    initialRow: viewModel.initialRow,
                    command: viewModel.command.value,
                    levels: viewModel.levels,
                    play: play,
                    onCommandFinished: { viewModel.commandFinishedTask.fire($0) },
                    onCueFinished: { viewModel.player.value?.cueFinished($0) },
                ) { framing in
                    markers(framing)
                }
                .onGeometryChange(for: Double.self) { $0.size.height } action: { screenHeight = max($0, 1) }
            } else {
                GameStyle.background.ignoresSafeArea()
                ProgressView("Building the map…")
                    .tint(GameStyle.text)
                    .foregroundStyle(GameStyle.text)
                    .frame(maxHeight: .infinity)
            }
            if let player = viewModel.player.value {
                // Laid out from the start (its size aims the camera), shown
                // once the camera arrives.
                player.makeOverlay { levelInsets = $0 }
                    .id(ObjectIdentifier(player))
                    .opacity(viewModel.arrived.value ? 1 : 0)
                    .allowsHitTesting(viewModel.arrived.value)
            }
            if !viewModel.arrived.value {
                header
                    .opacity(viewModel.player.value == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: viewModel.player.value == nil)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// The level being played, for the scene: its cue and speed, and the
    /// share of the screen its HUD and controls cover.
    private var play: MapPlay? {
        guard let player = viewModel.player.value, let id = player.levelID else {
            return nil
        }

        return MapPlay(
            levelID: id,
            cue: viewModel.arrived.value ? player.cue.value : nil,
            speed: player.playbackSpeed.value,
            top: Double(levelInsets.top) / screenHeight,
            bottom: Double(levelInsets.bottom) / screenHeight,
        )
    }

    private var header: some View {
        let badges = viewModel.badges.value
        let solved = badges.count { $0.state == .solved || $0.state == .gold }
        let gold = badges.count { $0.state == .gold }
        return HStack(spacing: 12) {
            #if os(iOS)
            Button {
                viewModel.backTask.fire()
            } label: {
                Image(systemSymbol: .chevronLeft)
                    .font(.system(.headline, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Crete")
            #endif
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

    @Namespace private var focusSpace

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
                #if os(tvOS)
                .prefersDefaultFocus(badge.isNext, in: focusSpace)
                #endif
                .position(x: topLeft.x + size.width / 2, y: topLeft.y + size.height / 2)
            }
        }
        #if os(tvOS)
        .focusScope(focusSpace)
        #endif
    }
}

/// What sits over a level on the map.
struct MarkerOverlay: View {
    let badge: MapLevelBadge
    /// tvOS: the remote's focus is on it (the map cursor).
    @Environment(\.isFocused) private var isFocused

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
                    if badge.isNext || isFocused {
                        Capsule().stroke(isFocused ? Color.white : GameStyle.accent, lineWidth: isFocused ? 3 : 2)
                    }
                }
                .scaleEffect(isFocused ? 1.15 : 1)
                .animation(.easeOut(duration: 0.12), value: isFocused)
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
