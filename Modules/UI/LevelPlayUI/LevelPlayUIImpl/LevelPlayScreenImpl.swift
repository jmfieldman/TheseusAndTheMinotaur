//
//  LevelPlayScreenImpl.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import Campaign
import CampaignManager
import Foundation
import GameInput
import GameRules
import Inject
import LevelLibraryManager
import LevelModel
import LevelPlayUI
import Logging
import SaveSlots
import SettingsManager
import SwiftAsyncEx
import SwiftUI
import SwiftUIEx
import UIKit
import VoxelBoard

@MainActor
public final class LevelPlayScreenImpl: HostingScreen<LevelPlayScreenModel, LevelPlayView>, LevelPlayScreen {
    public convenience init(builder: LevelPlayScreenBuilder) {
        self.init(controllerModel: LevelPlayScreenModel(levelID: builder.levelID, canGoBack: true))
    }

    #if os(iOS)
    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .portrait
    }
    #endif
}

/// Owns the playthrough: a `GameSession` (the rules), the input buffer, and
/// the cue the board plays. Rules results become choreographies here; the
/// board only replays them.
@MainActor
public final class LevelPlayScreenModel: HostingScreenModel, LevelPlayer {
    public weak var viewController: UIViewController?

    private let library: LevelLibraryManager = Inject()
    /// Campaign play: progress and resume (absent in tests and previews,
    /// which play straight from the library).
    private let campaigns = try? InjectionManager.resolve(CampaignManager.self)
    private let settings = try? InjectionManager.resolve(SettingsManager.self)

    // MARK: State

    private let cueState = MutableProperty<BoardCue?>(nil)
    private let speedState = MutableProperty(1.0)
    private let hud = MutableProperty(PlayHUD.empty)
    private let loadError = MutableProperty<String?>(nil)
    private var stage: BoardStage?
    private var session: GameSession?
    private var buffer = InputBuffer()
    private var token = 0

    /// Where each level's voxel board is, and the biome it should be in: the
    /// campaign's levels (in their biome's style), the library's, and the
    /// library root under `""`. Both are read-only, so a snapshot is enough.
    private var boardPlaces: [String: BoardPlace] {
        var places = [String: BoardPlace](uniqueKeysWithValues: library.levels.value.map { ($0.id, BoardPlace(folder: library.directory(ofFolder: $0.folder), style: nil)) })
        places[""] = BoardPlace(folder: library.directory, style: nil)
        if let campaigns, let campaign = campaigns.campaign.value {
            for biome in campaign.biomes {
                for level in biome.levels {
                    places[level.id] = BoardPlace(folder: campaigns.folder(ofLevel: level.id), style: biome.style)
                }
            }
        }
        return places
    }

    struct BoardPlace: Sendable {
        var folder: URL?
        var style: String?
    }

    /// The level's saved voxel board. Debug: `THESEUS_BIOME=<id>` previews
    /// the level in another biome, built on the spot.
    nonisolated static func board(for level: Level, folder: URL?, style: String? = nil) -> VoxelBoard {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["THESEUS_BIOME"], let biome = BiomeCatalog.biome(id: id) {
            return VoxelBoardBuilder().build(level, biome: biome)
        }
        #endif
        return VoxelBoardFile.loadOrBuild(level, folder: folder, biome: style.flatMap(BiomeCatalog.biome(id:)))
    }

    /// How much a buffered press speeds up the rest of the animation
    /// (`docs/game/turn-resolution.md#Input buffering`, SDL default 2×).
    static let fastForward = 2.0

    public private(set) lazy var viewModel = LevelPlayViewModel(
        cue: Property(mirroring: cueState),
        playbackSpeed: Property(mirroring: speedState),
        hud: Property(mirroring: hud),
        loadError: Property(mirroring: loadError),
        boardSource: { [places = boardPlaces] level in
            let place = places[level.id] ?? places[""]
            return Self.board(for: level, folder: place?.folder, style: place?.style)
        },
        handedness: settings?.handedness ?? .constant(.left),
        canGoBack: canGoBack,
        actionTask: .weak(self) { `self`, action in self.submit(action) },
        nextTask: .weak(self) { `self`, _ in self.playNext() },
        backTask: .weak(self) { `self`, _ in self.goBack() },
        background: campaignBiome.map { BiomeCatalog.biome(id: $0.style)?.atmosphere.background ?? BiomeCatalog.fallback.atmosphere.background },
        cueFinishedTask: .weak(self) { `self`, token in self.finishCue(token) },
    )

    /// Whether the screen offers a way back (the game pushes it).
    private let canGoBack: Bool

    public init(levelID: String?, canGoBack: Bool = false) {
        self.canGoBack = canGoBack
        if let levelID, let level = campaigns?.campaign.value?.level(levelID)?.level {
            start(level, resuming: campaigns?.location)
            return
        }

        guard let id = levelID ?? library.levels.value.first?.id else {
            loadError.value = "No levels found."
            Log(.game, .error, "No levels in \(library.directory.path)")
            return
        }

        do {
            try start(library.load(id: id))
        } catch {
            loadError.value = error.message
            Log(.game, .error, error.message)
        }
    }

    /// The campaign biome a level belongs to, if it's a campaign level.
    private var campaignBiome: CampaignBiome? {
        stage.flatMap { campaigns?.campaign.value?.biome(containing: $0.level.id) }
    }

