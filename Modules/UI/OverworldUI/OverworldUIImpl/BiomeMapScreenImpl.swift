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
public final class BiomeMapScreenImpl: HostingScreen<BiomeMapScreenModel, BiomeMapView>, BiomeMapScreen, LevelHost {
    public convenience init(builder: BiomeMapScreenBuilder) {
        self.init(controllerModel: BiomeMapScreenModel(biomeID: builder.biomeID, openLevel: builder.openLevel))
    }

    /// The level shown over the map, if any.
    private var level: UIViewController?

    #if os(iOS)
    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }
    #endif

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        controllerModel.appeared()
    }

    // MARK: LevelHost

    public func levelIsReady(_ level: String) {
        controllerModel.levelIsReady(level)
    }

    public func levelFraming(_ level: String, _ framing: BoardFraming) {
        controllerModel.levelFraming(level, framing)
    }

    public func leaveLevel(_ level: String) {
        controllerModel.leaveLevel(level)
    }

    public func playNext(after level: String, next: String) {
        controllerModel.playNext(after: level, next: next)
    }

    // MARK: Showing a level over the map

    /// Barely visible: RealityKit only draws a view the compositor shows, so
    /// a level loading under the map must not be fully transparent, or its
    /// meshes upload only once it fades in (and it fades in blank).
    static let loadingAlpha: CGFloat = 0.02

    /// Adds a level screen over the map, all but invisible until
    /// ``revealLevel()``: it loads, meshes and draws while the map's camera
    /// moves. It takes taps from the start (Back cancels).
    func embedLevel(_ screen: UIViewController) {
        level.map(remove)
        addChild(screen)
        screen.view.frame = view.bounds
        screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        screen.view.alpha = Self.loadingAlpha
        view.addSubview(screen.view)
        screen.didMove(toParent: self)
        level = screen
    }

    /// Crossfades the level in over the map (both live, so no snapshot);
    /// `covered` runs once the level fully covers the map.
    func revealLevel(duration: TimeInterval = 0.15, covered: @escaping () -> Void = {}) {
        guard let level else {
            return
        }

        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            level.view.alpha = 1
        } completion: { _ in
            self.setNeedsFocusUpdate()
            self.updateFocusIfNeeded()
            if self.level === level {
                covered()
            }
        }
    }

    /// Fades the level out (the map moves underneath) and removes it.
    func dismissLevel(duration: TimeInterval = 0.3) {
        guard let level else {
            return
        }

        self.level = nil
        level.view.isUserInteractionEnabled = false
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            level.view.alpha = 0
        } completion: { _ in
            self.remove(level)
            self.setNeedsFocusUpdate()
            self.updateFocusIfNeeded()
        }
    }

    private func remove(_ screen: UIViewController) {
        screen.willMove(toParent: nil)
        screen.view.removeFromSuperview()
        screen.removeFromParent()
    }

    override public var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let level, level.view.alpha > 0 {
            return [level]
        }
        return super.preferredFocusEnvironments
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
    private let command = MutableProperty<MapCommand?>(nil)
    /// A level fully covers the map, which stops drawing meanwhile.
    private let covered = MutableProperty(false)
    /// The level screens' own camera framings, by level.
    private let framings = MutableProperty<[String: BoardFraming]>([:])
    /// What to do when each camera move ends, by token.
    private var afterCommand: [Int: @MainActor () -> Void] = [:]
    private var commandToken = 0
    /// The level shown (or being brought in) over the map.
    private var playing: (id: String, cameraArrived: Bool, ready: Bool)?

    private var screen: BiomeMapScreenImpl? {
        viewController as? BiomeMapScreenImpl
    }

    public private(set) lazy var viewModel = BiomeMapViewModel(
        name: campaigns.campaign.value?.biome(biomeID)?.name ?? biomeID,
        source: Property(mirroring: source),
        badges: Property(tracking: { [campaigns, biomeID] in Self.badges(campaigns: campaigns, biomeID: biomeID) }),
        command: Property(mirroring: command),
        framings: Property(mirroring: framings),
        covered: Property(mirroring: covered),
        openTask: .weak(self) { `self`, id in self.open(id) },
        backTask: .weak(self) { `self`, _ in self.back() },
        commandFinishedTask: .weak(self) { `self`, token in self.afterCommand.removeValue(forKey: token)?() },
    )

    /// A level to show as soon as the map is up (resuming into it).
    private var openLevel: String?

    public init(biomeID: String, openLevel: String? = nil, campaigns: CampaignManager = Inject(), onPlay: (@MainActor (String) -> Void)? = nil) {
        self.biomeID = biomeID
        self.openLevel = openLevel
        self.campaigns = campaigns
        self.onPlay = onPlay
        loadMap()
    }

    /// The map is on screen (pushed from Crete, or resumed): show the level
    /// being resumed, else save the map as the player's location.
    func appeared() {
        if let id = openLevel {
            openLevel = nil
            bring(id, with: .snap(id))
        } else if playing == nil {
            campaigns.updateLocation(SlotLocation(tier: .biome, biome: biomeID))
        }
    }

    // MARK: Levels over the map

    /// Starts loading a level's screen (hidden, over the map) while the
    /// camera makes `move`; it fades in once both are done.
    private func bring(_ id: String, with move: MapCommand.Kind) {
        prefetch(id)
        playing = (id, false, false)
        screen?.embedLevel(LevelPlayScreenBuilder(levelID: id).build())
        issue(move) { [weak self] in
            guard let self, playing?.id == id else {
                return
            }

            playing?.cameraArrived = true
            revealIfReady()
        }
    }

    func levelFraming(_ id: String, _ framing: BoardFraming) {
        framings.value[id] = framing
    }

    func levelIsReady(_ id: String) {
        guard playing?.id == id else {
            return
        }

        playing?.ready = true
        revealIfReady()
    }

    private func revealIfReady() {
        guard let playing, playing.cameraArrived, playing.ready else {
            return
        }

        screen?.revealLevel { [weak self] in
            self?.covered.value = true
        }
    }

    /// Starts drawing the map again, then runs `then` once it has had a
    /// few frames to draw (before the level over it fades).
    private func uncover(then: @escaping @MainActor () -> Void) {
        guard covered.value else {
            return then()
        }

        covered.value = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            then()
        }
    }

    /// Back from a level: it fades out as the map zooms out under it.
    func leaveLevel(_ id: String) {
        playing = nil
        campaigns.updateLocation(SlotLocation(tier: .biome, biome: biomeID))
        uncover { [weak self] in
            self?.screen?.dismissLevel()
            self?.issue(.zoomOut(id)) {}
        }
    }

    /// After a win: fade the level out, pan at play zoom to `next`, and fade
    /// it in once it's loaded.
    func playNext(after level: String, next: String) {
        uncover { [weak self] in
            self?.screen?.dismissLevel(duration: 0.25)
            self?.bring(next, with: .travel(from: level, to: next))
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
            return
        }

        // Zoom down to the level while it loads underneath, then fade it in.
        guard playing == nil else {
            return
        }

        bring(id, with: .zoomIn(id))
    }

    /// Starts meshing a level's saved board, in its biome's style.
    private func prefetch(_ id: String) {
        guard let campaign = campaigns.campaign.value, let biome = campaign.biome(containing: id), let level = campaign.level(id)?.level else {
            return
        }

        let folder = campaigns.folder(ofLevel: id)
        let style = biome.voxelBiome
        BoardPrefetch.start(level) { VoxelBoardFile.loadOrBuild($0, folder: folder, biome: style) }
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
    /// Level screens' camera framings (the map's zooms aim at them).
    public let framings: Property<[String: BoardFraming]>
    /// A level covers the map.
    public let covered: Property<Bool>
    public let openTask: SerialTask<String, Void>
    public let backTask: SerialTask<Void, Void>
    public let commandFinishedTask: SerialTask<Int, Void>

    public init(
        name: String = "",
        source: Property<MapSource?> = .constant(nil),
        badges: Property<[MapLevelBadge]> = .constant([]),
        command: Property<MapCommand?> = .constant(nil),
        framings: Property<[String: BoardFraming]> = .constant([:]),
        covered: Property<Bool> = .constant(false),
        openTask: SerialTask<String, Void> = SerialTask { _ in },
        backTask: SerialTask<Void, Void> = SerialTask { _ in },
        commandFinishedTask: SerialTask<Int, Void> = SerialTask { _ in },
    ) {
        self.name = name
        self.source = source
        self.badges = badges
        self.command = command
        self.framings = framings
        self.covered = covered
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

    public init(viewModel: BiomeMapViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if let source = viewModel.source.value {
                MapSceneView(source: source, topInset: headerHeight, initialRow: viewModel.initialRow, command: viewModel.command.value, levelFramings: viewModel.framings.value, isCovered: viewModel.covered.value, onCommandFinished: { viewModel.commandFinishedTask.fire($0) }) { framing in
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
