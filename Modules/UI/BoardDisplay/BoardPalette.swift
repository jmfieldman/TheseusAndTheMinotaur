//
//  BoardPalette.swift
//  Copyright © 2026 Theseus.
//

import SwiftUI

/// The board's colors, following the art direction (`docs/design/art-direction.md`):
/// warm stone checker floor, pale walls that read the same everywhere,
/// blue Theseus, red Minotaur with white horns, a golden exit.
public enum BoardPalette {
    static let slab = Color(red: 0.23, green: 0.21, blue: 0.18)
    static let slabEdge = Color(red: 0.16, green: 0.15, blue: 0.13)
    static let floorLight = Color(red: 0.86, green: 0.81, blue: 0.71)
    static let floorDark = Color(red: 0.80, green: 0.74, blue: 0.63)
    static let grout = Color(red: 0.70, green: 0.64, blue: 0.54)
    static let wall = Color(red: 0.96, green: 0.93, blue: 0.86)
    static let wallOutline = Color(red: 0.55, green: 0.49, blue: 0.40)
    static let wallShadow = Color.black.opacity(0.28)
    static let lockBrass = Color(red: 0.80, green: 0.58, blue: 0.18)
    static let lockOpen = Color(red: 0.18, green: 0.66, blue: 0.60)
    static let exitGlow = Color(red: 1.00, green: 0.80, blue: 0.35)
    static let entranceTint = Color(red: 0.45, green: 0.68, blue: 0.95)
    static let theseusTop = Color(red: 0.36, green: 0.69, blue: 0.99)
    static let theseusSide = Color(red: 0.18, green: 0.45, blue: 0.78)
    static let minotaurTop = Color(red: 0.93, green: 0.22, blue: 0.20)
    static let minotaurSide = Color(red: 0.62, green: 0.09, blue: 0.09)
    static let horn = Color(red: 0.98, green: 0.96, blue: 0.92)
    static let theseusPath = Color(red: 0.25, green: 0.56, blue: 0.92)
    static let minotaurPath = Color(red: 0.85, green: 0.20, blue: 0.18)
    static let hint = Color(red: 0.22, green: 0.70, blue: 0.40)
    static let highlight = Color(red: 0.96, green: 0.65, blue: 0.24)
    static let actorShadow = Color.black.opacity(0.30)
    static let spikePlate = Color(red: 0.42, green: 0.40, blue: 0.38)
    static let spikePlateEdge = Color(red: 0.27, green: 0.25, blue: 0.23)
    static let spikeHole = Color(red: 0.16, green: 0.15, blue: 0.14)
    static let spikeMetal = Color(red: 0.82, green: 0.84, blue: 0.88)
    static let spikeMetalShade = Color(red: 0.50, green: 0.53, blue: 0.58)
    static let spikeWarning = Color(red: 0.95, green: 0.55, blue: 0.15)
    static let plateStone = Color(red: 0.74, green: 0.70, blue: 0.64)
    /// Medusa: an emerald serpent green, her stone medallion and gaze.
    static let medusa = Color(red: 0.20, green: 0.55, blue: 0.42)
    static let medusaStone = Color(red: 0.62, green: 0.63, blue: 0.58)
    static let medusaEye = Color(red: 0.98, green: 0.84, blue: 0.30)
    static let stoneTop = Color(red: 0.66, green: 0.66, blue: 0.63)
    static let stoneSide = Color(red: 0.44, green: 0.44, blue: 0.42)
    static let chasm = Color(red: 0.07, green: 0.06, blue: 0.08)
    static let chasmRim = Color(red: 0.30, green: 0.26, blue: 0.22)
    static let crumble = Color(red: 0.74, green: 0.62, blue: 0.46)
    static let crumbleCrack = Color(red: 0.42, green: 0.33, blue: 0.24)
    static let ice = Color(red: 0.78, green: 0.91, blue: 0.98)
    static let iceShine = Color(red: 0.96, green: 0.99, blue: 1.00)
    static let belt = Color(red: 0.25, green: 0.25, blue: 0.28)
    static let beltArrow = Color(red: 0.98, green: 0.78, blue: 0.22)
    static let portal = Color(red: 0.55, green: 0.32, blue: 0.95)
    static let gate = Color(red: 0.72, green: 0.48, blue: 0.20)
    static let groove = Color(red: 0.36, green: 0.31, blue: 0.26)
    static let crate = Color(red: 0.62, green: 0.42, blue: 0.22)
    static let crateEdge = Color(red: 0.38, green: 0.24, blue: 0.11)
    static let brass = Color(red: 0.83, green: 0.66, blue: 0.27)
    static let rotor = Color(red: 0.55, green: 0.58, blue: 0.62)
    static let floorPlatform = Color(red: 0.58, green: 0.48, blue: 0.36)
    static let selection = Color(red: 0.98, green: 0.45, blue: 0.10)
    /// Toggle groups share one of these tints (distinct from weight plates).
    static let toggleTints: [Color] = [
        Color(red: 0.05, green: 0.62, blue: 0.86),
        Color(red: 0.90, green: 0.25, blue: 0.40),
        Color(red: 0.45, green: 0.75, blue: 0.20),
        Color(red: 0.95, green: 0.55, blue: 0.05),
    ]

    static func toggleTint(_ index: Int) -> Color {
        toggleTints[index % toggleTints.count]
    }

    /// Weight plates and their linked edges share one of these tints, by
    /// plate order. Kept clear of Theseus blue, Minotaur red, exit gold and
    /// hint green.
    static let plateTints: [Color] = [
        Color(red: 0.56, green: 0.36, blue: 0.80),
        Color(red: 0.10, green: 0.60, blue: 0.64),
        Color(red: 0.86, green: 0.34, blue: 0.62),
        Color(red: 0.52, green: 0.60, blue: 0.16),
        Color(red: 0.78, green: 0.42, blue: 0.18),
        Color(red: 0.32, green: 0.42, blue: 0.82),
    ]

    static func plateTint(_ index: Int) -> Color {
        plateTints[index % plateTints.count]
    }
}
