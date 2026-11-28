//
//  ResearchParityTests.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import LevelModelTestHelpers
import Testing
@testable import VoxelBoard

/// Checks the Swift props and biome hooks against the research JavaScript
/// (`research/voxel-art/site/p3-props.js`, `p3-biomes.js`) voxel for voxel.
/// The reference checksums come from running the same calls under Node: an
/// FNV-1a hash over every solid cell's index, color and glow. Animation
/// channels aren't part of the research, so they aren't hashed, and pieces
/// (gears, orbs, clouds) are drawn back into the board first.
private enum Reference {
    static let props: [String: UInt32] = [
        "tree": 0x5521_CEB7,
        "pine": 0xCA55_5257,
        "olive": 0x408B_A1A8,
        "cypress": 0xE4BB_BDCF,
        "palm": 0x57A4_FE89,
        "deadTree": 0x1211_9BE0,
        "stump": 0x3788_3269,
        "fern": 0xACED_60F7,
        "mushroom": 0x8A63_2BC9,
        "shard": 0x8298_7657,
        "gear": 0x1024_4777,
        "gearZ": 0x9B66_BFE9,
        "crate": 0x6F09_7353,
        "barrel": 0x9CE4_7886,
        "hullRibs": 0x8E5E_7B69,
        "reeds": 0x455D_22FB,
        "lily": 0x439C_A3CE,
        "stalagmite": 0x1974_30FC,
        "cloud": 0xCB90_D23E,
        "banner": 0x9EC6_8FC8,
        "pipes": 0xA30D_08EF,
        "anvil": 0x3B24_9C4E,
        "basaltCols": 0x10A3_3E26,
        "vent": 0xA004_B757,
        "flowers": 0x6B2B_1E4F,
        "fireBowl": 0x6764_FFCE,
        "boat": 0xFE85_20A7,
        "anchor": 0x38BA_5C4E,
        "mast": 0xAA52_9248,
        "shells": 0xBF59_E2EF,
        "netPost": 0x2BCB_594F,
        "well": 0x3399_11F2,
        "obelisk": 0x884B_377F,
        "bench": 0xBD33_BA18,
        "urns": 0xA8E1_720D,
        "arch": 0x5932_E906,
        "log": 0xE926_2F0A,
        "boulder": 0x2CBE_49BD,
        "berryBush": 0x7CC7_0BD0,
        "fairyRing": 0xC943_B056,
        "steppingStones": 0x9A9D_C07C,
        "capital": 0xABC9_3BE1,
        "lotus": 0x0155_2886,
        "magmaRock": 0x1E87_F122,
        "sulfur": 0xC0D0_8EF5,
        "ashMound": 0x99A6_A785,
        "geyser": 0x60CB_B6C1,
        "frozenTree": 0xAFEF_A86A,
        "icicleRock": 0x8EEB_DA2F,
        "drift": 0xF8D6_D61E,
        "furnace": 0x52D0_88D6,
        "workbench": 0x0E9E_5CFE,
        "hoist": 0x6797_83BB,
        "gearPile": 0x5443_AEC9,
        "fountain": 0x68FE_2C47,
        "hedge": 0xFE4C_FBE3,
        "pediment": 0x01A9_9DC0,
        "vase": 0x9B6D_362D,
        "wisps": 0x13E7_1BBD,
        "blackTree": 0x6334_C847,
        "chainPost": 0x0AED_944E,
        "spikeFence": 0x5013_D952,
        "cage": 0xAB43_5807,
        "bloodBasin": 0x1BD7_A8A0,
        "hornTotem": 0x3A23_9401,
        "islet": 0xE80F_8CAD,
        "sundial": 0xFD8E_6628,
    ]

    /// Terrain, then the four lamps, then decorations, on a bare 6×6 board
    /// (seed 4242, doors west and east on row 3).
    static let biomes: [String: (terrain: UInt32, lamps: UInt32, decor: UInt32, lights: Int)] = [
        "shore": (0x9B16_222C, 0x25D0_DDDA, 0xDEEC_ECBB, 4),
        "stone": (0xA799_E98D, 0xCC78_5192, 0xE1FE_42EB, 4),
        "forest": (0xC107_A0B8, 0xBC13_CE44, 0x3C2E_9695, 4),
        "temple": (0x78D4_D8B2, 0xC473_A416, 0x0A3C_902A, 4),
        "volcano": (0x5CA1_0CC9, 0x1939_A49E, 0xB19D_2ED1, 4),
        "frozen": (0x447D_4FD0, 0x179F_E169, 0x1BC6_D081, 4),
        "workshop": (0xDC42_5E1B, 0x1500_159C, 0xEA71_7368, 4),
        "marble": (0xF738_D26C, 0x0813_8803, 0x73A9_C70F, 4),
        "underworld": (0xCBD3_EE4D, 0x56ED_891C, 0x3A1D_AC24, 4),
        "sky": (0x1337_C491, 0x8FC2_F7C1, 0x4D2B_D8C7, 4),
        "sanctum": (0x773F_7AF0, 0x3B85_BD66, 0xD394_DE76, 4),
    ]
}

