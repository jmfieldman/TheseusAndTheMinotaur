//
//  DesignPanel.swift
//  Copyright © 2026 Theseus.
//

import BoardDisplay
import DesignSystem
import LevelModel
import LevelSolver
import SFSafeSymbols
import SwiftUI

/// The stored level: name and id, edit tools, the editable board, and what
/// the solver says about it.
struct DesignPanel: View {
    let viewModel: LevelWorkspaceViewModel
    /// Presentation-only: the edge or tile under the pointer.
    @State private var hover: BoardHit?
    /// Presentation-only: edges crossed by the current wall-painting drag.
    @State private var stroke: [BoardEdge] = []
    @State private var strokeAddsWalls = true

    var body: some View {
        Panel("Design", accessory: { headerButtons }) {
            VStack(alignment: .leading, spacing: .m) {
                identityFields
                toolbar
                board
                statistics
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Header

    private var headerButtons: some View {
        HStack(spacing: .xs) {
            if viewModel.isDirty.value, viewModel.isSavedInLibrary.value {
                ToolButton("Revert", symbol: .arrowUturnBackward) {
                    viewModel.revertTask.fire()
                }
            }
            if viewModel.isSavedInLibrary.value {
                ToolButton("Delete", symbol: .trash, tint: DesignTokens.error) {
                    viewModel.deleteTask.fire()
                }
            }
            ProminentButton("Save", symbol: .squareAndArrowDown, tint: viewModel.isDirty.value ? DesignTokens.accent : DesignTokens.tertiaryText) {
                viewModel.saveTask.fire()
            }
            .keyboardShortcut("s", modifiers: .command)
        }
    }

    private var identityFields: some View {
        HStack(spacing: .s) {
            TextField("Untitled level", text: Binding(get: { viewModel.draft.value.name }, set: { viewModel.renameTask.fire($0) }))
                .textFieldStyle(.plain)
                .font(TextStyle.title.font)
                .foregroundStyle(DesignTokens.primaryText)
            IDField(id: viewModel.draft.value.id) { viewModel.changeIDTask.fire($0) }
        }
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: .s) {
            FlowLayout(spacing: .xs, rowSpacing: .xs) {
                ForEach(EditTool.allCases, id: \.self) { tool in
                    ToolButton(tool.title, symbol: tool.symbol, isSelected: viewModel.tool.value == tool, tint: tool.tint) {
                        viewModel.toolTask.fire(tool)
                    }
                    .fixedSize()
                }
            }
            HStack(spacing: .xs) {
                SizeStepper(label: "W", value: viewModel.draft.value.width) { width in
                    viewModel.resizeTask.fire(BoardSize(width: width, height: viewModel.draft.value.height))
                }
                SizeStepper(label: "H", value: viewModel.draft.value.height) { height in
                    viewModel.resizeTask.fire(BoardSize(width: viewModel.draft.value.width, height: height))
                }
                Spacer(minLength: .s)
                Toggle(isOn: Binding(get: { viewModel.showsSolutionOnDesign.value }, set: { viewModel.toggleSolutionTask.fire($0) })) {
                    Text("Solution").textStyle(.callout)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .fixedSize()
                ToolButton("Clear soft walls", symbol: .eraser) {
                    viewModel.clearWallsTask.fire()
                }
                .fixedSize()
            }
        }
    }

    // MARK: Board

    private var isPreviewing: Bool {
        viewModel.previewIndex.value != nil
    }

    private var board: some View {
        let level = viewModel.designLevel.value
        var snapshot = BoardSnapshot(level: level, showsLocks: true)
        if viewModel.tool.value == .plates, !isPreviewing {
            snapshot.selectedPlate = viewModel.selectedPlate.value
        }
        if !isPreviewing, let selection = viewModel.mechanismSelection.value {
            snapshot.mechanisms.selectedTiles = Self.tiles(of: selection, in: level)
        }
        if viewModel.showsSolutionOnDesign.value, !isPreviewing {
            snapshot.theseusPath = viewModel.analysis.value.theseusPath
            snapshot.minotaurPath = viewModel.analysis.value.minotaurPath
        }
        return VStack(alignment: .leading, spacing: .s) {
            BoardView(
                snapshot: snapshot,
                highlight: isPreviewing ? nil : filteredHover,
                strokeEdges: stroke,
                strokeAddsWalls: strokeAddsWalls,
                interaction: isPreviewing ? nil : BoardInteraction(
                    onTap: { viewModel.tapTask.fire($0) },
                    onHover: { hover = $0 },
                    onDrag: drag,
                    hitsCorners: viewModel.tool.value == .turnstile || viewModel.tool.value == .rotor,
                ),
            )
            .frame(minHeight: 320, maxHeight: 520)
            .overlay(alignment: .topLeading) {
                if isPreviewing {
                    Text("Previewing a generated candidate")
                        .textStyle(.caption, color: .white)
                        .padding(.horizontal, .s)
                        .padding(.vertical, .xs)
                        .background(DesignTokens.accent, in: .capsule)
                        .padding(.s)
                }
            }
            Text(isPreviewing ? "Use or dismiss the candidate below to edit again." : viewModel.tool.value.help)
                .textStyle(.caption)
        }
    }

    /// Only highlight what the current tool can act on.
    private var filteredHover: BoardHit? {
        guard let hover else {
            return nil
        }

        switch (viewModel.tool.value, hover) {
        case (.walls, .edge(_, _, false)), (.locks, .edge(_, _, false)), (.locks, .tile): return hover
        case (.entrance, .edge(_, _, true)), (.exit, .edge(_, _, true)): return hover
        case (.minotaur, _), (.spikes, _): return .tile(hover.tile)
        case (.plates, .edge(_, _, false)), (.plates, .tile): return hover
        case (.medusa, .edge): return hover
        case (.pit, .tile), (.crumbling, .tile), (.ice, .tile), (.conveyor, .tile), (.teleporter, .tile), (.groove, .tile), (.movingFloor, .tile):
            return hover
        case (.toggle, .tile), (.toggle, .edge(_, _, false)), (.gate, .edge(_, _, false)): return hover
        case (.turnstile, .corner), (.turnstile, .edge(_, _, false)), (.rotor, .corner): return hover
        default: return nil
        }
    }

    /// The tiles a mechanism tool's selection covers, ringed on the board.
    private static func tiles(of selection: MechanismSelection, in level: Level) -> [Tile] {
        switch selection {
        case let .teleporter(tile), let .groove(tile): [tile]
        case let .toggleGroup(group): level.features.togglePlates(in: group).map(\.tile)
        case let .floor(index): index < level.features.mechanisms.movingFloors.count ? level.features.mechanisms.movingFloors[index].path : []
        }
    }

    private func drag(_ hit: BoardHit?) {
        guard viewModel.tool.value == .walls else {
            return
        }

        guard let hit else {
            if !stroke.isEmpty {
                viewModel.paintTask.fire(PaintStroke(edges: stroke, addsWalls: strokeAddsWalls))
            }
            stroke = []
            return
        }

        guard case let .edge(tile, side, false) = hit else {
            return
        }

        let edge = BoardEdge(tile: tile, side: side)
        if stroke.isEmpty {
            strokeAddsWalls = !viewModel.draft.value.edges.hasWall(edge)
        }
        if !stroke.contains(edge) {
            stroke.append(edge)
        }
    }

    // MARK: Statistics

    @ViewBuilder
    private var statistics: some View {
        let level = viewModel.draft.value
        let analysis = viewModel.analysis.value
        if !level.isValid {
            VStack(alignment: .leading, spacing: .xs) {
                ForEach(level.issues, id: \.self) { issue in
                    Label {
                        Text(issue.description).textStyle(.callout, color: DesignTokens.error)
                    } icon: {
                        Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(DesignTokens.error)
                    }
                }
            }
        } else if let summary = analysis.summary {
            VStack(alignment: .leading, spacing: .s) {
                HStack(spacing: .s) {
                    StatTile("\(summary.moveCount)", caption: "optimal moves")
                    StatTile("\(summary.interest)", caption: "interest", tint: DesignTokens.accent)
                    StatTile("\(Int((Double(summary.minotaurActiveTurns) / Double(max(summary.turnsToExit, 1)) * 100).rounded()))%", caption: "Minotaur active")
                    StatTile("\(summary.minotaurBlockedSteps)", caption: "trapped steps")
                    StatTile("\(summary.waits)", caption: "waits")
                    if !level.features.tiles(with: .spikes).isEmpty {
                        StatTile("\(summary.minotaurSpikeBlocks)", caption: "spike blocks", tint: DesignTokens.error)
                    }
                    if !level.features.plates.isEmpty {
                        StatTile("\(summary.minotaurPlateSteps)", caption: "door steps", tint: DesignTokens.plate)
                    }
                    if !level.features.medusas.isEmpty {
                        StatTile("\(summary.gazeTurns)", caption: "gaze turns", tint: DesignTokens.medusa)
                    }
                }
                HStack(spacing: .s) {
                    StatTile("\(summary.decisionTurns)", caption: "decisions", tint: DesignTokens.accent)
                    StatTile("\(Int((Double(summary.decisionTurns) / Double(max(summary.turnsToExit, 1)) * 100).rounded()))%", caption: "turns decided")
                    StatTile("\(summary.trapOptions)", caption: "trap options")
                    StatTile("\(Int((Double(summary.doomedStates) / Double(max(summary.reachableStates, 1)) * 100).rounded()))%", caption: "reachable doomed")
                    StatTile(summary.reachableStates.formatted(), caption: "reachable states")
                    if !level.features.isEmpty || !level.features.medusas.isEmpty || !level.features.mechanisms.isEmpty {
                        let unused = summary.unusedSpikes + summary.unusedPlates + summary.unusedMedusas + summary.unusedMechanisms
                        StatTile("\(unused)", caption: "unused elements", tint: unused > 0 ? DesignTokens.error : nil)
                    }
                }
                minotaurStarts(analysis)
                Text("Solved \(analysis.winnableStates.formatted()) of \(analysis.totalStates.formatted()) states in \(analysis.solveMilliseconds.formatted(.number.precision(.fractionLength(1)))) ms")
                    .textStyle(.caption)
            }
        } else if analysis.overflowed {
            Label {
                Text("Too many states to solve (over \(SolverWorkspace.maxStates.formatted())). Use fewer stateful mechanisms.").textStyle(.callout, color: DesignTokens.error)
            } icon: {
                Image(systemSymbol: .exclamationmarkTriangleFill).foregroundStyle(DesignTokens.error)
            }
        } else {
            Label {
                Text("No solution: Theseus can't escape from this start.").textStyle(.callout, color: DesignTokens.error)
            } icon: {
                Image(systemSymbol: .xmarkOctagonFill).foregroundStyle(DesignTokens.error)
            }
            minotaurStarts(analysis)
        }
    }

    @ViewBuilder
    private func minotaurStarts(_ analysis: DraftAnalysis) -> some View {
        let level = viewModel.draft.value
        HStack(spacing: .xs) {
            Text("Minotaur starts").textStyle(.label)
            Toggle(isOn: Binding(get: { level.isMinotaurStartPinned }, set: { viewModel.pinMinotaurTask.fire($0) })) {
                Text("Pinned").textStyle(.callout)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .fixedSize()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: .xs) {
                    ForEach(analysis.startOptions, id: \.tile) { option in
                        Button {
                            viewModel.useMinotaurStartTask.fire(option.tile)
                        } label: {
                            Text("\(option.tile.x),\(option.tile.y) · \(option.turns + 1)m · ✦\(option.interest)")
                                .textStyle(.mono, color: option.tile == level.minotaurStart ? DesignTokens.accent : DesignTokens.secondaryText)
                                .padding(.horizontal, .s)
                                .frame(height: ControlHeight.compact)
                                .background(DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// The level id, edited on commit.
private struct IDField: View {
    let id: String
    let onCommit: (String) -> Void
    @State private var text = ""

    var body: some View {
        TextField("level-id", text: $text)
            .textFieldStyle(.plain)
            .font(TextStyle.mono.font)
            .foregroundStyle(DesignTokens.secondaryText)
            .padding(.horizontal, .s)
            .frame(width: 140, height: ControlHeight.compact)
            .background(DesignTokens.insetBackground, in: .rect(cornerRadius: Radius.control))
            .onSubmit { onCommit(text) }
            .onAppear { text = id }
            .onChange(of: id) { _, newValue in text = newValue }
    }
}

/// A compact − value + control for a board side.
private struct SizeStepper: View {
    let label: String
    let value: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: .xxs) {
            Text(label).textStyle(.label)
            Button { onChange(value - 1) } label: {
                Image(systemSymbol: .minus).frame(width: 18, height: 18)
            }
            .disabled(value <= Level.minSide)
            Text("\(value)").textStyle(.heading).monospacedDigit().frame(minWidth: 18)
            Button { onChange(value + 1) } label: {
                Image(systemSymbol: .plus).frame(width: 18, height: 18)
            }
            .disabled(value >= Level.maxSide)
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignTokens.secondaryText)
        .padding(.horizontal, .s)
        .frame(height: ControlHeight.compact)
        .background(DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
    }
}

extension EditTool {
    var symbol: SFSymbol {
        switch self {
        case .walls: .squareGrid3x3
        case .locks: .lockFill
        case .spikes: .triangleFill
        case .plates: .insetFilledSquare
        case .medusa: .eyeFill
        case .pit: .squareDashed
        case .crumbling: .squareSplitDiagonal2x2
        case .ice: .snowflake
        case .conveyor: .arrowRightCircle
        case .teleporter: .circleCircle
        case .toggle: .aqiMedium
        case .gate: .lockShield
        case .groove: .shippingbox
        case .turnstile: .rectangleSplit3x1
        case .rotor: .arrowClockwise
        case .movingFloor: .circleGrid3x3
        case .entrance: .arrowRightToLine
        case .exit: .doorLeftHandOpen
        case .minotaur: .pawprintFill
        }
    }

    var tint: Color {
        switch self {
        case .walls: DesignTokens.accent
        case .locks: DesignTokens.warning
        case .spikes: DesignTokens.error
        case .plates: DesignTokens.plate
        case .medusa: DesignTokens.medusa
        case .pit, .crumbling, .ice, .conveyor, .gate, .groove, .turnstile, .rotor, .movingFloor: DesignTokens.mechanism
        case .toggle: DesignTokens.toggle
        case .teleporter: DesignTokens.portal
        case .entrance: DesignTokens.theseus
        case .exit: DesignTokens.warning
        case .minotaur: DesignTokens.minotaur
        }
    }
}
