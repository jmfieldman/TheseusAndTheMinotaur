//
//  TextStyle.swift
//  Copyright © 2026 Theseus.
//

import SwiftUI

/// Named text styles. Apply with `.textStyle(_:color:)`, which sets font and
/// color together.
public enum TextStyle: Sendable {
    case title
    case heading
    case body
    case callout
    case caption
    case label
    case metric
    case mono

    public var font: Font {
        switch self {
        case .title: .system(size: 20, weight: .bold, design: .rounded)
        case .heading: .system(size: 13, weight: .semibold, design: .rounded)
        case .body: .system(size: 13)
        case .callout: .system(size: 12)
        case .caption: .system(size: 11)
        case .label: .system(size: 10, weight: .semibold).smallCaps()
        case .metric: .system(size: 22, weight: .semibold, design: .rounded).monospacedDigit()
        case .mono: .system(size: 11, design: .monospaced)
        }
    }

    var defaultColor: Color {
        switch self {
        case .title, .heading, .body, .metric: DesignTokens.primaryText
        case .callout, .label, .mono: DesignTokens.secondaryText
        case .caption: DesignTokens.tertiaryText
        }
    }
}

public extension View {
    func textStyle(_ style: TextStyle, color: Color? = nil) -> some View {
        font(style.font).foregroundStyle(color ?? style.defaultColor)
    }
}
