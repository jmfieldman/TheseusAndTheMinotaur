//
//  GeneratorPanel.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import DesignSystem
import LevelGenerationManager
import LevelGenerator
import LevelModel
import LevelSolver
import SFSafeSymbols
import SwiftUI

/// Generator settings, live progress, and the best candidates found.
struct GeneratorPanel: View {
    let viewModel: LevelWorkspaceViewModel

    var body: some View {
        Panel("Generator", accessory: { runControls }) {
            HStack(alignment: .top, spacing: .l) {
                // Full height when there's room; scrolls when the design
                // panel above has grown.
                ViewThatFits(in: .vertical) {
                    settings
                    ScrollView(.vertical) { settings }
                }
                .frame(width: 560)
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
        Grid(alignment: .leading, horizontalSpacing: .m, verticalSpacing: .xs) {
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
                RatioSlider(value: configuration.minMinotaurActiveRatio) { value in update { $0.minMinotaurActiveRatio = value } }
                Text("Decisions").textStyle(.label)
                RatioSlider(value: configuration.minDecisionRatio) { value in update { $0.minDecisionRatio = value } }
            }
            GridRow {
                Text("Spikes").textStyle(.label)
                HStack(spacing: .s) {
                    WeightStepper(label: "min", value: configuration.featureLimits.spikes.min) { value in
                        update { $0.featureLimits.spikes = FeatureLimit(min: value, max: max(value, $0.featureLimits.spikes.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.spikes.max) { value in
                        update { $0.featureLimits.spikes = FeatureLimit(min: min(value, $0.featureLimits.spikes.min), max: value) }
                    }
                    Text(featureNote(.spikes, limit: configuration.featureLimits.spikes)).textStyle(.caption).fixedSize(horizontal: false, vertical: true)
                }
                .gridCellColumns(3)
            }
            GridRow {
                Text("Plates").textStyle(.label)
                HStack(spacing: .s) {
                    WeightStepper(label: "min", value: configuration.featureLimits.plates.min, range: 0 ... 8) { value in
                        update { $0.featureLimits.plates = FeatureLimit(min: value, max: max(value, $0.featureLimits.plates.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.plates.max, range: 0 ... 8) { value in
                        update { $0.featureLimits.plates = FeatureLimit(min: min(value, $0.featureLimits.plates.min), max: value) }
                    }
                    WeightStepper(label: "links min", value: configuration.plateLinks.min, range: 0 ... 4) { value in
                        update { $0.plateLinks = FeatureLimit(min: value, max: max(value, $0.plateLinks.max)) }
                    }
                    WeightStepper(label: "links max", value: configuration.plateLinks.max, range: 0 ... 4) { value in
                        update { $0.plateLinks = FeatureLimit(min: min(value, $0.plateLinks.min), max: value) }
                    }
                    WeightStepper(label: "reach", value: configuration.plateLinkReach, range: 0 ... 8) { value in update { $0.plateLinkReach = value } }
                    Text(featureNote(.plate, limit: configuration.featureLimits.plates)).textStyle(.caption).fixedSize(horizontal: false, vertical: true)
                }
                .gridCellColumns(3)
            }
            GridRow {
                Text("Minotaur interest").textStyle(.label)
                HStack(spacing: .s) {
                    WeightStepper(label: "moved", value: configuration.weights.minotaurMoved) { value in update { $0.weights.minotaurMoved = value } }
                    WeightStepper(label: "trapped", value: configuration.weights.minotaurBlockedStep) { value in update { $0.weights.minotaurBlockedStep = value } }
                    WeightStepper(label: "wait", value: configuration.weights.wait) { value in update { $0.weights.wait = value } }
                    WeightStepper(label: "spike block", value: configuration.weights.minotaurSpikeBlock) { value in update { $0.weights.minotaurSpikeBlock = value } }
                    WeightStepper(label: "door step", value: configuration.weights.minotaurPlateStep) { value in update { $0.weights.minotaurPlateStep = value } }
                    WeightStepper(label: "per move", value: configuration.turnBonus) { value in update { $0.turnBonus = value } }
                }
                .gridCellColumns(3)
            }
            GridRow {
                Text("Choice interest").textStyle(.label)
                HStack(spacing: .s) {
                    WeightStepper(label: "decision", value: configuration.weights.decision) { value in update { $0.weights.decision = value } }
                    WeightStepper(label: "trap option", value: configuration.weights.trapOption) { value in update { $0.weights.trapOption = value } }
                    WeightStepper(label: "lost /10%", value: configuration.weights.lostness) { value in update { $0.weights.lostness = value } }
                    WeightStepper(label: "junction ≥", value: configuration.weights.junctionOptions, range: 2 ... 4) { value in update { $0.weights.junctionOptions = value } }
                }
                .gridCellColumns(3)
            }
        }
    }

    /// Explains what the generator will do with the draft's features of one kind.
    private func featureNote(_ kind: TileFeatures, limit: FeatureLimit) -> String {
        let level = viewModel.draft.value
        let tiles = level.features.tiles(with: kind)
        let locked = tiles.count(where: { level.features.isLocked($0) })
        let unlocked = tiles.count - locked
        var parts: [String] = []
        if locked > 0 {
            parts.append("\(locked) locked kept")
        }
        if unlocked > limit.max {
            parts.append("\(unlocked - limit.max) unlocked will be removed (lock to keep)")
        }
        parts.append(limit.max == 0 ? "adds none" : "places \(limit.min)–\(limit.max)")
        return parts.joined(separator: " · ")
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        let candidates = viewModel.candidates.value
        if candidates.isEmpty {
            VStack(alignment: .leading, spacing: .xs) {
                Text("Evolves the soft walls, the unlocked spikes and plates (within the limits) and, unless pinned, the Minotaur's start toward the most interesting solvable layouts.")
                    .textStyle(.callout)
                Text("Locked walls, locked openings, locked tiles and both doors never change. A locked plate keeps all its links; a locked linked edge keeps that link. The generator never stacks two features on one tile.")
                    .textStyle(.caption)
                Text("Interest = Minotaur terms + choice terms. A decision is a turn with at least \(configuration.weights.junctionOptions) ways to move (or where only waiting works) and a wrong option. A trap option survives the turn but can never win. Lost scores the share of reachable states that are doomed. Levels below the Decisions share are rejected.")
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
                Text("◆\(candidate.statistics.decisionTurns)").textStyle(.mono)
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

private struct RatioSlider: View {
    let value: Double
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: .xs) {
            Slider(value: Binding(get: { value }, set: { onChange(($0 * 20).rounded() / 20) }), in: 0 ... 1)
                .tint(DesignTokens.accent)
            Text("≥\(Int(value * 100))%").textStyle(.mono).frame(width: 40)
        }
    }
}

private struct WeightStepper: View {
    let label: String
    let value: Int
    var range: ClosedRange<Int> = 0 ... 20
    let onChange: (Int) -> Void

    var body: some View {
        VStack(spacing: .xxs) {
            NumberStepper(value: value, range: range, onChange: onChange)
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
