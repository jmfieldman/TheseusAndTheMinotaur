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
}
