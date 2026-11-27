//
//  Genome.swift
//  Copyright © 2026 Theseus.
//

/// The generator's view of a level: one bit per *soft* interior edge (set =
/// wall), followed by one bit per tile where the generator may place a
/// spike. Locked edges and tiles never appear here. A 16×16 board has 480
/// interior edges and 256 tiles, so twelve words always suffice and the
/// genome lives inline, with no heap allocation.
struct Genome: Sendable {
    static let wordCount = 12
    static let maxBits = 64 * wordCount

    var words: InlineArray<12, UInt64>

    init() {
        self.words = InlineArray(repeating: 0)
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

    /// Uniform crossover: each bit from `self` where `mask` is set, else from `other`.
    func crossed(with other: Genome, mask: Genome) -> Genome {
        var child = Genome()
        for index in 0 ..< Self.wordCount {
            child.words[index] = (words[index] & mask.words[index]) | (other.words[index] & ~mask.words[index])
        }
        return child
    }

    func isEqual(to other: Genome) -> Bool {
        for index in 0 ..< Self.wordCount where words[index] != other.words[index] {
            return false
        }
        return true
    }

    /// Number of bits that differ.
    func distance(to other: Genome) -> Int {
        var total = 0
        for index in 0 ..< Self.wordCount {
            total += (words[index] ^ other.words[index]).nonzeroBitCount
        }
        return total
    }

    /// Lexicographic order, used only to break fitness ties deterministically.
    func precedes(_ other: Genome) -> Bool {
        for index in 0 ..< Self.wordCount where words[index] != other.words[index] {
            return words[index] < other.words[index]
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
