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

        // Generation 0: the base level's own soft walls and features (within
        // the limits), plus random layouts.
        var baseGenome = problem.baseGenome
        problem.repair(&baseGenome, rng: &rng)
        var genomes = [baseGenome]
        while genomes.count < populationSize {
            genomes.append(problem.randomGenome(rng: &rng))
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
                    let mask = Genome.randomMask(bitCount: problem.totalBits, using: &rng)
                    child = first.genome.crossed(with: second.genome, mask: mask)
                }
                problem.mutate(&child, rng: &rng)
                problem.repair(&child, rng: &rng)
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
    /// Tile feature flags with every generator-managed spike removed (locked
    /// spikes and tiles the generator can't touch keep theirs).
    let tileFlags: [UInt8]
    /// Compact tiles where the generator may place or remove a spike: not
    /// locked, not a door tile, and holding no other feature (the generator
    /// never stacks features; `docs/features/feature-locks-and-limits.md`).
    let spikeTiles: [Int]
    /// Genome bit of the first spike tile; edge bits come first.
    let spikeBase: Int
    /// Allowed count of generator-managed spikes.
    let spikeRange: ClosedRange<Int>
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
        // Spike tiles follow the edge bits.
        var spikeTiles: [Int] = []
        var openFeatures = base.features
        for y in 0 ..< base.height {
            for x in 0 ..< base.width {
                let tile = Tile(x: x, y: y)
                let others = base.features[tile].subtracting(.spikes)
                guard !base.features.isLocked(tile), tile != base.entrance.tile, tile != base.exit.tile, others.isEmpty,
                      softEdges.count + spikeTiles.count < Genome.maxBits
                else {
                    continue
                }

                if base.features[tile].contains(.spikes) {
                    baseGenome[softEdges.count + spikeTiles.count] = true
                    openFeatures[tile] = []
                }
                spikeTiles.append(x + y * base.width)
            }
        }
        var openLevel = base
        openLevel.edges = openEdges
        openLevel.features = openFeatures
        self.softEdges = softEdges
        self.spikeTiles = spikeTiles
        self.spikeBase = softEdges.count
        let limit = configuration.featureLimits.spikes
        let upper = min(max(limit.max, 0), spikeTiles.count)
        self.spikeRange = min(max(limit.min, 0), upper) ... upper
        self.baseGenome = baseGenome
        let compiled = CompiledLevel(openLevel)
        self.fixedMasks = compiled.wallMasks
        self.tileFlags = compiled.tileFlags
        self.entrance = compiled.entrance
        self.exit = compiled.exit
        self.pinnedMinotaur = base.isMinotaurStartPinned ? compiled.minotaurStart : nil
    }

    /// Edge bits plus spike bits.
    var totalBits: Int {
        spikeBase + spikeTiles.count
    }

    func compiled(_ genome: Genome, minotaur: Int) -> CompiledLevel {
        var masks = fixedMasks
        for (bit, soft) in softEdges.enumerated() where genome[bit] {
            masks[soft.tileA] |= soft.bitA
            masks[soft.tileB] |= soft.bitB
        }
        var flags = tileFlags
        for (offset, tile) in spikeTiles.enumerated() where genome[spikeBase + offset] {
            flags[tile] |= TileFeatures.spikes.rawValue
        }
        return CompiledLevel(width: base.width, height: base.height, wallMasks: masks, tileFlags: flags, entrance: entrance, exit: exit, minotaurStart: minotaur)
    }

    // MARK: Genome operators

    func spikeCount(_ genome: Genome) -> Int {
        (0 ..< spikeTiles.count).count(where: { genome[spikeBase + $0] })
    }

    /// Random walls at the configured density and a random spike count
    /// within the limits.
    func randomGenome(rng: inout SplitMix64) -> Genome {
        var genome = Genome.random(bitCount: softEdges.count, density: configuration.initialWallDensity, using: &rng)
        let target = spikeRange.lowerBound + rng.below(spikeRange.count)
        for _ in 0 ..< target {
            addSpike(&genome, rng: &rng)
        }
        return genome
    }

    /// Flips a few soft walls, and sometimes adds, removes or moves a spike.
    func mutate(_ genome: inout Genome, rng: inout SplitMix64) {
        if !softEdges.isEmpty {
            let flips = 1 + rng.below(max(configuration.maxMutationFlips, 1))
            for _ in 0 ..< flips {
                genome.flip(rng.below(softEdges.count))
            }
        }
        guard spikeRange.upperBound > 0, rng.unit() < 0.5 else {
            return
        }

        let count = spikeCount(genome)
        switch rng.below(3) {
        case 0 where count < spikeRange.upperBound:
            addSpike(&genome, rng: &rng)
        case 1 where count > spikeRange.lowerBound:
            removeSpike(&genome, rng: &rng)
        default:
            if count > 0 {
                removeSpike(&genome, rng: &rng)
                addSpike(&genome, rng: &rng)
            }
        }
    }

    /// Brings the spike count back inside the limits (crossover can push it
    /// out), adding or removing at random.
    func repair(_ genome: inout Genome, rng: inout SplitMix64) {
        var count = spikeCount(genome)
        while count > spikeRange.upperBound {
            removeSpike(&genome, rng: &rng)
            count -= 1
        }
        while count < spikeRange.lowerBound {
            addSpike(&genome, rng: &rng)
            count += 1
        }
    }

    private func addSpike(_ genome: inout Genome, rng: inout SplitMix64) {
        let free = (0 ..< spikeTiles.count).filter { !genome[spikeBase + $0] }
        if !free.isEmpty {
            genome[spikeBase + free[rng.below(free.count)]] = true
        }
    }

    private func removeSpike(_ genome: inout Genome, rng: inout SplitMix64) {
        let placed = (0 ..< spikeTiles.count).filter { genome[spikeBase + $0] }
        if !placed.isEmpty {
            genome[spikeBase + placed[rng.below(placed.count)]] = false
        }
    }

    func evaluate(_ genomes: [Genome], workspaces: [SolverWorkspace]) -> [Candidate] {
        let count = genomes.count
        let buffer = UnsafeMutableBufferPointer<Candidate>.allocate(capacity: count)
        defer {
            buffer.deallocate()
        }
        let shared = UnsafeSendable(value: (buffer, workspaces, genomes, self))
        let work: @Sendable (Int) -> Void = { worker in
            let (buffer, workspaces, genomes, problem) = shared.value
            var index = worker
            while index < count {
                (buffer.baseAddress! + index).initialize(to: problem.evaluate(genomes[index], workspace: workspaces[worker]))
                index += workspaces.count
            }
        }
        // Workers are dedicated threads, and the calling thread takes a share
        // itself. Not GCD: when several runs block threads in a wait (as tests
        // do), GCD's capped pools stop adding threads and the run deadlocks.
        // Not `concurrentPerform`: it inherits the caller's QoS, and callers on
        // low-QoS threads were measured ~25× slower.
        let finished = DispatchSemaphore(value: 0)
        for worker in 1 ..< workspaces.count {
            let thread = Thread {
                work(worker)
                finished.signal()
            }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        work(0)
        for _ in 1 ..< workspaces.count {
            finished.wait()
        }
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
            // The reachability scan is the costly part, so starts compete
            // without it and only the winner gets its lostness points.
            guard let statistics = workspace.routeStatistics(from: state, weights: configuration.weights, reachability: false) else {
                continue
            }

            let candidate = Candidate(genome: genome, minotaur: minotaur, fitness: fitness(statistics), statistics: statistics)
            if Candidate.ranksAbove(candidate, best) {
                best = candidate
            }
        }
        if best.statistics != nil,
           let statistics = workspace.routeStatistics(from: GameState(theseus: UInt8(entrance), minotaur: UInt8(best.minotaur)), weights: configuration.weights)
        {
            best = Candidate(genome: genome, minotaur: best.minotaur, fitness: fitness(statistics), statistics: statistics)
        }
        return best
    }

    func fitness(_ statistics: RouteStatistics) -> Int {
        if statistics.turns < configuration.minTurns
            || statistics.minotaurActiveRatio < configuration.minMinotaurActiveRatio
            || statistics.decisionRatio < configuration.minDecisionRatio
        {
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
        for (offset, tile) in spikeTiles.enumerated() {
            let position = Tile(x: tile % base.width, y: tile / base.width)
            if candidate.genome[spikeBase + offset] {
                level.features[position].insert(.spikes)
            } else {
                level.features[position].remove(.spikes)
            }
        }
        level.minotaurStart = Tile(x: candidate.minotaur % base.width, y: candidate.minotaur / base.width)
        level.solverSummary = statistics.summary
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
