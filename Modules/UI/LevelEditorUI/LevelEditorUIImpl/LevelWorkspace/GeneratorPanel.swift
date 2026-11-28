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
                ScrollView(.vertical) {
                    settings
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider().overlay(DesignTokens.separator)
                results
                    .frame(width: 196)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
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

    /// Every dial, in titled groups that wrap like text.
    private var settings: some View {
        VStack(alignment: .leading, spacing: .m) {
            FlowLayout(spacing: .m, rowSpacing: .m) {
                DialGroup("Run") {
                    LabeledDial("seed") {
                        HStack(spacing: .xs) {
                            SeedField(seed: configuration.seed) { seed in update { $0.seed = seed } }
                            ToolButton("", symbol: .diceFill) {
                                update { $0.seed = UInt64.random(in: 1 ... 999_999) }
                            }
                        }
                    }
                    LabeledDial("population") {
                        NumberStepper(value: configuration.populationSize, range: 8 ... 512, step: 8) { value in update { $0.populationSize = value } }
                    }
                    LabeledDial("generations") {
                        NumberStepper(value: configuration.generations, range: 10 ... 5000, step: 10) { value in update { $0.generations = value } }
                    }
                }
                DialGroup("Filters") {
                    LabeledDial("min moves") {
                        NumberStepper(value: configuration.minTurns + 1, range: 2 ... 200) { moves in update { $0.minTurns = moves - 1 } }
                    }
                    LabeledDial("Minotaur active") {
                        RatioSlider(value: configuration.minMinotaurActiveRatio) { value in update { $0.minMinotaurActiveRatio = value } }
                    }
                    LabeledDial("decision turns") {
                        RatioSlider(value: configuration.minDecisionRatio) { value in update { $0.minDecisionRatio = value } }
                    }
                }
                DialGroup("Spikes", note: featureNote(.spikes, limit: configuration.featureLimits.spikes)) {
                    WeightStepper(label: "min", value: configuration.featureLimits.spikes.min) { value in
                        update { $0.featureLimits.spikes = FeatureLimit(min: value, max: max(value, $0.featureLimits.spikes.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.spikes.max) { value in
                        update { $0.featureLimits.spikes = FeatureLimit(min: min(value, $0.featureLimits.spikes.min), max: value) }
                    }
                }
                DialGroup("Plates", note: featureNote(.plate, limit: configuration.featureLimits.plates)) {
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
                }
                DialGroup("Crumbling", note: mechanismNote(configuration.featureLimits.crumbling)) {
                    WeightStepper(label: "min", value: configuration.featureLimits.crumbling.min, range: 0 ... 8) { value in
                        update { $0.featureLimits.crumbling = FeatureLimit(min: value, max: max(value, $0.featureLimits.crumbling.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.crumbling.max, range: 0 ... 8) { value in
                        update { $0.featureLimits.crumbling = FeatureLimit(min: min(value, $0.featureLimits.crumbling.min), max: value) }
                    }
                }
                DialGroup("Ice", note: mechanismNote(configuration.featureLimits.ice)) {
                    WeightStepper(label: "min", value: configuration.featureLimits.ice.min, range: 0 ... 8) { value in
                        update { $0.featureLimits.ice = FeatureLimit(min: value, max: max(value, $0.featureLimits.ice.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.ice.max, range: 0 ... 8) { value in
                        update { $0.featureLimits.ice = FeatureLimit(min: min(value, $0.featureLimits.ice.min), max: value) }
                    }
                }
                DialGroup("Conveyors", note: mechanismNote(configuration.featureLimits.conveyors)) {
                    WeightStepper(label: "min", value: configuration.featureLimits.conveyors.min, range: 0 ... 8) { value in
                        update { $0.featureLimits.conveyors = FeatureLimit(min: value, max: max(value, $0.featureLimits.conveyors.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.conveyors.max, range: 0 ... 8) { value in
                        update { $0.featureLimits.conveyors = FeatureLimit(min: min(value, $0.featureLimits.conveyors.min), max: value) }
                    }
                }
                DialGroup("Teleporter pairs", note: mechanismNote(configuration.featureLimits.teleporters)) {
                    WeightStepper(label: "min", value: configuration.featureLimits.teleporters.min, range: 0 ... 8) { value in
                        update { $0.featureLimits.teleporters = FeatureLimit(min: value, max: max(value, $0.featureLimits.teleporters.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.teleporters.max, range: 0 ... 8) { value in
                        update { $0.featureLimits.teleporters = FeatureLimit(min: min(value, $0.featureLimits.teleporters.min), max: value) }
                    }
                }
                DialGroup("Medusa", note: medusaNote) {
                    WeightStepper(label: "min", value: configuration.featureLimits.medusas.min, range: 0 ... 8) { value in
                        update { $0.featureLimits.medusas = FeatureLimit(min: value, max: max(value, $0.featureLimits.medusas.max)) }
                    }
                    WeightStepper(label: "max", value: configuration.featureLimits.medusas.max, range: 0 ... 8) { value in
                        update { $0.featureLimits.medusas = FeatureLimit(min: min(value, $0.featureLimits.medusas.min), max: value) }
                    }
                    WeightStepper(label: "gaze turn", value: configuration.weights.gaze) { value in update { $0.weights.gaze = value } }
                }
                DialGroup("Minotaur interest") {
                    WeightStepper(label: "moved", value: configuration.weights.minotaurMoved) { value in update { $0.weights.minotaurMoved = value } }
                    WeightStepper(label: "trapped", value: configuration.weights.minotaurBlockedStep) { value in update { $0.weights.minotaurBlockedStep = value } }
                    WeightStepper(label: "wait", value: configuration.weights.wait) { value in update { $0.weights.wait = value } }
                    WeightStepper(label: "spike block", value: configuration.weights.minotaurSpikeBlock) { value in update { $0.weights.minotaurSpikeBlock = value } }
                    WeightStepper(label: "door step", value: configuration.weights.minotaurPlateStep) { value in update { $0.weights.minotaurPlateStep = value } }
                }
                DialGroup("Choice interest") {
                    WeightStepper(label: "decision", value: configuration.weights.decision) { value in update { $0.weights.decision = value } }
                    WeightStepper(label: "trap option", value: configuration.weights.trapOption) { value in update { $0.weights.trapOption = value } }
                    WeightStepper(label: "lost /10%", value: configuration.weights.lostness) { value in update { $0.weights.lostness = value } }
                    WeightStepper(label: "junction ≥", value: configuration.weights.junctionOptions, range: 2 ... 4) { value in update { $0.weights.junctionOptions = value } }
                }
                DialGroup("Unused elements (−)") {
                    WeightStepper(label: "spike", value: configuration.weights.unusedSpike, range: 0 ... 40) { value in update { $0.weights.unusedSpike = value } }
                    WeightStepper(label: "plate", value: configuration.weights.unusedPlate, range: 0 ... 40) { value in update { $0.weights.unusedPlate = value } }
                    WeightStepper(label: "Medusa", value: configuration.weights.unusedMedusa, range: 0 ... 40) { value in update { $0.weights.unusedMedusa = value } }
                    WeightStepper(label: "mechanism", value: configuration.weights.unusedMechanism, range: 0 ... 40) { value in update { $0.weights.unusedMechanism = value } }
                }
                DialGroup("Length") {
                    WeightStepper(label: "per move", value: configuration.turnBonus) { value in update { $0.turnBonus = value } }
                }
            }
            VStack(alignment: .leading, spacing: .xxs) {
                Text("Evolves the soft walls, the unlocked spikes and plates (within the limits) and, unless pinned, the Minotaur's start toward the most interesting solvable layouts. Locked walls, openings, tiles and both doors never change; a locked plate keeps all its links, a locked linked edge keeps that link; features never stack.")
                Text("Interest = Minotaur terms + choice terms + lostness − unused elements. A decision is a turn with at least \(configuration.weights.junctionOptions) ways to move (or where only waiting works) and a wrong option; a trap option survives the turn but can never win. A spike is used when, raised, it blocks or diverts the Minotaur; a plate when someone passes one of its opened doors or its doors change a Minotaur step; a Medusa face when it forbids Theseus a move the walls allow (a gaze turn); a newer mechanism when the route crumbles, slides over, rides, teleports through, presses, locks, pushes or turns it.")
            }
            .textStyle(.caption)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Explains what the generator will do with the draft's Medusa faces.
    private var medusaNote: String {
        let level = viewModel.draft.value
        let locked = level.features.medusas.count { face in
            level.features.isLocked(face.tile) || (level.edges.isInterior(face.edge) && level.edges.lock(face.edge) != .soft)
        }
        let unlocked = level.features.medusas.count - locked
        let limit = configuration.featureLimits.medusas
        var parts: [String] = []
        if locked > 0 {
            parts.append("\(locked) locked kept")
        }
        if unlocked > limit.max {
            parts.append("\(unlocked - limit.max) unlocked will be removed")
        }
        parts.append(limit.max == 0 ? "adds none" : "hangs \(limit.min)–\(limit.max)")
        return parts.joined(separator: " · ")
    }

    /// Explains what the generator will do with the draft's features of one kind.
    /// Generated tile mechanics are added on free tiles; the level's own
    /// are always kept.
    private func mechanismNote(_ limit: FeatureLimit) -> String {
        limit.max == 0 ? "adds none; the level's own are kept" : "adds \(limit.min)–\(limit.max); the level's own are kept"
    }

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

    /// A thin vertical strip of candidates, best first.
    @ViewBuilder
    private var results: some View {
        let candidates = viewModel.candidates.value
        if candidates.isEmpty {
            Text("Generated levels appear here, best first.")
                .textStyle(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: .s) {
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
                .padding(.trailing, .xs)
            }
        }
    }
}

/// A titled box of related dials; groups flow and wrap in the settings area.
private struct DialGroup<Content: View>: View {
    let title: String
    let note: String?
    let content: Content

    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: .s) {
            Text(title).textStyle(.label)
            HStack(alignment: .top, spacing: .s) {
                content
            }
            if let note {
                Text(note).textStyle(.caption).lineLimit(2)
            }
        }
        .padding(.m)
        .background(DesignTokens.insetBackground.opacity(0.6), in: .rect(cornerRadius: Radius.control))
        .fixedSize()
    }
}

/// A control with a caption underneath, matching ``WeightStepper``.
private struct LabeledDial<Control: View>: View {
    let label: String
    let control: Control

    init(_ label: String, @ViewBuilder control: () -> Control) {
        self.label = label
        self.control = control()
    }

    var body: some View {
        VStack(spacing: .xxs) {
            control
            Text(label).textStyle(.caption).lineLimit(1).fixedSize()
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
                .frame(width: 164, height: 164)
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
        .frame(width: 184)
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
                .frame(width: 120)
            Text("≥\(Int(value * 100))%").textStyle(.mono).frame(width: 40)
        }
        .frame(height: ControlHeight.compact)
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
