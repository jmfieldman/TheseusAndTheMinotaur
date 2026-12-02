//
//  LevelPlayView.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import DesignSystem
import GameInput
import LevelModel
import SettingsManager
import SFSafeSymbols
import SwiftUI
import SwiftUIEx

/// iPhone portrait layout (`docs/design/ui-and-input.md#Layout`): the voxel
/// world fills the screen edge to edge, and the HUD (level name and move
/// counter) and the controls (D-pad with Wait, Undo, Restart) float over it
/// on frosted panels. The world fades into its sky under them, and the
/// camera keeps the board between them. Swipes anywhere move; a hardware
/// keyboard or game controller works too.
public struct LevelPlayView: HostedView {
    let viewModel: LevelPlayViewModel

    @State private var insets = BoardInsets()

    public init(viewModel: LevelPlayViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            (viewModel.background.map { Color(uiColor: UIColor(display: $0)) } ?? GameStyle.background).ignoresSafeArea()
            if viewModel.loadError.value == nil {
                BoardSceneView(cue: viewModel.cue.value, speed: viewModel.playbackSpeed.value, showsPost: ProcessInfo.processInfo.environment["THESEUS_POST"] != "0", boardSource: viewModel.boardSource, insets: insets) { token in
                    viewModel.cueFinishedTask.fire(token)
                }
                .ignoresSafeArea()
            }
            LevelPlayOverlay(viewModel: viewModel) { insets = $0 }
        }
    }
}

/// Everything over the board: the HUD, the controls, the note, the outcome
/// card, the Apple TV action menu, swipes and hardware input. Used by the
/// level screen and, over a biome map's scene, by the map screen. Reports
/// how much of the screen the HUD and controls cover, so the camera keeps
/// the board clear of them.
public struct LevelPlayOverlay: View {
    let viewModel: LevelPlayViewModel
    let onInsets: (BoardInsets) -> Void

    @State private var hardware = HardwareInputMonitor()
    /// Bottom of the HUD and top of the controls, in the screen's coordinates.
    @State private var headerBottom: CGFloat = 0
    @State private var controlsTop: CGFloat = 0
    @State private var screenHeight: CGFloat = 0
    /// tvOS: the Play/Pause action menu is open (Debug: `THESEUS_ACTIONS=1`
    /// opens it at start, for checks without a remote).
    @State private var showsActions = ProcessInfo.processInfo.environment["THESEUS_ACTIONS"] == "1"

    public init(viewModel: LevelPlayViewModel, onInsets: @escaping (BoardInsets) -> Void) {
        self.viewModel = viewModel
        self.onInsets = onInsets
    }

    private func reportInsets() {
        onInsets(BoardInsets(top: headerBottom + 10, bottom: max(0, screenHeight - controlsTop) + 10))
    }

