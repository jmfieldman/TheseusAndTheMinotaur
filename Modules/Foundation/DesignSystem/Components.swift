//
//  Components.swift
//  Copyright © 2026 Theseus.
//

import SFSafeSymbols
import SwiftUI

/// A titled, rounded panel: the editor's basic container.
public struct Panel<Content: View, Accessory: View>: View {
    let title: String
    let accessory: Accessory
    let content: Content

    public init(_ title: String, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: .m) {
            HStack(spacing: .s) {
                Text(title).textStyle(.label)
                Spacer(minLength: .s)
                accessory
            }
            content
        }
        .padding(.l)
        .background(DesignTokens.panelBackground, in: .rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(DesignTokens.separator, lineWidth: 1))
    }
}

public extension Panel where Accessory == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(title, accessory: { EmptyView() }, content: content)
    }
}

/// A big number with a caption, for solver statistics.
public struct StatTile: View {
    let value: String
    let caption: String
    let tint: Color?

    public init(_ value: String, caption: String, tint: Color? = nil) {
        self.value = value
        self.caption = caption
        self.tint = tint
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: .xxs) {
            Text(value).textStyle(.metric, color: tint)
            Text(caption).textStyle(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, .m)
        .padding(.vertical, .s)
        .background(DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
    }
}

/// A compact icon button with an optional label, for toolbars.
public struct ToolButton: View {
    let title: String
    let symbol: SFSymbol
    let isSelected: Bool
    let tint: Color
    let action: () -> Void

    public init(_ title: String, symbol: SFSymbol, isSelected: Bool = false, tint: Color = DesignTokens.accent, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isSelected = isSelected
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: .xs) {
                Image(systemSymbol: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title).textStyle(.callout, color: isSelected ? DesignTokens.primaryText : DesignTokens.secondaryText)
            }
            .padding(.horizontal, .s)
            .frame(height: ControlHeight.compact)
            .foregroundStyle(isSelected ? tint : DesignTokens.secondaryText)
            .background(isSelected ? tint.opacity(0.18) : DesignTokens.raisedBackground, in: .rect(cornerRadius: Radius.control))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(isSelected ? tint.opacity(0.6) : .clear, lineWidth: 1))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The primary call-to-action button.
public struct ProminentButton: View {
    let title: String
    let symbol: SFSymbol
    let tint: Color
    let action: () -> Void

    public init(_ title: String, symbol: SFSymbol, tint: Color = DesignTokens.accent, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label {
                Text(title).font(TextStyle.heading.font)
            } icon: {
                Image(systemSymbol: symbol)
            }
            .padding(.horizontal, .m)
            .frame(height: ControlHeight.standard)
            .foregroundStyle(.white)
            .background(tint, in: .rect(cornerRadius: Radius.control))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Lays its children out left to right, wrapping onto new rows when the
/// width runs out (like text). Rows are top-aligned.
public struct FlowLayout: Layout {
    let spacing: CGFloat
    let rowSpacing: CGFloat

    public init(spacing: CGFloat = .m, rowSpacing: CGFloat = .m) {
        self.spacing = spacing
        self.rowSpacing = rowSpacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout Void) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + rowSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty, needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty {
            rows.append(row)
        }
        return rows
    }
}