private func checksum(_ v: VoxelVolume) -> UInt32 {
    var h: UInt32 = 2_166_136_261
    func mix(_ value: Int) {
        h = (h ^ UInt32(truncatingIfNeeded: value)) &* 16_777_619
    }
    for (i, cell) in v.cells.enumerated() where cell != 0 {
        mix(i)
        mix(VoxelVolume.color(of: cell))
        mix(Int(VoxelVolume.glow(of: cell).rawValue))
    }
    return h
}

/// The board with every piece drawn back in.
private func merged(_ ctx: BuildContext) -> VoxelVolume {
    var v = ctx.vol
    for piece in ctx.pieces {
        let p = piece.volume
        for y in 0 ..< p.sizeY {
            for z in 0 ..< p.sizeZ {
                for x in 0 ..< p.sizeX where p.cells[p.localIndex(x, y, z)] != 0 {
                    v.setCell(x + p.origin.x, y + p.origin.y, z + p.origin.z, p.cells[p.localIndex(x, y, z)])
                }
            }
        }
    }
    return v
}

private let props: [String: @Sendable (inout VoxelVolume) -> Void] = [
    "tree": { Props.tree(&$0, 32, 32, 10, fruit: 0xD8342C) },
    "pine": { Props.pine(&$0, 32, 32, 10, snow: true) },
    "olive": { Props.olive(&$0, 32, 32, 10) },
    "cypress": { Props.cypress(&$0, 32, 32, 10) },
    "palm": { Props.palm(&$0, 32, 32, 10, lean: [1, -0.6]) },
    "deadTree": { Props.deadTree(&$0, 32, 32, 10) },
    "stump": { Props.stump(&$0, 32, 32, 10) },
    "fern": { Props.fern(&$0, 32, 32, 10) },
    "mushroom": { Props.mushroom(&$0, 32, 32, 10, glow: true, glowCol: 0x6FE3EF) },
    "shard": { Props.shard(&$0, 32, 32, 10, tilt: [0.2, -0.1], em: .bright, emEdgeOnly: true) },
    "gear": { Props.gear(&$0, 32, 20, 32, rot: 0.4) },
    "gearZ": { Props.gear(&$0, 32, 20, 32, R: 8, teeth: 14, axis: "z") },
    "crate": { Props.crate(&$0, 28, 28, 10) },
    "barrel": { Props.barrel(&$0, 32, 32, 10) },
    "hullRibs": { Props.hullRibs(&$0, 32, 26, 10) },
    "reeds": { Props.reeds(&$0, 32, 32, 10) },
    "lily": { Props.lily(&$0, 32, 11, 32, flower: true) },
    "stalagmite": { Props.stalagmite(&$0, 32, 32, 10) },
    "cloud": { Props.cloud(&$0, 32, 30, 32) },
    "banner": { Props.banner(&$0, 32, 32, 10) },
    "pipes": { Props.pipes(&$0, 26, 32, 10) },
    "anvil": { Props.anvil(&$0, 32, 32, 10) },
    "basaltCols": { Props.basaltCols(&$0, 32, 32, 10) },
    "vent": { Props.vent(&$0, 32, 32, 10) },
    "flowers": { Props.flowers(&$0, 32, 32, 10) },
    "fireBowl": { Props.fireBowl(&$0, 32, 32, 11) },
    "boat": { Props.boat(&$0, 32, 32, 10, broken: true, oar: true) },
    "anchor": { Props.anchor(&$0, 32, 32, 10) },
    "mast": { Props.mast(&$0, 32, 32, 10) },
    "shells": { Props.shells(&$0, 32, 32, 10) },
    "netPost": { Props.netPost(&$0, 32, 32, 10) },
    "well": { Props.well(&$0, 32, 32, 10) },
    "obelisk": { Props.obelisk(&$0, 32, 32, 10, rune: 0xFF2A10) },
    "bench": { Props.bench(&$0, 32, 32, 10) },
    "urns": { Props.urns(&$0, 32, 32, 10) },
    "arch": { Props.arch(&$0, 32, 32, 10, broken: true) },
    "log": { Props.log(&$0, 32, 32, 10) },
    "boulder": { Props.boulder(&$0, 32, 32, 10, top: 0xF2F6FC) },
    "berryBush": { Props.berryBush(&$0, 32, 32, 10) },
    "fairyRing": { Props.fairyRing(&$0, 32, 32, 10) },
    "steppingStones": { Props.steppingStones(&$0, 32, 32, 10) },
    "capital": { Props.capital(&$0, 32, 32, 10) },
    "lotus": { Props.lotus(&$0, 32, 32, 10) },
    "magmaRock": { Props.magmaRock(&$0, 32, 32, 10) },
    "sulfur": { Props.sulfur(&$0, 32, 32, 10) },
    "ashMound": { Props.ashMound(&$0, 32, 32, 10) },
    "geyser": { Props.geyser(&$0, 32, 32, 10) },
    "frozenTree": { Props.frozenTree(&$0, 32, 32, 10) },
    "icicleRock": { Props.icicleRock(&$0, 32, 32, 10) },
    "drift": { Props.drift(&$0, 32, 32, 10) },
    "furnace": { Props.furnace(&$0, 32, 32, 10) },
    "workbench": { Props.workbench(&$0, 32, 32, 10) },
    "hoist": { Props.hoist(&$0, 32, 32, 10) },
    "gearPile": { Props.gearPile(&$0, 32, 32, 10) },
    "fountain": { Props.fountain(&$0, 32, 32, 10) },
    "hedge": { Props.hedge(&$0, 32, 32, 10) },
    "pediment": { Props.pediment(&$0, 32, 32, 10) },
    "vase": { Props.vase(&$0, 32, 32, 10) },
    "wisps": { Props.wisps(&$0, 32, 32, 10) },
    "blackTree": { Props.blackTree(&$0, 32, 32, 10) },
    "chainPost": { Props.chainPost(&$0, 32, 32, 10) },
    "spikeFence": { Props.spikeFence(&$0, 32, 32, 10) },
    "cage": { Props.cage(&$0, 32, 32, 10) },
    "bloodBasin": { Props.bloodBasin(&$0, 32, 32, 10) },
    "hornTotem": { Props.hornTotem(&$0, 32, 32, 10) },
    "islet": { Props.islet(&$0, 32, 30, 32, tree: true) },
    "sundial": { Props.sundial(&$0, 32, 32, 10) },
]

