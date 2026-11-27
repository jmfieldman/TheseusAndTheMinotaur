//
//  BoardPalette.swift
//  Copyright © 2026 Theseus.
//

import UIKit

/// Scene colors. Gameplay elements keep functional colors in every biome
/// and style: blue Theseus, red Minotaur with white horns, pale walls, a
/// yellow exit (`docs/design/art-direction.md#Consistent rules across both`).
/// The floor and surroundings are a neutral placeholder until biomes arrive.
enum BoardPalette {
    static let ground = UIColor(rgb: 0x34402F)
    static let slab = UIColor(rgb: 0x5E5444)
    static let floorLight = UIColor(rgb: 0xC2B392)
    static let floorDark = UIColor(rgb: 0xB3A27F)
    static let wall = UIColor(rgb: 0xFBF8F1)
    static let post = UIColor(rgb: 0xEFE9DC)
    static let linkedWall = UIColor(rgb: 0xB592E6)
    static let entrance = UIColor(rgb: 0x3B3128)
    static let exit = UIColor(rgb: 0xF2C14E)
    static let exitTile = UIColor(rgb: 0xE9C866)
    static let theseus = UIColor(rgb: 0x3F8FE0)
    static let theseusStone = UIColor(rgb: 0x9A9A94)
    static let theseusHurt = UIColor(rgb: 0x9C2F3A)
    static let minotaur = UIColor(rgb: 0xD8322E)
    static let horn = UIColor(rgb: 0xFBF8F0)
    static let spikeBase = UIColor(rgb: 0x6F6A62)
    static let spike = UIColor(rgb: 0xC3C7CF)
    static let plate = UIColor(rgb: 0x8F5CCC)
    static let medusa = UIColor(rgb: 0x338C6B)
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1,
        )
    }
}