    private func start(_ level: Level, resuming location: SlotLocation? = nil) {
        guard level.isValid else {
            loadError.value = "\(level.id) isn't playable: \(level.issues.map(\.description).joined(separator: "; "))"
            return
        }

        let stage = BoardStage(level: level)
        self.stage = stage
        buffer.clear()
        if let location, location.level == level.id, !location.history.isEmpty {
            // Resume at the saved turn, shown at rest.
            let session = SessionHistory.replay(stage.compiled, history: location.history, cursor: location.cursor)
            self.session = session
            let facing = Choreographer.minotaurFacing(after: session.records[..<session.cursor], in: stage)
            play(Choreographer.still(session.state, facing: facing, in: stage))
        } else {
            session = GameSession(level: stage.compiled)
            play(Choreographer.intro(in: stage))
        }
        saveProgress()
        refreshHUD(revealOutcome: true)
        Log(.game, .info, "Playing \(level.id)")
    }

    // MARK: Campaign

    /// Saves where the player is (the exact turn) and records a win.
    private func saveProgress() {
        guard let campaigns, let stage, let session, let biome = campaignBiome else {
            return
        }

        campaigns.updateLocation(SessionHistory.location(session, biome: biome.id, level: stage.level.id))
        if session.status == .escaped {
            campaigns.recordSolve(level: stage.level.id, moves: session.moveCount)
        }
    }

    private var nextLevelID: String? {
        guard let stage, campaignBiome != nil else {
            return nil
        }

        return campaigns?.progress.value?.nextLevel(after: stage.level.id)
    }

    private func playNext() {
        guard let id = nextLevelID, let level = campaigns?.campaign.value?.level(id)?.level, let current = stage?.level.id else {
            goBack()
            return
        }

        // The map hosting this screen pans across to the next level.
        if let host {
            host.playNext(after: current, next: id)
            return
        }

        start(level)
    }

    /// The biome map playing this level in its scene, if any.
    public weak var host: LevelHost?

    private func goBack() {
        if let host, let id = stage?.level.id {
            host.leaveLevel(id)
            return
        }

        if let navigation = viewController?.navigationController, navigation.viewControllers.count > 1 {
            // A crossfade: the map under it zooms out from this level.
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.25
            navigation.view.layer.add(fade, forKey: kCATransition)
            navigation.popViewController(animated: false)
        } else {
            viewController?.dismiss(animated: true)
        }
    }

    // MARK: Input

    private func submit(_ action: GameAction) {
        guard stage != nil else {
            return
        }

        switch buffer.submit(action) {
        case let .perform(action):
            perform(action)
        case .buffered:
            speedState.value = Self.fastForward
        }
    }

    private func perform(_ action: GameAction) {
        guard let stage, var session else {
            return
        }

        var note: String?
        switch action {
        case .move, .wait:
            guard let ruleAction = action.ruleAction else {
                return
            }

            let previous = session.state
            let facing = Choreographer.minotaurFacing(after: session.records[..<session.cursor], in: stage)
            switch session.perform(ruleAction) {
            case let .turn(_, record):
                let optimal = stage.level.solverSummary.map { session.moveCount <= $0.moveCount } ?? false
                play(Choreographer.turn(record, facing: facing, isOptimal: optimal, in: stage))

            case .blocked:
                if let direction = ruleAction.direction {
                    play(Choreographer.bump(previous, toward: direction, facing: facing, in: stage))
                }

            case .noOp:
                note = "Nothing would change."

            case .gameOver:
                break
            }

        case .undo:
            guard let record = session.undo() else {
                return
            }

            let facing = Choreographer.minotaurFacing(after: session.records[..<session.cursor], in: stage)
            play(Choreographer.undo(record, facingBefore: facing, in: stage))

        case .reset:
            guard session.canUndo || session.status != .ongoing else {
                return
            }

            session.reset()
            play(Choreographer.intro(in: stage))
        }
        self.session = session
        saveProgress()
        refreshHUD(revealOutcome: false, note: note)
    }

    /// Starts a cue on the board; presses that arrive before it ends are buffered.
    private func play(_ choreography: Choreography) {
        guard let stage else {
            return
        }

        token += 1
        buffer.begin()
        cueState.value = BoardCue(token: token, stage: stage, choreography: choreography)
    }

    // MARK: LevelPlayer

    public var levelID: String? {
        stage?.level.id
    }

    public var cue: Property<BoardCue?> {
        viewModel.cue
    }

    public var playbackSpeed: Property<Double> {
        viewModel.playbackSpeed
    }

    public func cueFinished(_ token: Int) {
        finishCue(token)
    }

    public func makeOverlay(onInsets: @escaping (BoardInsets) -> Void) -> AnyView {
        AnyView(LevelPlayOverlay(viewModel: viewModel, onInsets: onInsets))
    }

    private func finishCue(_ finished: Int) {
        guard finished == token else {
            return
        }

        speedState.value = 1
        refreshHUD(revealOutcome: true)
        if let next = buffer.finish() {
            perform(next)
        }
    }

    // MARK: HUD

    /// Updates the readouts. The outcome (death, escape) is only revealed
    /// once its animation has played.
    private func refreshHUD(revealOutcome: Bool, note: String? = nil) {
        guard let stage, let session else {
            return
        }

        let optimal = stage.level.solverSummary?.moveCount
        var outcome = hud.value.outcome
        if revealOutcome || session.status == .ongoing {
            outcome =
                switch session.status {
                case .ongoing: .playing
                case .captured: .died("The Minotaur caught you.")
                case .impaled: .died("The spikes got you.")
                case .fell: .died("You fell into the chasm.")
                case .petrified: .died("Medusa turned you to stone.")
                case .escaped: .escaped(moves: session.moveCount, isOptimal: optimal.map { session.moveCount <= $0 } ?? false)
                }
        }
        hud.value = PlayHUD(
            levelName: stage.level.name.isEmpty ? stage.level.id : stage.level.name,
            moveCount: session.moveCount,
            optimalMoves: optimal,
            outcome: outcome,
            canUndo: session.canUndo,
            note: note,
            nextLevel: session.status == .escaped ? nextLevelID : nil,
        )
    }
}
