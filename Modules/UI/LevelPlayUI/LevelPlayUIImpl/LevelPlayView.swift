//
//  LevelPlayView.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import GameInput
import LevelModel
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

    @State private var hardware = HardwareInputMonitor()
    /// Debug: long-press the level name to turn glow and vignette off.
    @State private var showsPost = ProcessInfo.processInfo.environment["THESEUS_POST"] != "0"
    /// Bottom of the HUD and top of the controls, in the screen's coordinates.
    @State private var headerBottom: CGFloat = 0
    @State private var controlsTop: CGFloat = 0
    @State private var screenHeight: CGFloat = 0

    public init(viewModel: LevelPlayViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            GameStyle.background.ignoresSafeArea()
            if let error = viewModel.loadError.value {
                Text(error)
                    .foregroundStyle(GameStyle.text)
                    .padding()
            } else {
                board
                    .ignoresSafeArea()
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).height } action: { screenHeight = $0 }
                VStack(spacing: 0) {
                    header
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { headerBottom = $0 }
                    Spacer(minLength: 0)
                    note
                        .padding(.bottom, 10)
                    controls
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { controlsTop = $0 }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                outcomeCard
                    .animation(.easeOut(duration: 0.25), value: viewModel.hud.value.outcome)
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            hardware.start { action in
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
            Text(hud.levelName)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(GameStyle.text)
                #if DEBUG
                .onLongPressGesture {
                    showsPost.toggle()
                }
                #endif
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

    // MARK: Board

    private var board: some View {
        let insets = BoardInsets(top: headerBottom + 10, bottom: max(0, screenHeight - controlsTop) + 10)
        return BoardSceneView(cue: viewModel.cue.value, speed: viewModel.playbackSpeed.value, showsPost: showsPost, boardSource: viewModel.boardSource, insets: insets) { token in
            viewModel.cueFinishedTask.fire(token)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 16)
                .onEnded { drag in
                    if let direction = SwipeClassifier.direction(of: drag.translation) {
                        viewModel.actionTask.fire(.move(direction))
                    }
                },
        )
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
                GameButton("Play again", symbol: .arrowCounterclockwise, prominent: true) { viewModel.actionTask.fire(.reset) }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(alignment: .center, spacing: 24) {
            DirectionPad { action in
                viewModel.actionTask.fire(action)
            }
            VStack(spacing: 12) {
                GameButton("Undo", symbol: .arrowUturnBackward) { viewModel.actionTask.fire(.undo) }
                    .disabled(!viewModel.hud.value.canUndo)
                GameButton("Restart", symbol: .arrowCounterclockwise) { viewModel.actionTask.fire(.reset) }
                    .disabled(!viewModel.hud.value.canUndo && viewModel.hud.value.outcome == .playing)
            }
            .frame(maxWidth: 150)
        }
        .padding(.bottom, 8)
    }
}

// MARK: - Pieces

enum GameStyle {
    static let background = Color(red: 0.13, green: 0.16, blue: 0.12)
    static let text = Color(red: 0.96, green: 0.94, blue: 0.88)
    static let secondaryText = Color(red: 0.72, green: 0.72, blue: 0.64)
    static let accent = Color(red: 0.95, green: 0.76, blue: 0.31)
    /// A dark tint over the panels' frosted glass, so they read over any biome.
    static let tint = Color.black.opacity(0.32)
}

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

struct GameButton: View {
    let title: String
    let symbol: SFSymbol
    let prominent: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, symbol: SFSymbol, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemSymbol: symbol)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 12)
                .foregroundStyle(prominent ? Color.black.opacity(0.85) : GameStyle.text)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(prominent ? AnyShapeStyle(GameStyle.accent) : AnyShapeStyle(GameStyle.tint))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .opacity(isEnabled ? 1 : 0.55)
        }
        .buttonStyle(PressScaleStyle())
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

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