    public var body: some View {
        ZStack {
            if let error = viewModel.loadError.value {
                Text(error)
                    .foregroundStyle(GameStyle.text)
                    .padding()
            } else {
                swipeLayer
                    .ignoresSafeArea()
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).height } action: { screenHeight = $0
                        reportInsets()
                    }
                VStack(spacing: 0) {
                    header
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { headerBottom = $0
                            reportInsets()
                        }
                    Spacer(minLength: 0)
                    note
                        .padding(.bottom, 10)
                    controls
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { controlsTop = $0
                            reportInsets()
                        }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                outcomeCard
                    .animation(.easeOut(duration: 0.25), value: viewModel.hud.value.outcome)
                #if os(tvOS)
                if showsActions {
                    actionMenu
                        .transition(.opacity)
                }
                #endif
            }
        }
        .environment(\.colorScheme, .dark)
        #if os(tvOS)
        .focusable(!showsActions && viewModel.hud.value.outcome == .playing)
        .focusEffectDisabled()
        .onPlayPauseCommand {
            withAnimation(.easeOut(duration: 0.15)) {
                showsActions.toggle()
            }
        }
        .onExitCommand {
            // Menu closes the action menu first, then leaves the level.
            if showsActions {
                withAnimation(.easeOut(duration: 0.15)) {
                    showsActions = false
                }
            } else {
                viewModel.backTask.fire()
            }
        }
        #endif
        .onAppear {
            hardware.start { action in
                // The remote's swipes and clicks drive the menu while it's open.
                guard !showsActions else {
                    return
                }

                viewModel.actionTask.fire(action)
            }
        }
        .onDisappear {
            hardware.stop()
        }
    }

    // MARK: Header

    private var header: some View {
        let hud = viewModel.hud.value
        return HStack(alignment: .firstTextBaseline) {
            if viewModel.canGoBack, Self.hasTouchControls {
                Button {
                    viewModel.backTask.fire()
                } label: {
                    Image(systemSymbol: .chevronLeft)
                        .font(.system(.headline, weight: .semibold))
                        .foregroundStyle(GameStyle.text)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
            }
            Text(hud.levelName)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(GameStyle.text)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(hud.moveCount == 1 ? "1 move" : "\(hud.moveCount) moves")
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .foregroundStyle(GameStyle.text)
                    .contentTransition(.numericText())
                if let optimal = hud.optimalMoves {
                    Text("best \(optimal)")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(GameStyle.secondaryText)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Swipes

    /// The whole screen under the HUD: swipes anywhere move.
    private var swipeLayer: some View {
        Color.clear
            #if os(iOS)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onEnded { drag in
                        if let direction = SwipeClassifier.direction(of: drag.translation) {
                            viewModel.actionTask.fire(.move(direction))
                        }
                    },
            )
            #endif
    }

    /// iPhone has the on-screen D-pad, buttons and back button; Apple TV uses
    /// the remote (Menu goes back, Play/Pause opens the action menu).
    static var hasTouchControls: Bool {
        #if os(tvOS)
        false
        #else
        true
        #endif
    }

    @ViewBuilder private var note: some View {
        if let note = viewModel.hud.value.note {
            Text(note)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(GameStyle.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(GameStyle.tint, in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
        }
    }

    @ViewBuilder private var outcomeCard: some View {
        switch viewModel.hud.value.outcome {
        case .playing:
            EmptyView()

        case let .died(reason):
            OutcomeCard(title: "Defeated", detail: reason) {
                GameButton("Undo", symbol: .arrowUturnBackward, prominent: true) { viewModel.actionTask.fire(.undo) }
                GameButton("Restart", symbol: .arrowCounterclockwise) { viewModel.actionTask.fire(.reset) }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.95)))

        case let .escaped(moves, isOptimal):
            let optimal = viewModel.hud.value.optimalMoves
            OutcomeCard(
                title: "Escaped!",
                detail: optimal.map { "\(moves) moves · best \($0)" } ?? "\(moves) moves",
                stars: isOptimal ? 2 : 1,
            ) {
                if viewModel.hud.value.nextLevel != nil {
                    GameButton("Next level", symbol: .arrowRight, prominent: true) { viewModel.nextTask.fire() }
                    GameButton("Play again", symbol: .arrowCounterclockwise) { viewModel.actionTask.fire(.reset) }
                } else {
                    GameButton("Play again", symbol: .arrowCounterclockwise, prominent: true) { viewModel.actionTask.fire(.reset) }
                    if viewModel.canGoBack {
                        GameButton("Back", symbol: .chevronLeft) { viewModel.backTask.fire() }
                    }
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        }
    }

    // MARK: Controls

    @ViewBuilder private var controls: some View {
        if Self.hasTouchControls {
            touchControls
        } else {
            Text("Swipe to move · click to wait · Play/Pause for Undo and Restart")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(GameStyle.text)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(GameStyle.tint, in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 20)
        }
    }

    #if os(tvOS)
    /// Play/Pause: Undo, Wait, Restart. It stays open after Undo and Wait so
    /// the player can repeat them; Restart closes it.
    private var actionMenu: some View {
        VStack(spacing: 18) {
            Text("Actions")
                .font(.system(.title3, design: .serif, weight: .semibold))
            HStack(spacing: 24) {
                GameButton("Undo", symbol: .arrowUturnBackward, prominent: true) { viewModel.actionTask.fire(.undo) }
                    .disabled(!viewModel.hud.value.canUndo)
                GameButton("Wait", symbol: .hourglass) { viewModel.actionTask.fire(.wait) }
                    .disabled(viewModel.hud.value.outcome != .playing)
                GameButton("Restart", symbol: .arrowCounterclockwise) {
                    viewModel.actionTask.fire(.reset)
                    withAnimation(.easeOut(duration: 0.15)) {
                        showsActions = false
                    }
                }
            }
            .frame(maxWidth: 900)
        }
        .foregroundStyle(GameStyle.text)
        .padding(32)
        .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
    #endif

    private var touchControls: some View {
        HStack(alignment: .center, spacing: 24) {
            if viewModel.handedness.value == .left {
                directionPad
                actionButtons
            } else {
                actionButtons
                directionPad
            }
        }
        .padding(.bottom, 8)
    }

    private var directionPad: some View {
        DirectionPad { action in
            viewModel.actionTask.fire(action)
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            GameButton("Undo", symbol: .arrowUturnBackward) { viewModel.actionTask.fire(.undo) }
                .disabled(!viewModel.hud.value.canUndo)
            GameButton("Restart", symbol: .arrowCounterclockwise) { viewModel.actionTask.fire(.reset) }
                .disabled(!viewModel.hud.value.canUndo && viewModel.hud.value.outcome == .playing)
        }
        .frame(maxWidth: 150)
    }
}

// MARK: - Pieces

/// The on-screen D-pad: four directions around a Wait button.
struct DirectionPad: View {
    let onAction: (GameAction) -> Void
    private let size: CGFloat = 62

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                Color.clear.frame(width: size, height: size)
                key(.chevronUp, .move(.north), label: "North")
                Color.clear.frame(width: size, height: size)
            }
            GridRow {
                key(.chevronLeft, .move(.west), label: "West")
                key(.hourglass, .wait, label: "Wait")
                key(.chevronRight, .move(.east), label: "East")
            }
            GridRow {
                Color.clear.frame(width: size, height: size)
                key(.chevronDown, .move(.south), label: "South")
                Color.clear.frame(width: size, height: size)
            }
        }
    }

    private func key(_ symbol: SFSymbol, _ action: GameAction, label: String) -> some View {
        Button {
            onAction(action)
        } label: {
            Image(systemSymbol: symbol)
                .font(.system(size: action == .wait ? 20 : 24, weight: .bold))
                .frame(width: size, height: size)
                .foregroundStyle(GameStyle.text)
                .background(GameStyle.tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
    }
}

struct OutcomeCard<Buttons: View>: View {
    let title: String
    let detail: String
    var stars = 0
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(.title, design: .serif, weight: .bold))
            if stars > 0 {
                HStack(spacing: 6) {
                    ForEach(0 ..< 2, id: \.self) { index in
                        Image(systemSymbol: index < stars ? .starFill : .star)
                            .foregroundStyle(GameStyle.accent)
                    }
                }
                .font(.title2)
            }
            Text(detail)
                .font(.system(.callout, design: .rounded))
                .foregroundStyle(GameStyle.secondaryText)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                buttons()
            }
            .padding(.top, 4)
        }
        .foregroundStyle(GameStyle.text)
        .padding(20)
        .frame(maxWidth: 300)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}
