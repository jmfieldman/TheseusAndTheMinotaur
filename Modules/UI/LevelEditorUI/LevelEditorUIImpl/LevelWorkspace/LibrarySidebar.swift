//
//  LibrarySidebar.swift
//  Copyright © 2026 Theseus.
//

import DesignSystem
import LevelLibraryManager
import SFSafeSymbols
import SwiftUI

/// The level library: every saved level, plus the unsaved draft. Levels in
/// subfolders of `Levels/` sit under collapsible folder headers.
struct LibrarySidebar: View {
    let viewModel: LevelWorkspaceViewModel

    /// Collapsed folder paths, newline-separated (kept between launches).
    @AppStorage("library.collapsedFolders") private var collapsedStorage = ""
    @State private var isNamingFolder = false
    @State private var newFolderName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(DesignTokens.separator)
            ScrollView {
                LazyVStack(spacing: .xs) {
                    if !viewModel.isSavedInLibrary.value {
                        draftRow
                    }
                    ForEach(entries(in: "")) { entry in
                        row(entry)
                    }
                    ForEach(viewModel.folders.value, id: \.self) { folder in
                        if isVisible(folder) {
                            folderHeader(folder)
                            if !isCollapsed(folder) {
                                ForEach(entries(in: folder)) { entry in
                                    row(entry)
                                        .padding(.leading, indent(folder) + .m)
                                }
                            }
                        }
                    }
                    if viewModel.entries.value.isEmpty, viewModel.folders.value.isEmpty {
                        Text("No saved levels yet. Design one and press Save.")
                            .textStyle(.callout)
                            .padding(.m)
                    }
                }
                .padding(.s)
            }
        }
        .background(DesignTokens.panelBackground)
        .alert("New Folder", isPresented: $isNamingFolder) {
            TextField("Name", text: $newFolderName)
            Button("Create") {
                viewModel.createFolderTask.fire(newFolderName)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A subfolder of Levels/, for a biome or any other grouping. Use / for a folder inside another.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: .s) {
            HStack {
                VStack(alignment: .leading, spacing: .xxs) {
                    Text("Theseus").textStyle(.title)
                    Text("Level Editor").textStyle(.label)
                }
                Spacer()
                Button {
                    newFolderName = ""
                    isNamingFolder = true
                } label: {
                    Image(systemSymbol: .folderBadgePlus)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.secondaryText)
                        .frame(width: ControlHeight.compact, height: ControlHeight.compact)
                        .background(DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("New folder")
                .accessibilityLabel("New folder")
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
        let folder = viewModel.draftFolder.value
        return LibraryRow(
            title: draft.name.isEmpty ? draft.id : draft.name,
            subtitle: folder.isEmpty ? "Unsaved · \(draft.id)" : "Unsaved · \(folder)/\(draft.id)",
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
        .contextMenu {
            Menu("Move To") {
                if !entry.folder.isEmpty {
                    Button("Top Level") {
                        viewModel.moveLevelTask.fire(LevelMove(id: entry.id, folder: ""))
                    }
                }
                ForEach(viewModel.folders.value.filter { $0 != entry.folder }, id: \.self) { folder in
                    Button(folder) {
                        viewModel.moveLevelTask.fire(LevelMove(id: entry.id, folder: folder))
                    }
                }
            }
            .disabled(viewModel.folders.value.isEmpty)
        }
    }

    // MARK: Folders

    private func folderHeader(_ folder: String) -> some View {
        let collapsed = isCollapsed(folder)
        let count = entries(in: folder).count
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                setCollapsed(folder, !collapsed)
            }
        } label: {
            HStack(spacing: .s) {
                Image(systemSymbol: .chevronRight)
                    .font(TextStyle.caption.font.weight(.semibold))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .frame(width: 12)
                Image(systemSymbol: collapsed ? .folderFill : .folder)
                    .font(TextStyle.callout.font)
                    .foregroundStyle(DesignTokens.accent)
                Text(name(of: folder)).textStyle(.heading).lineLimit(1)
                Spacer(minLength: .xs)
                Text("\(count)").textStyle(.caption)
            }
            .padding(.horizontal, .m)
            .padding(.vertical, .s)
            .padding(.leading, indent(folder))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("New Level Here") {
                viewModel.newLevelInFolderTask.fire(folder)
            }
        }
    }

    private func entries(in folder: String) -> [LevelEntry] {
        viewModel.entries.value.filter { $0.folder == folder }
    }

    private var collapsed: Set<String> {
        Set(collapsedStorage.split(separator: "\n").map(String.init))
    }

    private func isCollapsed(_ folder: String) -> Bool {
        collapsed.contains(folder)
    }

    private func setCollapsed(_ folder: String, _ isCollapsed: Bool) {
        var folders = collapsed
        if isCollapsed {
            folders.insert(folder)
        } else {
            folders.remove(folder)
        }
        collapsedStorage = folders.sorted().joined(separator: "\n")
    }

    /// A nested folder shows only while every folder above it is open.
    private func isVisible(_ folder: String) -> Bool {
        var path = folder
        while let slash = path.lastIndex(of: "/") {
            path = String(path[..<slash])
            if isCollapsed(path) {
                return false
            }
        }
        return true
    }

    private func name(of folder: String) -> String {
        folder.split(separator: "/").last.map(String.init) ?? folder
    }

    private func indent(_ folder: String) -> CGFloat {
        CGFloat(folder.count { $0 == "/" }) * 16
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
