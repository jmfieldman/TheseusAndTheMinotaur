//
//  LevelGenerator.swift
//  Copyright © 2026 Theseus.
//

import Dispatch
import Foundation
import GameRules
import LevelModel
import LevelSolver

/// A generated level with what made it good.
public struct GeneratedLevel: Sendable, Equatable {
    public let level: Level
    public let fitness: Int
    public let statistics: RouteStatistics

    public init(level: Level, fitness: Int, statistics: RouteStatistics) {
        self.level = level
        self.fitness = fitness
        self.statistics = statistics
    }
}

/// A snapshot reported after every generation.
public struct GeneratorProgress: Sendable {
    public let generation: Int
    public let totalGenerations: Int
    public let evaluations: Int
    public let bestFitness: Int?
    public let best: GeneratedLevel?
}

/// The outcome of a run.
public struct GeneratorResult: Sendable {
    /// Distinct best levels, best first.
    public let levels: [GeneratedLevel]
    public let generationsRun: Int
    public let evaluations: Int
    public let wasCancelled: Bool
}

/// Evolves the soft walls (and, unless pinned, the Minotaur's start) of a
/// base level to find the most interesting solvable layouts.
///
/// A seeded genetic algorithm: tournament selection, uniform crossover,
/// bit-flip mutation, elitism. Only soft edges are ever changed; locked
/// walls, locked openings, the doors and a pinned Minotaur are fixed.
/// Every candidate is solved exactly with ``LevelSolver``; when the
/// Minotaur isn't pinned, one solve also scores every possible start and the
/// best is kept. Candidates are scored in parallel, one reusable
/// ``SolverWorkspace`` per worker, and the run is fully deterministic for a
/// given seed regardless of thread count.
public enum LevelGenerator {
    /// Runs the generator synchronously. Call from a background task.
    public static func run(
        base: Level,
        configuration: GeneratorConfiguration,
        progress: (@Sendable (GeneratorProgress) -> Void)? = nil,
        isCancelled: (@Sendable () -> Bool)? = nil,
    ) -> GeneratorResult {
        precondition(base.isValid, "The base level must be valid: \(base.issues)")
        let problem = Problem(base: base, configuration: configuration)
        var rng = SplitMix64(seed: configuration.seed)
        let populationSize = max(configuration.populationSize, 2)
        let eliteCount = min(max(configuration.eliteCount, 0), populationSize - 1)
        let workers = max(1, min(ProcessInfo.processInfo.activeProcessorCount, populationSize))
        let workspaces = (0 ..< workers).map { _ in SolverWorkspace() }

        // Generation 0: the base level's own soft walls, plus random layouts.
        var genomes = [problem.baseGenome]
        while genomes.count < populationSize {
            genomes.append(Genome.random(bitCount: problem.softEdges.count, density: configuration.initialWallDensity, using: &rng))
        }
        var population = problem.evaluate(genomes, workspaces: workspaces)
        var evaluations = population.count
        var hallOfFame = HallOfFame(capacity: max(configuration.resultCount, 1), minimumDistance: max(configuration.minimumWallDifference, 1))
        hallOfFame.insert(population)

        var generation = 0
        var cancelled = false
        progress?(problem.progress(generation: 0, evaluations: evaluations, hallOfFame: hallOfFame))

        while generation < configuration.generations {
            if isCancelled?() == true {
                cancelled = true
                break
            }
            generation += 1
            population.sort(by: Candidate.ranksAbove)

            var children: [Genome] = []
            children.reserveCapacity(populationSize - eliteCount)
            while children.count < populationSize - eliteCount {
                let first = tournament(population, size: configuration.tournamentSize, rng: &rng)
                var child = first.genome
                if rng.unit() < configuration.crossoverRate {
                    let second = tournament(population, size: configuration.tournamentSize, rng: &rng)
                    let mask = Genome.randomMask(bitCount: problem.softEdges.count, using: &rng)
                    child = first.genome.crossed(with: second.genome, mask: mask)
                }
                if !problem.softEdges.isEmpty {
                    let flips = 1 + rng.below(max(configuration.maxMutationFlips, 1))
                    for _ in 0 ..< flips {
                        child.flip(rng.below(problem.softEdges.count))
                    }
                }
                children.append(child)
            }

            let evaluated = problem.evaluate(children, workspaces: workspaces)
            evaluations += evaluated.count
            population = Array(population.prefix(eliteCount)) + evaluated
            hallOfFame.insert(evaluated)
            progress?(problem.progress(generation: generation, evaluations: evaluations, hallOfFame: hallOfFame))
        }

        let levels = hallOfFame.candidates.compactMap { problem.generatedLevel($0, generations: generation) }
        return GeneratorResult(levels: levels, generationsRun: generation, evaluations: evaluations, wasCancelled: cancelled)
    }

