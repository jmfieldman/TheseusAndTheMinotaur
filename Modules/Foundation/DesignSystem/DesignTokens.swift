//
//  DesignTokens.swift
//  Copyright © 2026 Theseus.
//

import SwiftUI
import UIKit

private extension Color {
    /// A color that follows the system appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha,
        )
    }
}

/// Purpose-named colors. Screens use these and never a raw color, so a
/// palette change happens here once.
public enum DesignTokens {
    // Surfaces
    public static let windowBackground = Color(light: 0xE9E5DC, dark: 0x16181D)
    public static let panelBackground = Color(light: 0xF6F3EC, dark: 0x1F2229)
    public static let raisedBackground = Color(light: 0xFFFFFF, dark: 0x292D36)
    public static let insetBackground = Color(light: 0xE3DED3, dark: 0x15171C)
    public static let separator = Color(light: 0xD3CCBE, dark: 0x343944)

    // Text
    public static let primaryText = Color(light: 0x2B2722, dark: 0xECE8DF)
    public static let secondaryText = Color(light: 0x6E665A, dark: 0x9CA0A8)
    public static let tertiaryText = Color(light: 0x9C9486, dark: 0x6B707A)

    // Accents
    public static let accent = Color(light: 0xC07A1E, dark: 0xF0A53C)
    public static let accentSoft = Color(light: 0xF3DFBF, dark: 0x4A3A22)
    public static let theseus = Color(light: 0x3F8FE0, dark: 0x50A8FB)
    public static let minotaur = Color(light: 0xD8322E, dark: 0xEF4A44)
    /// Weight plates (the first plate tint on the board).
    public static let plate = Color(light: 0x8F5CCC, dark: 0xB38AF0)
    /// Medusa faces and their gaze.
    public static let medusa = Color(light: 0x338C6B, dark: 0x4FC497)
    /// The newer mechanics (pits, belts, portals, toggles, gates, boxes, clockwork).
    public static let mechanism = Color(light: 0x5E6B7A, dark: 0x9AA8B8)
    public static let toggle = Color(light: 0x0B9ED9, dark: 0x3CBDF0)
    public static let portal = Color(light: 0x8C52F2, dark: 0xAE85F7)
    public static let positive = Color(light: 0x3E9A5B, dark: 0x5CC77D)
    public static let warning = Color(light: 0xC9821B, dark: 0xF2B248)
    public static let error = Color(light: 0xC23A33, dark: 0xF06A60)

    /// Soft drop shadow for raised surfaces.
    public static let shadow = Color.black.opacity(0.18)
}

/// Corner radii.
public enum Radius {
    public static let control: CGFloat = 8
    public static let panel: CGFloat = 14
    public static let board: CGFloat = 18
}

/// Control heights.
public enum ControlHeight {
    public static let compact: CGFloat = 28
    public static let standard: CGFloat = 34
}
