//
//  GeneratorPanel.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import DesignSystem
import LevelGenerationManager
import LevelGenerator
import LevelSolver
import SFSafeSymbols
import SwiftUI

/// Generator settings, live progress, and the best candidates found.
struct GeneratorPanel: View {
    let viewModel: LevelWorkspaceViewModel

    var body: some View {
        Panel("Generator", accessory: { runControls }) {
            HStack(alignment: .top, spacing: .l) {
                settings
                    .frame(width: 470)
                Divider().overlay(DesignTokens.separator)
                results
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var configuration: GeneratorConfiguration {
        viewModel.configuration.value
    }

    private func update(_ edit: (inout GeneratorConfiguration) -> Void) {
        var copy = configuration
        edit(&copy)
        viewModel.configurationTask.fire(copy)
    }

    // MARK: Controls

    @ViewBuilder
    private var runControls: some View {
        let state = viewModel.generation.value
        HStack(spacing: .s) {
            if case let .running(progress) = state {
                ProgressView(value: progress.fraction)
                    .frame(width: 160)
                    .tint(DesignTokens.accent)
                Text("gen \(progress.generation)/\(progress.totalGenerations) · \(progress.evaluations.formatted()) levels")
                    .textStyle(.mono)
                ToolButton("Stop", symbol: .stopFill, tint: DesignTokens.error) {
                    viewModel.cancelGenerationTask.fire()
                }
                .keyboardShortcut(".", modifiers: .command)
            } else {
                if case let .finished(levels, evaluations, cancelled) = state {
                    Text("\(levels.count) found in \(evaluations.formatted()) levels\(cancelled ? " (stopped)" : "")").textStyle(.mono)
                }
                ProminentButton("Generate", symbol: .wandAndSparklesInverse) {
                    viewModel.generateTask.fire()
                }
                .keyboardShortcut("g", modifiers: .command)
            }
        }
    }

    // MARK: Settings

    private var settings: some View {
        Grid(alignment: .leading, horizontalSpacing: .m, verticalSpacing: .s) {
            GridRow {
                Text("Seed").textStyle(.label)
                HStack(spacing: .xs) {
                    SeedField(seed: configuration.seed) { seed in update { $0.seed = seed } }
                    ToolButton("", symbol: .diceFill) {
                        update { $0.seed = UInt64.random(in: 1 ... 999_999) }
                    }
                }
                Text("Min moves").textStyle(.label)
                NumberStepper(value: configuration.minTurns + 1, range: 2 ... 200) { moves in update { $0.minTurns = moves - 1 } }
            }
            GridRow {
                Text("Population").textStyle(.label)
                NumberStepper(value: configuration.populationSize, range: 8 ... 512, step: 8) { value in update { $0.populationSize = value } }
                Text("Generations").textStyle(.label)
                NumberStepper(value: configuration.generations, range: 10 ... 5000, step: 10) { value in update { $0.generations = value } }
            }
            GridRow {
                Text("Minotaur active").textStyle(.label)
                HStack(spacing: .xs) {
                    Slider(value: Binding(get: { configuration.minMinotaurActiveRatio }, set: { value in update { $0.minMinotaurActiveRatio = (value * 20).rounded() / 20 } }), in: 0 ... 1)
                        .tint(DesignTokens.accent)
                    Text("≥\(Int(configuration.minMinotaurActiveRatio * 100))%").textStyle(.mono).frame(width: 40)
                }
                .gridCellColumns(3)
            }
            GridRow {
                Text("Interest").textStyle(.label)
                HStack(spacing: .s) {
                    WeightStepper(label: "moved", value: configuration.weights.minotaurMoved) { value in update { $0.weights.minotaurMoved = value } }
                    WeightStepper(label: "trapped", value: configuration.weights.minotaurBlockedStep) { value in update { $0.weights.minotaurBlockedStep = value } }
                    WeightStepper(label: "wait", value: configuration.weights.wait) { value in update { $0.weights.wait = value } }
                    WeightStepper(label: "per move", value: configuration.turnBonus) { value in update { $0.turnBonus = value } }
                }
                .gridCellColumns(3)
            }
        }
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        let candidates = viewModel.candidates.value
        if candidates.isEmpty {
            VStack(alignment: .leading, spacing: .xs) {
                Text("Evolves the soft walls of the design level (and the Minotaur's start unless pinned) toward the most interesting solvable layouts.")
                    .textStyle(.callout)
                Text("Locked walls, locked openings and both doors are never changed.")
                    .textStyle(.caption)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: .m) {
                    ForEach(Array(candidates.enumerated()), id: \.offset) { index, candidate in
                        CandidateCard(
                            index: index,
                            candidate: candidate,
                            isPreviewing: viewModel.previewIndex.value == index,
                            onPreview: { viewModel.previewCandidateTask.fire(viewModel.previewIndex.value == index ? nil : index) },
                            onUse: { viewModel.adoptCandidateTask.fire(index) },
                        )
                    }
                }
                .padding(.bottom, .xs)
            }
        }
    }
}

private struct CandidateCard: View {
    let index: Int
    let candidate: GeneratedLevel
    let isPreviewing: Bool
    let onPreview: () -> Void
    let onUse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: .xs) {
            BoardView(snapshot: BoardSnapshot(level: candidate.level))
                .frame(width: 150, height: 150)
                .onTapGesture(perform: onPreview)
            HStack(spacing: .xs) {
                Text("#\(index + 1)").textStyle(.heading)
                Text("\(candidate.statistics.turns + 1)m").textStyle(.mono)
                Text("✦\(candidate.statistics.interest)").textStyle(.mono, color: DesignTokens.accent)
                Spacer(minLength: 0)
            }
            HStack(spacing: .xs) {
                ToolButton(isPreviewing ? "Hide" : "Preview", symbol: .eyeFill, isSelected: isPreviewing, action: onPreview)
                ToolButton("Use", symbol: .checkmark, action: onUse)
            }
        }
        .padding(.s)
        .frame(width: 170)
        .background(isPreviewing ? DesignTokens.accentSoft : DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
    }
}

private struct NumberStepper: View {
    let value: Int
    let range: ClosedRange<Int>
    var step = 1
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: .xxs) {
            Button { onChange(max(range.lowerBound, value - step)) } label: {
                Image(systemSymbol: .minus).frame(width: 18, height: 18)
            }
            Text("\(value)").textStyle(.heading).monospacedDigit().frame(minWidth: 36)
            Button { onChange(min(range.upperBound, value + step)) } label: {
                Image(systemSymbol: .plus).frame(width: 18, height: 18)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignTokens.secondaryText)
        .padding(.horizontal, .s)
        .frame(height: ControlHeight.compact)
        .background(DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
    }
}

private struct WeightStepper: View {
    let label: String
    let value: Int
    let onChange: (Int) -> Void

    var body: some View {
        VStack(spacing: .xxs) {
            NumberStepper(value: value, range: 0 ... 20, onChange: onChange)
            Text(label).textStyle(.caption).lineLimit(1).fixedSize()
        }
    }
}

private struct SeedField: View {
    let seed: UInt64
    let onCommit: (UInt64) -> Void
    @State private var text = ""

    var body: some View {
        TextField("seed", text: $text)
            .textFieldStyle(.plain)
            .font(TextStyle.mono.font)
            .padding(.horizontal, .s)
            .frame(width: 90, height: ControlHeight.compact)
            .background(DesignTokens.insetBackground, in: .rect(cornerRadius: Radius.control))
            .onSubmit {
                if let value = UInt64(text) {
                    onCommit(value)
                }
            }
            .onAppear { text = String(seed) }
            .onChange(of: seed) { _, newValue in text = String(newValue) }
    }
}