    private static func tournament(_ population: [Candidate], size: Int, rng: inout SplitMix64) -> Candidate {
        var winner = population[rng.below(population.count)]
        for _ in 1 ..< max(size, 1) {
            let challenger = population[rng.below(population.count)]
            if Candidate.ranksAbove(challenger, winner) {
                winner = challenger
            }
        }
        return winner
    }
}

// MARK: - Candidates

/// Fitness given to layouts that can't be solved at all.
let unsolvableFitness = -2_000_000
/// Base fitness for solvable layouts that fail the filters; route length is
/// added so the search still climbs toward valid layouts.
let rejectedFitness = -1_000_000

struct Candidate: Sendable {
    var genome: Genome
    /// Compact index of the Minotaur start that scored best.
    var minotaur: Int
    var fitness: Int
    var statistics: RouteStatistics?

    var isAcceptable: Bool {
        fitness > rejectedFitness + 100_000
    }

    /// Deterministic ordering: fitness, then turns, then genome bits.
    static func ranksAbove(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.fitness != rhs.fitness {
            return lhs.fitness > rhs.fitness
        }
        let lhsTurns = lhs.statistics?.turns ?? -1
        let rhsTurns = rhs.statistics?.turns ?? -1
        if lhsTurns != rhsTurns {
            return lhsTurns > rhsTurns
        }
        if lhs.minotaur != rhs.minotaur {
            return lhs.minotaur < rhs.minotaur
        }
        return lhs.genome.precedes(rhs.genome)
    }

    /// Whether `other` is too close to count as a different level.
    func isNearCopy(of other: Candidate, minimumDistance: Int) -> Bool {
        minotaur == other.minotaur && genome.distance(to: other.genome) < minimumDistance
    }
}

/// The best acceptable candidates seen so far, kept diverse: a candidate
/// that's a near-copy of a kept one replaces it only if it ranks higher.
struct HallOfFame {
    let capacity: Int
    let minimumDistance: Int
    private(set) var candidates: [Candidate] = []

    mutating func insert(_ newCandidates: [Candidate]) {
        for candidate in newCandidates where candidate.isAcceptable {
            if let index = candidates.firstIndex(where: { $0.isNearCopy(of: candidate, minimumDistance: minimumDistance) }) {
                guard Candidate.ranksAbove(candidate, candidates[index]) else {
                    continue
                }

                candidates[index] = candidate
                // The replacement may now be a near-copy of another kept one.
                candidates = candidates.enumerated()
                    .filter { offset, kept in
                        offset == index || !kept.isNearCopy(of: candidate, minimumDistance: minimumDistance)
                    }
                    .map(\.element)
            } else if candidates.count < capacity {
                candidates.append(candidate)
            } else if let last = candidates.last, Candidate.ranksAbove(candidate, last) {
                candidates[candidates.count - 1] = candidate
            } else {
                continue
            }
            candidates.sort(by: Candidate.ranksAbove)
        }
    }
}

/// Lets worker threads write results into disjoint slots of one buffer.
private struct UnsafeSendable<Value>: @unchecked Sendable {
    let value: Value
}

// MARK: - Problem

/// Everything fixed for a run: the base level, which edges are soft, and the
/// wall masks of everything that isn't.
struct Problem: Sendable {
    struct SoftEdge: Sendable {
        let tileA: Int
        let bitA: UInt8
        let tileB: Int
        let bitB: UInt8
        let edge: Edge
    }

    let base: Level
    let configuration: GeneratorConfiguration
    let softEdges: [SoftEdge]
    /// Wall masks with every soft edge open (boundary and locked walls set).
    let fixedMasks: [UInt8]
    /// Tile features (spikes, …), fixed by the designer for now. When the
    /// generator learns to place features it must never stack two on one
    /// tile (`docs/features/feature-catalog.md`).
    let tileFlags: [UInt8]
    let baseGenome: Genome
    let entrance: Int
    let exit: Int
    let pinnedMinotaur: Int?

    init(base: Level, configuration: GeneratorConfiguration) {
        self.base = base
        self.configuration = configuration
        var softEdges: [SoftEdge] = []
        var baseGenome = Genome()
        var openEdges = base.edges
        for edge in base.edges.interiorEdges where base.edges.lock(edge) == .soft {
            guard softEdges.count < Genome.maxBits else {
                break
            }

            if base.edges.hasWall(edge) {
                baseGenome[softEdges.count] = true
            }
            let neighbor = edge.neighbor
            softEdges.append(SoftEdge(
                tileA: edge.tile.x + edge.tile.y * base.width,
                bitA: edge.side.bit,
                tileB: neighbor.x + neighbor.y * base.width,
                bitB: edge.side.opposite.bit,
                edge: edge,
            ))
            openEdges.setWall(edge, false)
        }
        var openLevel = base
        openLevel.edges = openEdges
        self.softEdges = softEdges
        self.baseGenome = baseGenome
        let compiled = CompiledLevel(openLevel)
        self.fixedMasks = compiled.wallMasks
        self.tileFlags = compiled.tileFlags
        self.entrance = compiled.entrance
        self.exit = compiled.exit
        self.pinnedMinotaur = base.isMinotaurStartPinned ? compiled.minotaurStart : nil
    }

