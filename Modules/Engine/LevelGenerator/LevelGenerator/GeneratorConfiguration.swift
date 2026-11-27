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
    public var weights: InterestWeights
    /// Extra fitness per turn of route length, on top of interest.
    public var turnBonus: Int
    /// How many distinct best levels to return.
    public var resultCount: Int
    /// Two results with the same Minotaur start must differ in at least this
    /// many walls, so the results aren't near-copies of one layout.
    public var minimumWallDifference: Int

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
        weights: InterestWeights = .standard,
        turnBonus: Int = 0,
        resultCount: Int = 8,
        minimumWallDifference: Int = 4,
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
        self.weights = weights
        self.turnBonus = turnBonus
        self.resultCount = resultCount
        self.minimumWallDifference = minimumWallDifference
    }
}
