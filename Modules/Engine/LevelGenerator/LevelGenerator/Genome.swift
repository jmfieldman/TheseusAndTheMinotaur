//
//  Genome.swift
//  Copyright © 2026 Theseus.
//

/// One generator-managed weight plate: its compact tile and the soft edges
/// it links (indices into the problem's soft edges, whose genome bits hold
/// each link's rest state: wall = door, open = gate).
struct PlateGene: Sendable {
    static let maxLinks = 4

    var tile: UInt8 = 0
    var linkCount: UInt8 = 0
    var links: InlineArray<4, UInt16> = InlineArray(repeating: 0)

    func linksEqual(_ other: PlateGene) -> Bool {
        guard linkCount == other.linkCount else {
            return false
        }

        for index in 0 ..< Int(linkCount) where !other.hasLink(links[index]) {
            return false
        }
        return true
    }

    func hasLink(_ edge: UInt16) -> Bool {
        for index in 0 ..< Int(linkCount) where links[index] == edge {
            return true
        }
        return false
    }

    mutating func addLink(_ edge: UInt16) {
        guard Int(linkCount) < Self.maxLinks, !hasLink(edge) else {
            return
        }

        links[Int(linkCount)] = edge
        linkCount += 1
    }

    mutating func removeLink(at index: Int) {
        let last = Int(linkCount) - 1
        links[index] = links[last]
        linkCount -= 1
    }
}

/// The generator's view of a level: one bit per *soft* interior edge (set =
/// wall), followed by one bit per tile where the generator may place a
/// spike, plus up to ``maxPlates`` generator-managed weight plates. Locked
/// edges and tiles never appear here. A 16×16 board has 480 interior edges
/// and 256 tiles, so twelve words always suffice and the genome lives
/// inline, with no heap allocation.
/// A generated tile mechanic (`TileGene`'s kind).
/// Pits are designer-placed only (decided 2026-11-27).
enum TileGeneKind: UInt32, CaseIterable, Sendable {
    case crumbling
    case ice
    case conveyor
    case teleporter
}

/// A generated tile mechanic packed in 32 bits: tile (8), kind (4), and a
/// parameter (8): a conveyor's direction or a teleporter's partner tile.
struct TileGene: Sendable, Equatable {
    var raw: UInt32 = 0

    init(tile: Int, kind: TileGeneKind, parameter: Int = 0) {
        self.raw = UInt32(tile & 0xFF) | kind.rawValue << 8 | UInt32(parameter & 0xFF) << 12
    }

    init() {}

    var tile: Int {
        Int(raw & 0xFF)
    }

    var kind: TileGeneKind {
        TileGeneKind(rawValue: (raw >> 8) & 0xF) ?? .crumbling
    }

    var parameter: Int {
        Int((raw >> 12) & 0xFF)
    }
}

struct Genome: Sendable {
    static let wordCount = 12
    static let maxBits = 64 * wordCount
    static let maxPlates = 8

    var words: InlineArray<12, UInt64>
    var plates: InlineArray<8, PlateGene>
    var plateCount: Int = 0
    /// Generator-managed Medusa faces, as indices into the problem's mounts.
    var medusas: InlineArray<8, UInt16>
    var medusaCount: Int = 0
    /// Generated tile mechanics (crumbling floors, ice, conveyors,
    /// teleporter pairs).
    var tiles: InlineArray<8, TileGene>
    var tileCount: Int = 0

    init() {
        self.words = InlineArray(repeating: 0)
        self.plates = InlineArray(repeating: PlateGene())
        self.medusas = InlineArray(repeating: 0)
        self.tiles = InlineArray(repeating: TileGene())
    }

    func hasTileGene(_ gene: TileGene) -> Bool {
        for slot in 0 ..< tileCount where tiles[slot] == gene {
            return true
        }
        return false
    }

    func hasMedusa(_ mount: UInt16) -> Bool {
        for slot in 0 ..< medusaCount where medusas[slot] == mount {
            return true
        }
        return false
    }

    @inline(__always)
    subscript(bit: Int) -> Bool {
        get {
            words[bit >> 6] & (1 << UInt64(bit & 63)) != 0
        }
        set {
            if newValue {
                words[bit >> 6] |= 1 << UInt64(bit & 63)
            } else {
                words[bit >> 6] &= ~(1 << UInt64(bit & 63))
            }
        }
    }

    @inline(__always)
    mutating func flip(_ bit: Int) {
        words[bit >> 6] ^= 1 << UInt64(bit & 63)
    }