    func compiled(_ genome: Genome, minotaur: Int) -> CompiledLevel {
        var masks = fixedMasks
        for (bit, soft) in softEdges.enumerated() where genome[bit] {
            masks[soft.tileA] |= soft.bitA
            masks[soft.tileB] |= soft.bitB
        }
        return CompiledLevel(width: base.width, height: base.height, wallMasks: masks, tileFlags: tileFlags, entrance: entrance, exit: exit, minotaurStart: minotaur)
    }

    func evaluate(_ genomes: [Genome], workspaces: [SolverWorkspace]) -> [Candidate] {
        let count = genomes.count
        let buffer = UnsafeMutableBufferPointer<Candidate>.allocate(capacity: count)
        defer {
            buffer.deallocate()
        }
        let shared = UnsafeSendable(value: (buffer, workspaces, genomes, self))
        // Explicit user-initiated workers: `concurrentPerform` inherits the
        // caller's QoS, and callers on low-QoS or cooperative-pool threads
        // (tests, `Task.detached`) were measured running ~25× slower.
        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInitiated)
        for worker in 0 ..< workspaces.count {
            queue.async(group: group) {
                let (buffer, workspaces, genomes, problem) = shared.value
                var index = worker
                while index < count {
                    (buffer.baseAddress! + index).initialize(to: problem.evaluate(genomes[index], workspace: workspaces[worker]))
                    index += workspaces.count
                }
            }
        }
        group.wait()
        let results = Array(buffer)
        _ = buffer.deinitialize()
        return results
    }

    func evaluate(_ genome: Genome, workspace: SolverWorkspace) -> Candidate {
        let level = compiled(genome, minotaur: pinnedMinotaur ?? base.minotaurStart.x + base.minotaurStart.y * base.width)
        LevelSolver.solve(level, weights: configuration.weights, into: workspace)

        var best = Candidate(genome: genome, minotaur: level.minotaurStart, fitness: unsolvableFitness, statistics: nil)
        let starts: [Int] = pinnedMinotaur.map { [$0] } ?? Array(0 ..< level.tileCount)
        for minotaur in starts where minotaur != entrance && minotaur != exit {
            let state = GameState(theseus: UInt8(entrance), minotaur: UInt8(minotaur))
            guard let statistics = workspace.routeStatistics(from: state) else {
                continue
            }

            let candidate = Candidate(genome: genome, minotaur: minotaur, fitness: fitness(statistics), statistics: statistics)
            if Candidate.ranksAbove(candidate, best) {
                best = candidate
            }
        }
        return best
    }

    func fitness(_ statistics: RouteStatistics) -> Int {
        if statistics.turns < configuration.minTurns || statistics.minotaurActiveRatio < configuration.minMinotaurActiveRatio {
            return rejectedFitness + statistics.turns
        }
        return statistics.interest + configuration.turnBonus * statistics.turns
    }

    func generatedLevel(_ candidate: Candidate, generations: Int) -> GeneratedLevel? {
        guard let statistics = candidate.statistics else {
            return nil
        }

        var level = base
        for (bit, soft) in softEdges.enumerated() {
            level.edges.setWall(soft.edge, candidate.genome[bit])
        }
        level.minotaurStart = Tile(x: candidate.minotaur % base.width, y: candidate.minotaur / base.width)
        level.solverSummary = SolverSummary(
            turnsToExit: statistics.turns,
            interest: statistics.interest,
            minotaurActiveTurns: statistics.minotaurActiveTurns,
            minotaurBlockedSteps: statistics.minotaurBlockedSteps,
            waits: statistics.waits,
            minotaurSpikeBlocks: statistics.minotaurSpikeBlocks,
        )
        level.generation = GenerationInfo(seed: configuration.seed, generations: generations, fitness: candidate.fitness)
        return GeneratedLevel(level: level, fitness: candidate.fitness, statistics: statistics)
    }

    func progress(generation: Int, evaluations: Int, hallOfFame: HallOfFame) -> GeneratorProgress {
        let best = hallOfFame.candidates.first.flatMap { generatedLevel($0, generations: generation) }
        return GeneratorProgress(
            generation: generation,
            totalGenerations: configuration.generations,
            evaluations: evaluations,
            bestFitness: best?.fitness,
            best: best,
        )
    }
}
