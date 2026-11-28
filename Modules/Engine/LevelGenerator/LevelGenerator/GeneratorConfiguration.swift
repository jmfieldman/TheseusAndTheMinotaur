//
//  GeneratorConfiguration.swift
//  Copyright © 2026 Theseus.
//

import LevelSolver

/// Knobs for one generator run. Everything that affects the result is here,
/// so a configuration plus a base level reproduces a run exactly.
public struct GeneratorConfiguration: Hashable, Codable, Sendable {
    public var seed: UInt64
    /// Candidates per generation.
    public var populationSize: Int
    public var generations: Int
    /// Best candidates copied unchanged into the next generation.
    public var eliteCount: Int
    public var tournamentSize: Int
    /// Chance a child mixes two parents rather than copying one.
    public var crossoverRate: Double
    /// Each child flips between 1 and this many soft walls.
    public var maxMutationFlips: Int
    /// Share of soft edges walled in freshly randomized candidates.
    public var initialWallDensity: Double
    /// Candidates whose best route is shorter than this (in turns to the
    /// exit tile) are rejected.
    public var minTurns: Int
    /// Candidates where the Minotaur sits still on more than this share of
    /// the route's turns are rejected (theseustv used about 0.52).
    public var minMinotaurActiveRatio: Double
    /// Candidates where fewer than this share of the route's turns are
    /// decisions are rejected, so forced corridors lose however busy the
    /// Minotaur is (`docs/levels/decision-interest.md`).
    public var minDecisionRatio: Double
    public var weights: InterestWeights
    /// Extra fitness per turn of route length, on top of interest.
    public var turnBonus: Int
    /// How many distinct best levels to return.
    public var resultCount: Int
    /// Two results with the same Minotaur start must differ in at least this
    /// many walls or features, so the results aren't near-copies.
    public var minimumWallDifference: Int
    /// How many unlocked (generator-managed) features of each kind the
    /// generator may place. Locked features are extra and never change.
    public var featureLimits: FeatureLimits
    /// How many generator-managed links each generator-managed weight plate
    /// gets (at most 4).
    public var plateLinks: FeatureLimit
    /// A generated link must touch a tile at most this far (Manhattan
    /// distance) from its plate; 0 means an edge of the plate's own tile.
    public var plateLinkReach: Int

    public init(
        seed: UInt64 = 1,
        populationSize: Int = 48,
        generations: Int = 150,
        eliteCount: Int = 4,
        tournamentSize: Int = 3,
        crossoverRate: Double = 0.7,
        maxMutationFlips: Int = 3,
        initialWallDensity: Double = 0.35,
        minTurns: Int = 8,
        minMinotaurActiveRatio: Double = 0.5,
        minDecisionRatio: Double = 0.2,
        weights: InterestWeights = .standard,
        turnBonus: Int = 0,
        resultCount: Int = 8,
        minimumWallDifference: Int = 4,
        featureLimits: FeatureLimits = FeatureLimits(),
        plateLinks: FeatureLimit = FeatureLimit(min: 1, max: 2),
        plateLinkReach: Int = 3,
    ) {
        self.seed = seed
        self.populationSize = populationSize
        self.generations = generations
        self.eliteCount = eliteCount
        self.tournamentSize = tournamentSize
        self.crossoverRate = crossoverRate
        self.maxMutationFlips = maxMutationFlips
        self.initialWallDensity = initialWallDensity
        self.minTurns = minTurns
        self.minMinotaurActiveRatio = minMinotaurActiveRatio
        self.minDecisionRatio = minDecisionRatio
        self.weights = weights
        self.turnBonus = turnBonus
        self.resultCount = resultCount
        self.minimumWallDifference = minimumWallDifference
        self.featureLimits = featureLimits
        self.plateLinks = plateLinks
        self.plateLinkReach = plateLinkReach
    }
}

/// An inclusive count range for one feature kind.
public struct FeatureLimit: Hashable, Codable, Sendable {
    public var min: Int
    public var max: Int

    public init(min: Int = 0, max: Int = 0) {
        self.min = Swift.max(0, min)
        self.max = Swift.max(self.min, max)
    }
}

/// Per-kind limits on generator-managed features
/// (`docs/features/feature-locks-and-limits.md`).
public struct FeatureLimits: Hashable, Codable, Sendable {
    public var spikes: FeatureLimit
    /// Weight plates (`docs/features/weight-plate.md`).
    public var plates: FeatureLimit
    /// Medusa faces (`docs/features/medusa-wall.md`).
    public var medusas: FeatureLimit
    /// Crumbling floors (`docs/features/crumbling-floor.md`).
    public var crumbling: FeatureLimit
    /// Ice tiles (`docs/features/ice-tile.md`).
    public var ice: FeatureLimit
    /// Conveyors (`docs/features/conveyor.md`).
    public var conveyors: FeatureLimit
    /// Teleporter pairs (`docs/features/teleporter.md`).
    public var teleporters: FeatureLimit

    public init(
        spikes: FeatureLimit = FeatureLimit(),
        plates: FeatureLimit = FeatureLimit(),
        medusas: FeatureLimit = FeatureLimit(),
        crumbling: FeatureLimit = FeatureLimit(),
        ice: FeatureLimit = FeatureLimit(),
        conveyors: FeatureLimit = FeatureLimit(),
        teleporters: FeatureLimit = FeatureLimit(),
    ) {
        self.spikes = spikes
        self.plates = plates
        self.medusas = medusas
        self.crumbling = crumbling
        self.ice = ice
        self.conveyors = conveyors
        self.teleporters = teleporters
    }

    private enum CodingKeys: String, CodingKey {
        case spikes
        case plates
        case medusas
        case crumbling
        case ice
        case conveyors
        case teleporters
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.spikes = try container.decodeIfPresent(FeatureLimit.self, forKey: .spikes) ?? FeatureLimit()
        self.plates = try container.decodeIfPresent(FeatureLimit.self, forKey: .plates) ?? FeatureLimit()
        self.medusas = try container.decodeIfPresent(FeatureLimit.self, forKey: .medusas) ?? FeatureLimit()
        self.crumbling = try container.decodeIfPresent(FeatureLimit.self, forKey: .crumbling) ?? FeatureLimit()
        self.ice = try container.decodeIfPresent(FeatureLimit.self, forKey: .ice) ?? FeatureLimit()
        self.conveyors = try container.decodeIfPresent(FeatureLimit.self, forKey: .conveyors) ?? FeatureLimit()
        self.teleporters = try container.decodeIfPresent(FeatureLimit.self, forKey: .teleporters) ?? FeatureLimit()
    }

    /// The limit for a generated tile mechanic.
    func limit(_ kind: TileGeneKind) -> FeatureLimit {
        switch kind {
        case .crumbling: crumbling
        case .ice: ice
        case .conveyor: conveyors
        case .teleporter: teleporters
        }
    }
}
