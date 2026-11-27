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
    /// Added for every Minotaur step forfeited because walls blocked all of
    /// his closing moves (he's trapped).
    public var minotaurBlockedStep: Int
    /// Added for every Wait that passes a turn.
    public var wait: Int

    public init(minotaurMoved: Int = 2, minotaurBlockedStep: Int = 1, wait: Int = 2) {
        self.minotaurMoved = minotaurMoved
        self.minotaurBlockedStep = minotaurBlockedStep
        self.wait = wait
    }

    public static let standard = InterestWeights()

    /// The weight of one turn described by packed edge info (see
    /// `SolverWorkspace`): bits 0–1 Minotaur steps, 2–3 forfeited steps,
    /// bit 4 wait.
    func weight(edgeInfo: UInt8) -> UInt32 {
        var total = 0
        if edgeInfo & 0b11 != 0 {
            total += minotaurMoved
        }
        total += Int((edgeInfo >> 2) & 0b11) * minotaurBlockedStep
        if edgeInfo & 0x10 != 0 {
            total += wait
        }
        return UInt32(max(total, 0))
    }
}