    /// Uniform crossover: each bit from `self` where `mask` is set, else from
    /// `other`. Plates are taken whole, slot by slot, by the mask's first
    /// bits (the plate count from the parent of slot 0); the generator
    /// repairs the result.
    func crossed(with other: Genome, mask: Genome) -> Genome {
        var child = Genome()
        for index in 0 ..< Self.wordCount {
            child.words[index] = (words[index] & mask.words[index]) | (other.words[index] & ~mask.words[index])
        }
        let choice = mask.words[0]
        child.plateCount = choice & 1 != 0 ? plateCount : other.plateCount
        for slot in 0 ..< Self.maxPlates {
            child.plates[slot] = choice & (2 << UInt64(slot)) != 0 ? plates[slot] : other.plates[slot]
        }
        child.medusaCount = choice & (1 << 9) != 0 ? medusaCount : other.medusaCount
        for slot in 0 ..< Self.maxPlates {
            child.medusas[slot] = choice & (1 << UInt64(10 + slot)) != 0 ? medusas[slot] : other.medusas[slot]
        }
        // Tile genes come whole from one parent (pairs and counts stay consistent).
        if choice & (1 << 18) != 0 {
            child.tiles = tiles
            child.tileCount = tileCount
        } else {
            child.tiles = other.tiles
            child.tileCount = other.tileCount
        }
        return child
    }

    func isEqual(to other: Genome) -> Bool {
        for index in 0 ..< Self.wordCount where words[index] != other.words[index] {
            return false
        }
        guard plateCount == other.plateCount else {
            return false
        }

        for slot in 0 ..< plateCount where plates[slot].tile != other.plates[slot].tile || !plates[slot].linksEqual(other.plates[slot]) {
            return false
        }
        guard medusaCount == other.medusaCount else {
            return false
        }

        for slot in 0 ..< medusaCount where !other.hasMedusa(medusas[slot]) {
            return false
        }
        guard tileCount == other.tileCount else {
            return false
        }

        for slot in 0 ..< tileCount where !other.hasTileGene(tiles[slot]) {
            return false
        }
        return true
    }

    /// Number of bits that differ, plus 2 per plate on a different tile and
    /// 1 per differing link.
    func distance(to other: Genome) -> Int {
        var total = 0
        for index in 0 ..< Self.wordCount {
            total += (words[index] ^ other.words[index]).nonzeroBitCount
        }
        for slot in 0 ..< max(plateCount, other.plateCount) {
            guard slot < plateCount, slot < other.plateCount else {
                total += 2
                continue
            }

            let mine = plates[slot]
            let theirs = other.plates[slot]
            if mine.tile != theirs.tile {
                total += 2
            }
            for index in 0 ..< Int(mine.linkCount) where !theirs.hasLink(mine.links[index]) {
                total += 1
            }
            for index in 0 ..< Int(theirs.linkCount) where !mine.hasLink(theirs.links[index]) {
                total += 1
            }
        }
        for slot in 0 ..< medusaCount where !other.hasMedusa(medusas[slot]) {
            total += 2
        }
        for slot in 0 ..< other.medusaCount where !hasMedusa(other.medusas[slot]) {
            total += 2
        }
        for slot in 0 ..< tileCount where !other.hasTileGene(tiles[slot]) {
            total += 2
        }
        for slot in 0 ..< other.tileCount where !hasTileGene(other.tiles[slot]) {
            total += 2
        }
        return total
    }

    /// Lexicographic order, used only to break fitness ties deterministically.
    func precedes(_ other: Genome) -> Bool {
        for index in 0 ..< Self.wordCount where words[index] != other.words[index] {
            return words[index] < other.words[index]
        }
        if plateCount != other.plateCount {
            return plateCount < other.plateCount
        }
        for slot in 0 ..< plateCount where plates[slot].tile != other.plates[slot].tile {
            return plates[slot].tile < other.plates[slot].tile
        }
        if medusaCount != other.medusaCount {
            return medusaCount < other.medusaCount
        }
        for slot in 0 ..< medusaCount where medusas[slot] != other.medusas[slot] {
            return medusas[slot] < other.medusas[slot]
        }
        if tileCount != other.tileCount {
            return tileCount < other.tileCount
        }
        for slot in 0 ..< tileCount where tiles[slot].raw != other.tiles[slot].raw {
            return tiles[slot].raw < other.tiles[slot].raw
        }
        return false
    }

    /// A mask with each of the first `bitCount` bits set independently.
    static func random(bitCount: Int, density: Double, using rng: inout SplitMix64) -> Genome {
        var genome = Genome()
        for bit in 0 ..< bitCount where rng.unit() < density {
            genome[bit] = true
        }
        return genome
    }

    /// A uniformly random mask over the first `bitCount` bits.
    static func randomMask(bitCount: Int, using rng: inout SplitMix64) -> Genome {
        var genome = Genome()
        for index in 0 ..< wordCount {
            genome.words[index] = rng.next()
        }
        // Clear bits past the end so masks never carry stray state.
        for bit in bitCount ..< maxBits {
            genome[bit] = false
        }
        return genome
    }
}
