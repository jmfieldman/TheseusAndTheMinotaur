//
//  InterestWeights.swift
//  Copyright © 2026 Theseus.
//

/// How much each part of a solution adds to its interest score.
///
/// Two families of terms (see `docs/levels/level-generation-and-solving.md`
/// and `docs/levels/decision-interest.md`):
///
/// - **Minotaur terms**, per turn: how much the route makes the player work
///   the Minotaur rather than walk around him.
/// - **Decision terms**: how much the route makes the player *choose*. A
///   decision turn is one where several real options exist and not all of
///   them are right; a trap option is one that survives the turn but can
///   never win. Forced corridors score none of these.
///
/// A route's interest is the sum of its turns' terms, plus the level's
/// lostness points (the share of reachable states that are doomed).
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
    /// Added for every Minotaur step that weight-plate doors changed
    /// (blocked, diverted or let through).
    public var minotaurPlateStep: Int
    /// Added for every decision turn on the route.
    public var decision: Int
    /// Added for every trap option (survives the turn, can never win) at a
    /// decision turn.
    public var trapOption: Int
    /// How many moving options (not counting Wait) make a junction. A turn
    /// with fewer is a corridor, and isn't a decision unless the only
    /// right move is to Wait.
    public var junctionOptions: Int
    /// Points per 10% of the states reachable from the start that are
    /// doomed (can never win): how easily a player gets lost.
    public var lostness: Int
    /// Added for every route turn where a Medusa face forbids a move the
    /// walls would allow.
    public var gaze: Int
    /// Points taken off for each Medusa face the best route never feels.
    public var unusedMedusa: Int
    /// Points *taken off* for each spike the best route never uses (it never
    /// blocks or diverts the Minotaur). See ``ElementUsage``.
    public var unusedSpike: Int
    /// Points taken off for each plate the best route never uses (no one
    /// passes an opened door, and its doors never change a Minotaur step).
    public var unusedPlate: Int
    /// Points off per newer mechanism (crumbling floor, ice tile, conveyor,
    /// teleporter pair, toggle group, gate, groove box, turnstile,
    /// auto-turnstile, the moving floors) the route never uses.
    public var unusedMechanism: Int

    public init(
        minotaurMoved: Int = 2,
        minotaurBlockedStep: Int = 1,
        wait: Int = 2,
        minotaurSpikeBlock: Int = 4,
        minotaurPlateStep: Int = 4,
        decision: Int = 3,
        trapOption: Int = 2,
        junctionOptions: Int = 3,
        lostness: Int = 2,
        gaze: Int = 3,
        unusedMedusa: Int = 8,
        unusedSpike: Int = 6,
        unusedPlate: Int = 10,
        unusedMechanism: Int = 6,
    ) {
        self.minotaurMoved = minotaurMoved
        self.minotaurBlockedStep = minotaurBlockedStep
        self.wait = wait
        self.minotaurSpikeBlock = minotaurSpikeBlock
        self.minotaurPlateStep = minotaurPlateStep
        self.decision = decision
        self.trapOption = trapOption
        self.junctionOptions = junctionOptions
        self.lostness = lostness
        self.gaze = gaze
        self.unusedMedusa = unusedMedusa
        self.unusedSpike = unusedSpike
        self.unusedPlate = unusedPlate
        self.unusedMechanism = unusedMechanism
    }

    public static let standard = InterestWeights()

    /// Only the Minotaur terms (the scoring before decision terms existed).
    public static let minotaurOnly = InterestWeights(decision: 0, trapOption: 0, lostness: 0, gaze: 0, unusedMedusa: 0, unusedSpike: 0, unusedPlate: 0, unusedMechanism: 0)

    private enum CodingKeys: String, CodingKey {
        case minotaurMoved
        case minotaurBlockedStep
        case wait
        case minotaurSpikeBlock
        case minotaurPlateStep
        case decision
        case trapOption
        case junctionOptions
        case lostness
        case gaze
        case unusedMedusa
        case unusedSpike
        case unusedPlate
        case unusedMechanism
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = InterestWeights.standard
        self.minotaurMoved = try container.decode(Int.self, forKey: .minotaurMoved)
        self.minotaurBlockedStep = try container.decode(Int.self, forKey: .minotaurBlockedStep)
        self.wait = try container.decode(Int.self, forKey: .wait)
        self.minotaurSpikeBlock = try container.decodeIfPresent(Int.self, forKey: .minotaurSpikeBlock) ?? defaults.minotaurSpikeBlock
        self.minotaurPlateStep = try container.decodeIfPresent(Int.self, forKey: .minotaurPlateStep) ?? defaults.minotaurPlateStep
        self.decision = try container.decodeIfPresent(Int.self, forKey: .decision) ?? defaults.decision
        self.trapOption = try container.decodeIfPresent(Int.self, forKey: .trapOption) ?? defaults.trapOption
        self.junctionOptions = try container.decodeIfPresent(Int.self, forKey: .junctionOptions) ?? defaults.junctionOptions
        self.lostness = try container.decodeIfPresent(Int.self, forKey: .lostness) ?? defaults.lostness
        self.gaze = try container.decodeIfPresent(Int.self, forKey: .gaze) ?? defaults.gaze
        self.unusedMedusa = try container.decodeIfPresent(Int.self, forKey: .unusedMedusa) ?? defaults.unusedMedusa
        self.unusedSpike = try container.decodeIfPresent(Int.self, forKey: .unusedSpike) ?? defaults.unusedSpike
        self.unusedPlate = try container.decodeIfPresent(Int.self, forKey: .unusedPlate) ?? defaults.unusedPlate
        self.unusedMechanism = try container.decodeIfPresent(Int.self, forKey: .unusedMechanism) ?? defaults.unusedMechanism
    }

    /// The decision points for a state with packed choice info (see `ChoiceInfo`).
    func weight(choice: UInt8) -> UInt32 {
        var total = 0
        if choice & ChoiceInfo.decisionBit != 0 {
            total += decision + Int(choice & ChoiceInfo.trapMask) * trapOption
        }
        if choice & ChoiceInfo.gazeBit != 0 {
            total += gaze
        }
        return UInt32(max(0, total))
    }

    /// Points taken off for elements the route never uses.
    public func unusedPoints(_ usage: ElementUsage) -> Int {
        max(0, usage.unusedSpikes) * unusedSpike + max(0, usage.unusedPlates) * unusedPlate + max(0, usage.unusedMedusas) * unusedMedusa
            + max(0, usage.unusedMechanisms) * unusedMechanism
    }

    /// Lostness points for `doomed` of `reachable` states.
    public func lostnessPoints(reachable: Int, doomed: Int) -> Int {
        reachable == 0 ? 0 : max(0, lostness) * doomed * 10 / reachable
    }

    /// The weight of one turn described by packed edge info (see `EdgeInfo`).
    func weight(edgeInfo: UInt8) -> UInt32 {
        var total = 0
        let blocked = Int(edgeInfo & EdgeInfo.blockedMask)
        // Every edge is a reply without a capture: 2 steps tried, so he
        // moved unless both were forfeited.
        if blocked != 2 {
            total += minotaurMoved
        }
        total += blocked * minotaurBlockedStep
        if edgeInfo & EdgeInfo.waitBit != 0 {
            total += wait
        }
        total += Int((edgeInfo >> EdgeInfo.spikeShift) & 0b11) * minotaurSpikeBlock
        total += Int((edgeInfo >> EdgeInfo.plateShift) & 0b11) * minotaurPlateStep
        return UInt32(max(total, 0))
    }
}

