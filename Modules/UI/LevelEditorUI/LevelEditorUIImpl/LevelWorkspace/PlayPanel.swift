//
//  PlayPanel.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import DesignSystem
import GameRules
import LevelModel
import SFSafeSymbols
import SwiftUI

/// A playable copy of the design level. Moves here never change the level.
struct PlayPanel: View {
    let viewModel: LevelWorkspaceViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        Panel("Play", accessory: { status }) {
            VStack(alignment: .leading, spacing: .m) {
                board
                controls
                timeline
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var play: PlayState {
        viewModel.play.value
    }

    @ViewBuilder
    private var status: some View {
        if let session = play.session {
            HStack(spacing: .s) {
                Text("Turn \(session.turnsTaken)").textStyle(.heading)
                switch session.status {
                case .ongoing:
                    if let remaining = play.turnsRemaining {
                        Text("· \(remaining + 1) moves to go").textStyle(.callout)
                    } else {
                        Text("· no way out").textStyle(.callout, color: DesignTokens.error)
                    }

                case .captured:
                    Text("· caught").textStyle(.callout, color: DesignTokens.error)

                case .impaled:
                    Text("· impaled").textStyle(.callout, color: DesignTokens.error)

                case .fell:
                    Text("· fell").textStyle(.callout, color: DesignTokens.error)

                case .petrified:
                    Text("· turned to stone").textStyle(.callout, color: DesignTokens.error)

                case .escaped:
                    Text("· escaped in \(session.moveCount)").textStyle(.callout, color: DesignTokens.positive)
                }
            }
        }
    }

    /// The play board as it stands: actors, spikes, and plate doors in their
    /// current state.
    private func playSnapshot(_ session: GameSession) -> BoardSnapshot {
        let level = session.level
        let state = session.state
        var snapshot = BoardSnapshot(
            edges: viewModel.draft.value.edges,
            entrance: viewModel.draft.value.entrance,
            exit: viewModel.draft.value.exit,
            theseus: level.tile(at: Int(state.theseus)),
            minotaur: level.tile(at: Int(state.minotaur)),
            theseusPath: play.theseusPath,
            minotaurPath: play.minotaurPath,
            hint: play.hint.map { $0 == .wait ? .wait : .move($0.direction ?? .north) },
            outcome: Self.outcome(session.status),
            spikes: viewModel.draft.value.features.tiles(with: .spikes),
            raisedSpike: state.raisedSpike >= 0 ? level.tile(at: Int(state.raisedSpike)) : nil,
            plates: viewModel.draft.value.features.plates,
            plateLinks: viewModel.draft.value.features.links,
            medusas: viewModel.draft.value.features.medusas,
        )
        if level.mechanics != nil {
            LevelEditing.showLiveMechanisms(of: viewModel.draft.value, compiled: level, state: state, in: &snapshot)
        } else {
            snapshot.pressPlates()
        }
        return snapshot
    }

    @ViewBuilder
    private var board: some View {
        if let session = play.session {
            BoardView(snapshot: playSnapshot(session), motion: play.motion)
                .frame(minHeight: 320, maxHeight: 520)
                .overlay(alignment: .bottom) {
                    if let event = play.lastEvent {
                        Text(event)
                            .textStyle(.callout, color: DesignTokens.primaryText)
                            .padding(.horizontal, .m)
                            .padding(.vertical, .xs)
                            .background(.ultraThinMaterial, in: .capsule)
                            .padding(.s)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.board)
                        .strokeBorder(isFocused ? DesignTokens.accent.opacity(0.6) : .clear, lineWidth: 2),
                )
                .focusable()
                .focusEffectDisabled()
                .focused($isFocused)
                .onTapGesture { isFocused = true }
                .onKeyPress(phases: .down, action: handle)
        } else {
            VStack(spacing: .s) {
                Image(systemSymbol: .exclamationmarkTriangleFill)
                    .font(.largeTitle)
                    .foregroundStyle(DesignTokens.warning)
                Text(play.lastEvent ?? "Fix the level to play it.").textStyle(.body)
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        }
    }

    private static func outcome(_ status: GameStatus) -> BoardOutcome {
        switch status {
        case .ongoing: .ongoing
        case .captured: .captured
        case .impaled: .impaled
        case .petrified: .petrified
        case .fell: .fell
        case .escaped: .escaped
        }
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .upArrow: viewModel.playTask.fire(.north)
        case .downArrow: viewModel.playTask.fire(.south)
        case .leftArrow: viewModel.playTask.fire(.west)
        case .rightArrow: viewModel.playTask.fire(.east)
        case .space: viewModel.playTask.fire(.wait)
        default:
            switch press.characters {
            case "w": viewModel.playTask.fire(.north)
            case "s": viewModel.playTask.fire(.south)
            case "a": viewModel.playTask.fire(.west)
            case "d": viewModel.playTask.fire(.east)
            case "z": viewModel.undoTask.fire()
            case "y": viewModel.redoTask.fire()
            case "r": viewModel.restartTask.fire()
            case "h": viewModel.toggleHintTask.fire(!play.showsHint)
            case "n": viewModel.playBestTask.fire()
            case "p": viewModel.togglePathTask.fire(!play.showsPath)
            default: return .ignored
            }
        }
        return .handled
    }

    private var controls: some View {
        HStack(spacing: .m) {
            DirectionPad(viewModel: viewModel)
            VStack(alignment: .leading, spacing: .xs) {
                HStack(spacing: .xs) {
                    ToolButton("Undo", symbol: .arrowUturnBackward) { viewModel.undoTask.fire() }
                    ToolButton("Redo", symbol: .arrowUturnForward) { viewModel.redoTask.fire() }
                    ToolButton("Restart", symbol: .backwardEndFill) { viewModel.restartTask.fire() }
                }
                HStack(spacing: .xs) {
                    ToolButton("Hint", symbol: .lightbulbFill, isSelected: play.showsHint, tint: DesignTokens.positive) {
                        viewModel.toggleHintTask.fire(!play.showsHint)
                    }
                    ToolButton("Best move", symbol: .forwardFrameFill, tint: DesignTokens.positive) {
                        viewModel.playBestTask.fire()
                    }
                    ToolButton("Best route", symbol: .pointTopleftDownToPointBottomrightCurvepath, isSelected: play.showsPath, tint: DesignTokens.theseus) {
                        viewModel.togglePathTask.fire(!play.showsPath)
                    }
                }
                Text("Click the board, then use arrows or WASD · space waits · Z/Y undo/redo · R restart · H hint · N best move · P route")
                    .textStyle(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var timeline: some View {
        if let session = play.session, session.states.count > 1 {
            HStack(spacing: .s) {
                Text("Timeline").textStyle(.label)
                Slider(
                    value: Binding(get: { Double(session.cursor) }, set: { viewModel.seekTask.fire(Int($0.rounded())) }),
                    in: 0 ... Double(session.states.count - 1),
                    step: 1,
                )
                .tint(DesignTokens.accent)
                Text("\(session.cursor)/\(session.states.count - 1)").textStyle(.mono)
            }
        }
    }
}

/// On-screen arrows and wait, laid out like a d-pad.
private struct DirectionPad: View {
    let viewModel: LevelWorkspaceViewModel

    var body: some View {
        Grid(horizontalSpacing: .xs, verticalSpacing: .xs) {
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                key(.arrowUp, .north)
                Color.clear.frame(width: 1, height: 1)
            }
            GridRow {
                key(.arrowLeft, .west)
                key(.hourglass, .wait)
                key(.arrowRight, .east)
            }
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                key(.arrowDown, .south)
                Color.clear.frame(width: 1, height: 1)
            }
        }
    }

    private func key(_ symbol: SFSymbol, _ action: Action) -> some View {
        Button {
            viewModel.playTask.fire(action)
        } label: {
            Image(systemSymbol: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 30, height: 30)
                .foregroundStyle(action == .wait ? DesignTokens.positive : DesignTokens.primaryText)
                .background(DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
        }
        .buttonStyle(.plain)
    }
}
