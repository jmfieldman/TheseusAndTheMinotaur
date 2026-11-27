//
//  LibrarySidebar.swift
//  Copyright © 2026 Theseus.
//

import DesignSystem
import LevelLibraryManager
import SFSafeSymbols
import SwiftUI

/// The level library: every saved level, plus the unsaved draft.
struct LibrarySidebar: View {
    let viewModel: LevelWorkspaceViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(DesignTokens.separator)
            ScrollView {
                LazyVStack(spacing: .xs) {
                    if !viewModel.isSavedInLibrary.value {
                        draftRow
                    }
                    ForEach(viewModel.entries.value) { entry in
                        row(entry)
                    }
                    if viewModel.entries.value.isEmpty {
                        Text("No saved levels yet. Design one and press Save.")
                            .textStyle(.callout)
                            .padding(.m)
                    }
                }
                .padding(.s)
            }
        }
        .background(DesignTokens.panelBackground)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: .s) {
            HStack {
                VStack(alignment: .leading, spacing: .xxs) {
                    Text("Theseus").textStyle(.title)
                    Text("Level Editor").textStyle(.label)
                }
                Spacer()
            }
            HStack(spacing: .xs) {
                ToolButton("New", symbol: .plus) {
                    viewModel.newLevelTask.fire()
                }
                .keyboardShortcut("n", modifiers: .command)
                ToolButton("Duplicate", symbol: .plusSquareOnSquare) {
                    viewModel.duplicateTask.fire()
                }
                .keyboardShortcut("d", modifiers: .command)
                Spacer()
            }
        }
        .padding(.l)
    }

    private var draftRow: some View {
        let draft = viewModel.draft.value
        return LibraryRow(
            title: draft.name.isEmpty ? draft.id : draft.name,
            subtitle: "Unsaved · \(draft.id)",
            size: "\(draft.width)×\(draft.height)",
            moves: viewModel.analysis.value.summary?.moveCount,
            interest: viewModel.analysis.value.summary?.interest,
            isSelected: true,
            isGenerated: false,
            isUnsaved: true,
        )
    }

    private func row(_ entry: LevelEntry) -> some View {
        let isSelected = viewModel.isSavedInLibrary.value && viewModel.selectedID.value == entry.id
        return Button {
            viewModel.selectTask.fire(entry.id)
        } label: {
            LibraryRow(
                title: entry.displayName,
                subtitle: entry.id,
                size: "\(entry.width)×\(entry.height)",
                moves: entry.summary?.moveCount,
                interest: entry.summary?.interest,
                isSelected: isSelected,
                isGenerated: entry.isGenerated,
                isUnsaved: isSelected && viewModel.isDirty.value,
            )
        }
        .buttonStyle(.plain)
    }
}

private struct LibraryRow: View {
    let title: String
    let subtitle: String
    let size: String
    let moves: Int?
    let interest: Int?
    let isSelected: Bool
    let isGenerated: Bool
    let isUnsaved: Bool

    var body: some View {
        HStack(spacing: .s) {
            VStack(alignment: .leading, spacing: .xxs) {
                HStack(spacing: .xs) {
                    if isUnsaved {
                        Circle().fill(DesignTokens.warning).frame(width: 6, height: 6)
                    }
                    Text(title).textStyle(.heading).lineLimit(1)
                    if isGenerated {
                        Image(systemSymbol: .wandAndSparkles)
                            .font(TextStyle.caption.font)
                            .foregroundStyle(DesignTokens.accent)
                    }
                }
                Text(subtitle).textStyle(.mono).lineLimit(1)
            }
            Spacer(minLength: .xs)
            VStack(alignment: .trailing, spacing: .xxs) {
                Text(size).textStyle(.caption)
                if let moves {
                    Text("\(moves) moves").textStyle(.callout, color: DesignTokens.primaryText)
                } else {
                    Text("unsolved").textStyle(.caption, color: DesignTokens.error)
                }
                if let interest {
                    HStack(spacing: .xxs) {
                        Image(systemSymbol: .sparkles).font(TextStyle.caption.font)
                        Text("\(interest)").textStyle(.caption, color: DesignTokens.accent)
                    }
                    .foregroundStyle(DesignTokens.accent)
                }
            }
        }
        .padding(.horizontal, .m)
        .padding(.vertical, .s)
        .background(isSelected ? DesignTokens.accentSoft : Color.clear, in: .rect(cornerRadius: Radius.control))
        .contentShape(.rect)
    }
}