/// Bit layout of one solver edge's turn info.
enum EdgeInfo {
    /// Bits 0–1: Minotaur steps forfeited. Edges never end in a capture, so
    /// both steps were tried and he moved unless this is 2.
    static let blockedMask: UInt8 = 0b11
    /// Bit 2: the action was a Wait.
    static let waitBit: UInt8 = 0x04
    /// Bits 3–4: Minotaur steps blocked or diverted by spikes.
    static let spikeShift: UInt8 = 3
    /// Bits 5–6: Minotaur steps changed by weight-plate doors.
    static let plateShift: UInt8 = 5

    static func make(blocked: Int, isWait: Bool, spikeBlocks: Int, plateSteps: Int) -> UInt8 {
        UInt8(blocked) | (isWait ? waitBit : 0) | UInt8(spikeBlocks << 3) | UInt8(plateSteps << 5)
    }
}

/// Bit layout of one state's choice info: how many real options Theseus has
/// there and how they compare (`docs/levels/decision-interest.md`).
enum ChoiceInfo {
    /// Bits 0–2: trap options (survive the turn, can never win).
    static let trapMask: UInt8 = 0b111
    /// Bits 3–5: moving options (not blocked, not fatal, not a no-op).
    static let movingShift: UInt8 = 3
    /// Bit 6: a Medusa face forbids a move the walls allow (a gaze turn).
    static let gazeBit: UInt8 = 0x40
    /// Bit 7: a decision turn.
    static let decisionBit: UInt8 = 0x80

    static func make(decision: Bool, traps: Int, moving: Int) -> UInt8 {
        (decision ? decisionBit : 0) | UInt8(traps) | UInt8(moving << 3)
    }

    static func traps(_ info: UInt8) -> Int {
        info & decisionBit != 0 ? Int(info & trapMask) : 0
    }
}
