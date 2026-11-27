//
//  InterestWeights.swift
//  Copyright © 2026 Theseus.
//

/// How much each kind of turn adds to a route's interest score.
///
/// Interest measures how much a solution makes the player work the Minotaur
/// rather than walk around him (see `docs/levels/level-generation-and-solving.md`).
/// A route's interest is the sum over its turns.
public struct InterestWeights: Hashable, Codable, Sendable {
    /// Added for every turn in which the Minotaur takes at least one step.
    public var minotaurMoved: Int
    /// Added for every Minotaur step forfeited because every closing move
    /// was blocked (he's trapped).
    public var minotaurBlockedStep: Int
    /// Added for every Wait that passes a turn.
    public var wait: Int
    /// Added for every Minotaur step that raised spikes blocked or diverted.
    public var minotaurSpikeBlock: Int

    public init(minotaurMoved: Int = 2, minotaurBlockedStep: Int = 1, wait: Int = 2, minotaurSpikeBlock: Int = 4) {
        self.minotaurMoved = minotaurMoved
        self.minotaurBlockedStep = minotaurBlockedStep
        self.wait = wait
        self.minotaurSpikeBlock = minotaurSpikeBlock
    }

    public static let standard = InterestWeights()

    private enum CodingKeys: String, CodingKey {
        case minotaurMoved
        case minotaurBlockedStep
        case wait
        case minotaurSpikeBlock
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.minotaurMoved = try container.decode(Int.self, forKey: .minotaurMoved)
        self.minotaurBlockedStep = try container.decode(Int.self, forKey: .minotaurBlockedStep)
        self.wait = try container.decode(Int.self, forKey: .wait)
        self.minotaurSpikeBlock = try container.decodeIfPresent(Int.self, forKey: .minotaurSpikeBlock) ?? 4
    }

    /// The weight of one turn described by packed edge info (see `EdgeInfo`).
    func weight(edgeInfo: UInt8) -> UInt32 {
        var total = 0
        if edgeInfo & EdgeInfo.stepsMask != 0 {
            total += minotaurMoved
        }
        total += Int((edgeInfo >> EdgeInfo.blockedShift) & 0b11) * minotaurBlockedStep
        if edgeInfo & EdgeInfo.waitBit != 0 {
            total += wait
        }
        total += Int((edgeInfo >> EdgeInfo.spikeShift) & 0b11) * minotaurSpikeBlock
        return UInt32(max(total, 0))
    }
}

/// Bit layout of one solver edge's turn info.
enum EdgeInfo {
    /// Bits 0–1: Minotaur steps taken.
    static let stepsMask: UInt8 = 0b11
    /// Bits 2–3: Minotaur steps forfeited.
    static let blockedShift: UInt8 = 2
    /// Bit 4: the action was a Wait.
    static let waitBit: UInt8 = 0x10
    /// Bits 5–6: Minotaur steps blocked or diverted by spikes.
    static let spikeShift: UInt8 = 5

    static func make(steps: Int, blocked: Int, isWait: Bool, spikeBlocks: Int) -> UInt8 {
        UInt8(steps) | UInt8(blocked << 2) | (isWait ? waitBit : 0) | UInt8(spikeBlocks << 5)
    }
}
