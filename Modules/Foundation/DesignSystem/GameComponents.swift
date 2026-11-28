//
//  GameComponents.swift
//  Copyright © 2026 Theseus.
//

import SFSafeSymbols
import SwiftUI

// The game's look for controls floating over the voxel world: frosted
// panels with a dark tint, gold for the main action.

public enum GameStyle {
    public static let background = Color(red: 0.13, green: 0.16, blue: 0.12)
    public static let text = Color(red: 0.96, green: 0.94, blue: 0.88)
    public static let secondaryText = Color(red: 0.72, green: 0.72, blue: 0.64)
    public static let accent = Color(red: 0.95, green: 0.76, blue: 0.31)
    /// A dark tint over the panels' frosted glass, so they read over any biome.
    public static let tint = Color.black.opacity(0.32)
}

/// A full-width game button: frosted, or gold when `prominent`.
public struct GameButton: View {
    let title: String
    let symbol: SFSymbol
    let prominent: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    public init(_ title: String, symbol: SFSymbol, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.prominent = prominent
        self.action = action
    }

    public var body: some View {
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

/// Shrinks a little while pressed. On Apple TV, the focused button grows
/// and gets a white outline (the remote's cursor).
public struct PressScaleStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        PressScaleBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct PressScaleBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        label
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white, lineWidth: 3)
                }
            }
            .scaleEffect(isPressed ? 0.93 : isFocused ? 1.08 : 1)
            .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: 12, y: 6)
            .animation(.easeOut(duration: 0.1), value: isPressed)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}