private let board = Level.ascii([
    "+-+-+-+-+-+-+",
    "|           |",
    "+ + + + + + +",
    "|           |",
    "+ + + + + + +",
    "|           |",
    "+ + + + + + +",
    "|T         E|",
    "+ + + + + + +",
    "|           |",
    "+ + + + + + +",
    "|          M|",
    "+-+-+-+-+-+-+",
], id: "parity", entranceSide: .west, exitSide: .east)

struct ResearchParityTests {
    @Test(arguments: Reference.props.keys.sorted())
    func propMatchesTheResearch(name: String) throws {
        var v = VoxelVolume(64, 64, 64)
        v.box(0, 0, 0, 64, 11, 64) { x, y, z in 0x404040 + ((x * 7 + z * 3 + y) & 15) }
        let build = try #require(props[name])
        build(&v)
        #expect(checksum(v) == Reference.props[name])
    }

    @Test(arguments: BiomeCatalog.all.map(\.id))
    func biomeHooksMatchTheResearch(id: String) throws {
        let biome = try #require(BiomeCatalog.biome(id: id))
        let expected = try #require(Reference.biomes[id])
        let m = VoxelScale.margin
        let ctx = BuildContext(plan: BoardPlan(level: board), biome: biome, seed: 4242, margins: (m, m, m, m))
        biome.terrain(ctx)
        #expect(checksum(merged(ctx)) == expected.terrain)
        for spot in ctx.lampSpots {
            biome.lamp(ctx, x: spot.x, z: spot.z)
        }
        #expect(checksum(merged(ctx)) == expected.lamps)
        biome.decorate(ctx)
        #expect(checksum(merged(ctx)) == expected.decor)
        #expect(ctx.lights.count == expected.lights)
    }
}
