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

        var linked: PlateTable.LinkedEdge {
            PlateTable.LinkedEdge(tileA: tileA, bitA: bitA, tileB: tileB, bitB: bitB)
        }
    }

    let base: Level
    let configuration: GeneratorConfiguration
    let softEdges: [SoftEdge]
    /// Wall masks with every soft edge open (boundary and locked walls set).
    let fixedMasks: [UInt8]
    /// Tile feature flags with every generator-managed spike and plate
    /// removed (locked tiles keep theirs).
    let tileFlags: [UInt8]
    /// Compact tiles where the generator may place or remove a spike or a
    /// plate: not locked, not a door tile, and holding no locked or other
    /// feature (the generator never stacks features;
    /// `docs/features/feature-locks-and-limits.md`).
    let spikeTiles: [Int]
    /// `isFreeTile[tile]`: the tile is in `spikeTiles`.
    let isFreeTile: [Bool]
    /// Genome bit of the first spike tile; edge bits come first.
    let spikeBase: Int
    /// Allowed count of generator-managed spikes.
    let spikeRange: ClosedRange<Int>
    /// Locked plates: fixed tile, links and rest states.
    let fixedPlates: [(tile: Int, edges: [PlateTable.LinkedEdge])]
    /// Unlocked plates with locked links occupy the first genome plate
    /// slots; they keep their tile and these links.
    let pinnedLinks: [[Edge]]
    /// Allowed count of generator-managed plates (pinned ones included).
    let plateRange: ClosedRange<Int>
    /// Allowed count of generator-managed links per plate.
    let linkRange: ClosedRange<Int>
    let baseGenome: Genome
    let entrance: Int
    let exit: Int
    let pinnedMinotaur: Int?
    /// The base level's newer mechanics (fixed for every candidate).
    let mechanics: MechanicsTable?
    /// The base level with soft walls open and generator-managed features
    /// removed: candidates with generated tile mechanics compile their
    /// mechanics table from it.
    let openLevel: Level
    /// Allowed count of generated tile mechanics, per kind.
    let tileRanges: [ClosedRange<Int>]

    var generatesTiles: Bool {
        tileRanges.contains { $0.upperBound > 0 }
    }

    /// A wall side where the generator may hang a Medusa face.
    struct Mount: Sendable {
        let face: MedusaFace
        /// Compact tile the face looks into.
        let tile: Int
        let bit: UInt8
        /// Soft-edge index of its wall (forced to a wall while the face is
        /// there), or -1 on the outer wall.
        let soft: Int
    }

    /// Every wall side a generated face may use: unlocked tile, not a door,
    /// and a soft interior wall or the outer wall.
    let mounts: [Mount]
    /// Faces of locked faces, per compact tile.
    let fixedFaceMasks: [UInt8]
    /// Allowed count of generator-managed faces.
    let medusaRange: ClosedRange<Int>

    var pinnedCount: Int {
        pinnedLinks.count
    }

    init(base: Level, configuration: GeneratorConfiguration) {
        self.base = base
        self.configuration = configuration
        let width = base.width
        let features = base.features

        // Edges linked to locked plates are fixed, like locked walls.
        var fixedLinkEdges = Set<Edge>()
        for plate in features.plates where features.isLocked(plate) {
            fixedLinkEdges.formUnion(features.links(of: plate))
        }
        // A face is locked when its wall is locked or the tile it looks into
        // is; a locked face's wall stays put.
        func isLockedFace(_ face: MedusaFace) -> Bool {
            features.isLocked(face.tile) || (base.edges.isInterior(face.edge) && base.edges.lock(face.edge) != .soft)
        }
        for face in features.medusas where isLockedFace(face) && base.edges.isInterior(face.edge) {
            fixedLinkEdges.insert(face.edge)
        }
        // The newer mechanisms are designer-placed and fixed: the generator
        // never touches the edges they own (toggle links, gates, turnstile
        // arms, auto-turnstile blocks, moving-floor paths).
        let mechanisms = features.mechanisms
        fixedLinkEdges.formUnion(mechanisms.reservedEdges)
        fixedLinkEdges.formUnion(mechanisms.gates.map(\.edge))
        fixedLinkEdges.formUnion(mechanisms.toggleLinks.map(\.edge.edge))
        for floor in mechanisms.movingFloors {
            for tile in floor.path {
                for side in Direction.allCases where floor.path.contains(tile.moved(side)) {
                    fixedLinkEdges.insert(Edge(tile: tile, side: side))
                }
            }
        }
        // Their tiles are never free for generated spikes and plates.
        let mechanismTiles = mechanisms.reservedTiles.union(mechanisms.grooves.flatMap(\.tiles))

        var softEdges: [SoftEdge] = []
        var softIndex: [Edge: Int] = [:]
        var baseGenome = Genome()
        var openEdges = base.edges
        for edge in base.edges.interiorEdges where base.edges.lock(edge) == .soft && !fixedLinkEdges.contains(edge) {
            guard softEdges.count < Genome.maxBits else {
                break
            }

            if base.edges.hasWall(edge) {
                baseGenome[softEdges.count] = true
            }
            let neighbor = edge.neighbor
            softIndex[edge] = softEdges.count
            softEdges.append(SoftEdge(
                tileA: edge.tile.x + edge.tile.y * width,
                bitA: edge.side.bit,
                tileB: neighbor.x + neighbor.y * width,
                bitB: edge.side.opposite.bit,
                edge: edge,
            ))
            openEdges.setWall(edge, false)
        }

        // Free tiles (spike bits follow the edge bits; plates use the same tiles).
        var spikeTiles: [Int] = []
        var isFreeTile = [Bool](repeating: false, count: base.width * base.height)
        var openFeatures = features
        for y in 0 ..< base.height {
            for x in 0 ..< base.width {
                let tile = Tile(x: x, y: y)
                let others = features[tile].subtracting([.spikes, .plate])
                guard !features.isLocked(tile), tile != base.entrance.tile, tile != base.exit.tile, others.isEmpty, !mechanismTiles.contains(tile),
                      softEdges.count + spikeTiles.count < Genome.maxBits
                else {
                    continue
                }

                if features[tile].contains(.spikes), !features[tile].contains(.plate) {
                    baseGenome[softEdges.count + spikeTiles.count] = true
                }
                openFeatures[tile] = []
                isFreeTile[x + y * width] = true
                spikeTiles.append(x + y * width)
            }
        }

        // Plates: locked ones are fixed; unlocked ones become genes, those
        // with a locked link pinned in the first slots.
        var fixedPlates: [(tile: Int, edges: [PlateTable.LinkedEdge])] = []
        var pinned: [(gene: PlateGene, links: [Edge])] = []
        var free: [PlateGene] = []
        for plate in features.plates {
            let compact = plate.x + plate.y * width
            if features.isLocked(plate) {
                fixedPlates.append((compact, features.links(of: plate).map { PlateTable.LinkedEdge($0, width: width) }))
                continue
            }

            guard isFreeTile[compact] else {
                continue
            }

            var gene = PlateGene()
            gene.tile = UInt8(compact)
            var lockedLinks: [Edge] = []
            for edge in features.links(of: plate) {
                if let index = softIndex[edge] {
                    gene.addLink(UInt16(index))
                } else {
                    lockedLinks.append(edge)
                }
            }
            if lockedLinks.isEmpty {
                free.append(gene)
            } else {
                pinned.append((gene, lockedLinks))
            }
        }
        let genes = Array((pinned.map(\.gene) + free).prefix(Genome.maxPlates))
        for (slot, gene) in genes.enumerated() {
            baseGenome.plates[slot] = gene
        }
        baseGenome.plateCount = genes.count

        // Medusa faces: locked ones are fixed; the rest become genes.
        var mounts: [Mount] = []
        var mountIndex: [MedusaFace: Int] = [:]
        for y in 0 ..< base.height {
            for x in 0 ..< base.width {
                let tile = Tile(x: x, y: y)
                guard !features.isLocked(tile) else {
                    continue
                }

                for side in Direction.allCases {
                    let face = MedusaFace(tile: tile, side: side)
                    let door = Door(tile: tile, side: side)
                    guard door != base.entrance, door != base.exit else {
                        continue
                    }

                    let soft: Int
                    if base.edges.isInterior(face.edge) {
                        guard let index = softIndex[face.edge] else {
                            continue
                        }

                        soft = index
                    } else {
                        soft = -1
                    }
                    mountIndex[face] = mounts.count
                    mounts.append(Mount(face: face, tile: x + y * width, bit: side.bit, soft: soft))
                }
            }
        }
        var medusaGenes: [UInt16] = []
        for face in features.medusas where !isLockedFace(face) {
            openFeatures.setMedusa(face, false)
            if let index = mountIndex[face], medusaGenes.count < Genome.maxPlates {
                medusaGenes.append(UInt16(index))
            }
        }
        for (slot, mount) in medusaGenes.enumerated() {
            baseGenome.medusas[slot] = mount
        }
        baseGenome.medusaCount = medusaGenes.count
        self.mounts = mounts
        let medusaLimit = configuration.featureLimits.medusas
        let medusaUpper = min(max(medusaLimit.max, 0), Genome.maxPlates, mounts.count)
        self.medusaRange = min(max(medusaLimit.min, 0), medusaUpper) ... medusaUpper

        var openLevel = base
        openLevel.edges = openEdges
        openLevel.features = openFeatures
        self.softEdges = softEdges
        self.spikeTiles = spikeTiles
        self.isFreeTile = isFreeTile
        self.spikeBase = softEdges.count
        let limit = configuration.featureLimits.spikes
        let upper = min(max(limit.max, 0), spikeTiles.count)
        self.spikeRange = min(max(limit.min, 0), upper) ... upper
        self.fixedPlates = fixedPlates
        self.pinnedLinks = Array(pinned.map(\.links).prefix(Genome.maxPlates))
        let pinnedCount = min(pinned.count, Genome.maxPlates)
        let plates = configuration.featureLimits.plates
        let plateUpper = max(min(plates.max, Genome.maxPlates, spikeTiles.count), pinnedCount)
        self.plateRange = min(max(plates.min, pinnedCount), plateUpper) ... plateUpper
        let links = configuration.plateLinks
        let linkUpper = min(max(links.max, 0), PlateGene.maxLinks)
        self.linkRange = min(max(links.min, 0), linkUpper) ... linkUpper
        self.baseGenome = baseGenome
        let compiled = CompiledLevel(openLevel)
        self.fixedMasks = compiled.wallMasks
        self.tileFlags = compiled.tileFlags
        self.fixedFaceMasks = compiled.faceMasks
        self.entrance = compiled.entrance
        self.exit = compiled.exit
        self.pinnedMinotaur = base.isMinotaurStartPinned ? compiled.minotaurStart : nil
        self.mechanics = compiled.mechanics
        self.openLevel = openLevel
        let freeCount = spikeTiles.count
        self.tileRanges = TileGeneKind.allCases.map { kind in
            let limit = configuration.featureLimits.limit(kind)
            let upper = min(max(limit.max, 0), Genome.maxPlates, kind == .teleporter ? freeCount / 2 : freeCount)
            return min(max(limit.min, 0), upper) ... upper
        }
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
        var plates: PlateTable?
        if !fixedPlates.isEmpty || genome.plateCount > 0 {
            var entries = fixedPlates
            for slot in 0 ..< genome.plateCount {
                let gene = genome.plates[slot]
                var edges = slot < pinnedCount ? pinnedLinks[slot].map { PlateTable.LinkedEdge($0, width: base.width) } : []
                for index in 0 ..< Int(gene.linkCount) {
                    edges.append(softEdges[Int(gene.links[index])].linked)
                }
                entries.append((Int(gene.tile), edges))
                flags[Int(gene.tile)] |= TileFeatures.plate.rawValue
            }
            plates = PlateTable(tileCount: base.width * base.height, plates: entries)
        }
        var mechanics = mechanics
        if genome.tileCount > 0 {
            var level = openLevel
            for slot in 0 ..< genome.tileCount {
                apply(genome.tiles[slot], to: &level)
            }
            for (bit, soft) in softEdges.enumerated() where genome[bit] {
                level.edges.setWall(soft.edge, true)
            }
            let table = MechanicsTable(level)
            mechanics = table
            for slot in 0 ..< genome.tileCount {
                let gene = genome.tiles[slot]
                flags[gene.tile] |= Self.flag(gene.kind)
                if gene.kind == .teleporter {
                    flags[gene.parameter] |= TileFeatures.teleporter.rawValue
                }
            }
        }
        var faces: [UInt8]?
        if genome.medusaCount > 0 || fixedFaceMasks.contains(where: { $0 != 0 }) {
            var masks = fixedFaceMasks
            for slot in 0 ..< genome.medusaCount {
                let mount = mounts[Int(genome.medusas[slot])]
                masks[mount.tile] |= mount.bit
            }
            faces = masks
        }
        return CompiledLevel(
            width: base.width,
            height: base.height,
            wallMasks: masks,
            tileFlags: flags,
            plates: plates,
            faceMasks: faces,
            entrance: entrance,
            exit: exit,
            minotaurStart: minotaur,
            mechanics: mechanics,
        )
    }

    // MARK: Tile genes

    static func flag(_ kind: TileGeneKind) -> UInt8 {
        switch kind {
        case .crumbling: TileFeatures.crumbling.rawValue
        case .ice: TileFeatures.ice.rawValue
        case .conveyor: TileFeatures.conveyor.rawValue
        case .teleporter: TileFeatures.teleporter.rawValue
        }
    }

    /// Writes a tile gene's feature into `level`.
    func apply(_ gene: TileGene, to level: inout Level) {
        let width = base.width
        let tile = Tile(x: gene.tile % width, y: gene.tile / width)
        switch gene.kind {
        case .crumbling: level.features[tile].insert(.crumbling)
        case .ice: level.features[tile].insert(.ice)
        case .conveyor: level.features.setConveyor(tile, Direction(rawValue: UInt8(gene.parameter & 3)) ?? .east)
        case .teleporter: level.features.pairTeleporters(tile, Tile(x: gene.parameter % width, y: gene.parameter / width))
        }
    }

    /// Tiles taken by plates, spikes and tile genes (teleporter partners too).
    private func takenTiles(_ genome: Genome) -> Set<Int> {
        var taken = plateTiles(genome)
        for (offset, tile) in spikeTiles.enumerated() where genome[spikeBase + offset] {
            taken.insert(tile)
        }
        for slot in 0 ..< genome.tileCount {
            taken.insert(genome.tiles[slot].tile)
            if genome.tiles[slot].kind == .teleporter {
                taken.insert(genome.tiles[slot].parameter)
            }
        }
        return taken
    }

    private func tileGeneCount(_ genome: Genome, _ kind: TileGeneKind) -> Int {
        (0 ..< genome.tileCount).count { genome.tiles[$0].kind == kind }
    }

    @discardableResult
    private func addTileGene(_ genome: inout Genome, kind: TileGeneKind, rng: inout SplitMix64) -> Bool {
        guard genome.tileCount < Genome.maxPlates else {
            return false
        }

        let taken = takenTiles(genome)
        let free = spikeTiles.filter { !taken.contains($0) && $0 != pinnedMinotaur }
        guard !free.isEmpty else {
            return false
        }

        let tile = free[rng.below(free.count)]
        var parameter = 0
        switch kind {
        case .conveyor:
            parameter = rng.below(4)

        case .teleporter:
            let partners = free.filter { $0 != tile }
            guard !partners.isEmpty else {
                return false
            }

            parameter = partners[rng.below(partners.count)]

        default:
            break
        }
        genome.tiles[genome.tileCount] = TileGene(tile: tile, kind: kind, parameter: parameter)
        genome.tileCount += 1
        return true
    }

    private func removeTileGene(_ genome: inout Genome, slot: Int) {
        for index in slot ..< genome.tileCount - 1 {
            genome.tiles[index] = genome.tiles[index + 1]
        }
        genome.tileCount -= 1
    }

    private func mutateTiles(_ genome: inout Genome, rng: inout SplitMix64) {
        let kinds = TileGeneKind.allCases.filter { tileRanges[Int($0.rawValue)].upperBound > 0 }
        guard let kind = kinds.isEmpty ? nil : kinds[rng.below(kinds.count)] else {
            return
        }

        let range = tileRanges[Int(kind.rawValue)]
        let count = tileGeneCount(genome, kind)
        let slots = (0 ..< genome.tileCount).filter { genome.tiles[$0].kind == kind }
        switch rng.below(4) {
        case 0 where count < range.upperBound:
            addTileGene(&genome, kind: kind, rng: &rng)

        case 1 where count > range.lowerBound && !slots.isEmpty:
            removeTileGene(&genome, slot: slots[rng.below(slots.count)])

        case 2 where kind == .conveyor && !slots.isEmpty:
            // Turn a belt.
            let slot = slots[rng.below(slots.count)]
            let gene = genome.tiles[slot]
            genome.tiles[slot] = TileGene(tile: gene.tile, kind: .conveyor, parameter: (gene.parameter + 1 + rng.below(3)) & 3)

        default:
            if !slots.isEmpty {
                removeTileGene(&genome, slot: slots[rng.below(slots.count)])
                addTileGene(&genome, kind: kind, rng: &rng)
            }
        }
    }

    /// Tile genes on free, distinct tiles (never under a plate or a spike),
    /// within each kind's limits.
    private func repairTiles(_ genome: inout Genome, rng: inout SplitMix64) {
        var used = plateTiles(genome)
        var slot = 0
        while slot < genome.tileCount {
            let gene = genome.tiles[slot]
            var tiles = [gene.tile]
            if gene.kind == .teleporter {
                tiles.append(gene.parameter)
            }
            let ok = tiles.allSatisfy { $0 < isFreeTile.count && isFreeTile[$0] && !used.contains($0) && $0 != pinnedMinotaur } && Set(tiles).count == tiles.count
                && tileRanges[Int(gene.kind.rawValue)].upperBound > 0
            if ok {
                used.formUnion(tiles)
                slot += 1
            } else {
                removeTileGene(&genome, slot: slot)
            }
        }
        for kind in TileGeneKind.allCases {
            let range = tileRanges[Int(kind.rawValue)]
            var slots = (0 ..< genome.tileCount).filter { genome.tiles[$0].kind == kind }
            while slots.count > range.upperBound {
                removeTileGene(&genome, slot: slots[rng.below(slots.count)])
                slots = (0 ..< genome.tileCount).filter { genome.tiles[$0].kind == kind }
            }
            var count = slots.count
            while count < range.lowerBound {
                guard addTileGene(&genome, kind: kind, rng: &rng) else {
                    break
                }

                count += 1
            }
        }
        // No spike under a tile gene.
        for slot in 0 ..< genome.tileCount {
            for tile in [genome.tiles[slot].tile] + (genome.tiles[slot].kind == .teleporter ? [genome.tiles[slot].parameter] : []) {
                if let offset = spikeTiles.firstIndex(of: tile) {
                    genome[spikeBase + offset] = false
                }
            }
        }
    }

    // MARK: Genome operators

    func spikeCount(_ genome: Genome) -> Int {
        (0 ..< spikeTiles.count).count(where: { genome[spikeBase + $0] })
    }

    /// Random walls at the configured density, and random spike and plate
    /// counts within the limits.
    func randomGenome(rng: inout SplitMix64) -> Genome {
        var genome = Genome.random(bitCount: softEdges.count, density: configuration.initialWallDensity, using: &rng)
        // Pinned plates are always present.
        for slot in 0 ..< pinnedCount {
            genome.plates[slot] = baseGenome.plates[slot]
        }
        genome.plateCount = pinnedCount
        // No draw when the count is fixed, so plate-free runs keep the same
        // random sequence (and results) as before plates existed.
        let plateTarget = plateRange.count > 1 ? plateRange.lowerBound + rng.below(plateRange.count) : plateRange.lowerBound
        while genome.plateCount < plateTarget {
            addPlate(&genome, rng: &rng)
        }
        if medusaRange.upperBound > 0 {
            let faces = medusaRange.lowerBound + rng.below(medusaRange.count)
            for _ in 0 ..< faces {
                addMedusa(&genome, rng: &rng)
            }
        }
        let target = spikeRange.lowerBound + rng.below(spikeRange.count)
        for _ in 0 ..< target {
            addSpike(&genome, rng: &rng)
        }
        if generatesTiles {
            for kind in TileGeneKind.allCases {
                let range = tileRanges[Int(kind.rawValue)]
                guard range.upperBound > 0 else {
                    continue
                }

                for _ in 0 ..< range.lowerBound + rng.below(range.count) {
                    addTileGene(&genome, kind: kind, rng: &rng)
                }
            }
        }
        return genome
    }

    /// Flips a few soft walls (including plate doors and gates), and
    /// sometimes adds, removes or moves a spike, a plate or a plate link.
    func mutate(_ genome: inout Genome, rng: inout SplitMix64) {
        if !softEdges.isEmpty {
            let flips = 1 + rng.below(max(configuration.maxMutationFlips, 1))
            for _ in 0 ..< flips {
                genome.flip(rng.below(softEdges.count))
            }
        }
        if plateRange.upperBound > 0, rng.unit() < 0.5 {
            mutatePlates(&genome, rng: &rng)
        }
        if generatesTiles, rng.unit() < 0.5 {
            mutateTiles(&genome, rng: &rng)
        }
        if medusaRange.upperBound > 0, rng.unit() < 0.5 {
            switch rng.below(3) {
            case 0 where genome.medusaCount < medusaRange.upperBound:
                addMedusa(&genome, rng: &rng)
            case 1 where genome.medusaCount > medusaRange.lowerBound:
                removeMedusa(&genome, slot: rng.below(genome.medusaCount))
            default:
                if genome.medusaCount > 0 {
                    removeMedusa(&genome, slot: rng.below(genome.medusaCount))
                    addMedusa(&genome, rng: &rng)
                }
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

    private func mutatePlates(_ genome: inout Genome, rng: inout SplitMix64) {
        let movable = genome.plateCount - pinnedCount
        switch rng.below(6) {
        case 0 where genome.plateCount < plateRange.upperBound:
            addPlate(&genome, rng: &rng)

        case 1 where genome.plateCount > plateRange.lowerBound && movable > 0:
            removePlate(&genome, slot: pinnedCount + rng.below(movable))

        case 2 where movable > 0:
            // Move: links out of reach are dropped and topped up by repair.
            if let tile = randomFreePlateTile(genome, rng: &rng) {
                genome.plates[pinnedCount + rng.below(movable)].tile = UInt8(tile)
            }

        case 3 where genome.plateCount > 0:
            let slot = rng.below(genome.plateCount)
            addLink(&genome, slot: slot, rng: &rng)

        case 4 where genome.plateCount > 0:
            let slot = rng.below(genome.plateCount)
            if genome.plates[slot].linkCount > 0 {
                genome.plates[slot].removeLink(at: rng.below(Int(genome.plates[slot].linkCount)))
            }

        default:
            guard genome.plateCount > 0 else {
                return
            }

            let slot = rng.below(genome.plateCount)
            if genome.plates[slot].linkCount > 0 {
                genome.plates[slot].removeLink(at: rng.below(Int(genome.plates[slot].linkCount)))
                addLink(&genome, slot: slot, rng: &rng)
            }
        }
    }

    /// Restores every invariant crossover and mutation can break: plates on
    /// free, distinct tiles; links within reach and on one plate each;
    /// plate, link and spike counts within the limits; no spike under a plate.
    func repair(_ genome: inout Genome, rng: inout SplitMix64) {
        if plateRange.upperBound > 0 || genome.plateCount > 0 {
            repairPlates(&genome, rng: &rng)
        }
        if medusaRange.upperBound > 0 || genome.medusaCount > 0 {
            repairMedusas(&genome, rng: &rng)
        }
        repairSpikes(&genome, rng: &rng)
        if generatesTiles || genome.tileCount > 0 {
            repairTiles(&genome, rng: &rng)
        }
    }

    /// Faces on distinct mounts, never on a plate's link, within the
    /// limits, each keeping its wall.
    private func repairMedusas(_ genome: inout Genome, rng: inout SplitMix64) {
        var slot = 0
        while slot < genome.medusaCount {
            let mount = Int(genome.medusas[slot])
            let clash = (0 ..< slot).contains { genome.medusas[$0] == genome.medusas[slot] }
            if mount >= mounts.count || clash || isLinked(mounts[mount].soft, genome) {
                removeMedusa(&genome, slot: slot)
            } else {
                slot += 1
            }
        }
        while genome.medusaCount > medusaRange.upperBound {
            removeMedusa(&genome, slot: rng.below(genome.medusaCount))
        }
        while genome.medusaCount < medusaRange.lowerBound {
            guard addMedusa(&genome, rng: &rng) else {
                break
            }
        }
        // A face keeps its wall.
        for slot in 0 ..< genome.medusaCount {
            let soft = mounts[Int(genome.medusas[slot])].soft
            if soft >= 0 {
                genome[soft] = true
            }
        }
    }

    private func isLinked(_ soft: Int, _ genome: Genome) -> Bool {
        soft >= 0 && (0 ..< genome.plateCount).contains { genome.plates[$0].hasLink(UInt16(soft)) }
    }

    @discardableResult
    private func addMedusa(_ genome: inout Genome, rng: inout SplitMix64) -> Bool {
        guard genome.medusaCount < Genome.maxPlates else {
            return false
        }

        var candidates: [Int] = []
        for (index, mount) in mounts.enumerated() where !genome.hasMedusa(UInt16(index)) && !isLinked(mount.soft, genome) {
            candidates.append(index)
        }
        guard !candidates.isEmpty else {
            return false
        }

        genome.medusas[genome.medusaCount] = UInt16(candidates[rng.below(candidates.count)])
        genome.medusaCount += 1
        return true
    }

    private func removeMedusa(_ genome: inout Genome, slot: Int) {
        for index in slot ..< genome.medusaCount - 1 {
            genome.medusas[index] = genome.medusas[index + 1]
        }
        genome.medusaCount -= 1
    }

    private func repairPlates(_ genome: inout Genome, rng: inout SplitMix64) {
        // Plates on free, distinct tiles (pinned slots keep their tile).
        for slot in 0 ..< pinnedCount {
            genome.plates[slot].tile = baseGenome.plates[slot].tile
        }
        if genome.plateCount < pinnedCount {
            for slot in genome.plateCount ..< pinnedCount {
                genome.plates[slot] = baseGenome.plates[slot]
            }
            genome.plateCount = pinnedCount
        }
        var slot = pinnedCount
        while slot < genome.plateCount {
            let tile = Int(genome.plates[slot].tile)
            let clash = (0 ..< slot).contains { Int(genome.plates[$0].tile) == tile }
            if !isFreeTile[tile] || clash {
                removePlate(&genome, slot: slot)
            } else {
                slot += 1
            }
        }

        // Links within reach, each on one plate.
        var used = [Bool](repeating: false, count: softEdges.count)
        for slot in 0 ..< genome.plateCount {
            var index = 0
            while index < Int(genome.plates[slot].linkCount) {
                let link = Int(genome.plates[slot].links[index])
                if link >= softEdges.count || used[link] || !inReach(link, of: Int(genome.plates[slot].tile)) {
                    genome.plates[slot].removeLink(at: index)
                } else {
                    used[link] = true
                    index += 1
                }
            }
        }

        // Counts.
        while genome.plateCount > plateRange.upperBound, genome.plateCount > pinnedCount {
            removePlate(&genome, slot: pinnedCount + rng.below(genome.plateCount - pinnedCount))
        }
        while genome.plateCount < plateRange.lowerBound {
            guard addPlate(&genome, rng: &rng) else {
                break
            }
        }
        for slot in 0 ..< genome.plateCount {
            while Int(genome.plates[slot].linkCount) > linkRange.upperBound {
                genome.plates[slot].removeLink(at: rng.below(Int(genome.plates[slot].linkCount)))
            }
            while Int(genome.plates[slot].linkCount) < linkRange.lowerBound {
                guard addLink(&genome, slot: slot, rng: &rng) else {
                    break
                }
            }
        }
    }

    private func repairSpikes(_ genome: inout Genome, rng: inout SplitMix64) {
        // Spikes: never under a plate, and within the limits.
        for slot in 0 ..< genome.plateCount {
            if let offset = spikeTiles.firstIndex(of: Int(genome.plates[slot].tile)) {
                genome[spikeBase + offset] = false
            }
        }
        var count = spikeCount(genome)
        while count > spikeRange.upperBound {
            removeSpike(&genome, rng: &rng)
            count -= 1
        }
        while count < spikeRange.lowerBound {
            guard addSpike(&genome, rng: &rng) else {
                break
            }

            count += 1
        }
    }

    /// Whether soft edge `link` is within the link reach of `tile`.
    private func inReach(_ link: Int, of tile: Int) -> Bool {
        let soft = softEdges[link]
        let width = base.width
        let x = tile % width, y = tile / width
        let distanceA = abs(soft.tileA % width - x) + abs(soft.tileA / width - y)
        let distanceB = abs(soft.tileB % width - x) + abs(soft.tileB / width - y)
        return min(distanceA, distanceB) <= max(configuration.plateLinkReach, 0)
    }

    private func plateTiles(_ genome: Genome) -> Set<Int> {
        Set((0 ..< genome.plateCount).map { Int(genome.plates[$0].tile) })
    }

    private func randomFreePlateTile(_ genome: Genome, rng: inout SplitMix64) -> Int? {
        var taken = plateTiles(genome)
        for slot in 0 ..< genome.tileCount {
            taken.insert(genome.tiles[slot].tile)
            if genome.tiles[slot].kind == .teleporter {
                taken.insert(genome.tiles[slot].parameter)
            }
        }
        let free = spikeTiles.enumerated().filter { !taken.contains($0.element) && !genome[spikeBase + $0.offset] }.map(\.element)
        return free.isEmpty ? nil : free[rng.below(free.count)]
    }

    @discardableResult
    private func addPlate(_ genome: inout Genome, rng: inout SplitMix64) -> Bool {
        guard genome.plateCount < Genome.maxPlates, let tile = randomFreePlateTile(genome, rng: &rng) else {
            return false
        }

        var gene = PlateGene()
        gene.tile = UInt8(tile)
        genome.plates[genome.plateCount] = gene
        genome.plateCount += 1
        let target = linkRange.lowerBound + rng.below(linkRange.count)
        for _ in 0 ..< target {
            addLink(&genome, slot: genome.plateCount - 1, rng: &rng)
        }
        return true
    }

    private func removePlate(_ genome: inout Genome, slot: Int) {
        for index in slot ..< genome.plateCount - 1 {
            genome.plates[index] = genome.plates[index + 1]
        }
        genome.plateCount -= 1
    }

    /// Links a random soft edge within reach that no plate uses yet.
    @discardableResult
    private func addLink(_ genome: inout Genome, slot: Int, rng: inout SplitMix64) -> Bool {
        guard Int(genome.plates[slot].linkCount) < PlateGene.maxLinks else {
            return false
        }

        let tile = Int(genome.plates[slot].tile)
        var candidates: [Int] = []
        for link in 0 ..< softEdges.count where inReach(link, of: tile) {
            let taken = (0 ..< genome.plateCount).contains { genome.plates[$0].hasLink(UInt16(link)) }
            if !taken {
                candidates.append(link)
            }
        }
        guard !candidates.isEmpty else {
            return false
        }

        genome.plates[slot].addLink(UInt16(candidates[rng.below(candidates.count)]))
        return true
    }

    @discardableResult
    private func addSpike(_ genome: inout Genome, rng: inout SplitMix64) -> Bool {
        let taken = takenTiles(genome)
        let free = (0 ..< spikeTiles.count).filter { !genome[spikeBase + $0] && !taken.contains(spikeTiles[$0]) }
        guard !free.isEmpty else {
            return false
        }

        genome[spikeBase + free[rng.below(free.count)]] = true
        return true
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
            let state = level.initialState(minotaur: minotaur)
            // The reachability scan and route replay are the costly part, so
            // starts compete without them; only the winner gets its lostness
            // points and its unused-element penalty.
            guard let statistics = workspace.routeStatistics(from: state, weights: configuration.weights, levelWide: false) else {
                continue
            }

            let candidate = Candidate(genome: genome, minotaur: minotaur, fitness: fitness(statistics), statistics: statistics)
            if Candidate.ranksAbove(candidate, best) {
                best = candidate
            }
        }
        if best.statistics != nil,
           let statistics = workspace.routeStatistics(from: level.initialState(minotaur: best.minotaur), weights: configuration.weights)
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
        // Plates: unlocked ones are replaced by the genes (removing a plate
        // removes its links); pinned genes get their locked links back.
        for plate in base.features.plates where !base.features.isLocked(plate) {
            level.features[plate].remove(.plate)
        }
        let genome = candidate.genome
        for slot in 0 ..< genome.plateCount {
            let gene = genome.plates[slot]
            let tile = Tile(x: Int(gene.tile) % base.width, y: Int(gene.tile) / base.width)
            level.features[tile].insert(.plate)
            let pinned = slot < pinnedCount ? pinnedLinks[slot] : []
            for edge in pinned {
                level.features.setLink(edge, to: tile)
            }
            for index in 0 ..< Int(gene.linkCount) {
                level.features.setLink(softEdges[Int(gene.links[index])].edge, to: tile)
            }
        }
        // Medusa faces: unlocked ones are replaced by the genes.
        for face in base.features.medusas where !base.features.isLocked(face.tile)
            && !(base.edges.isInterior(face.edge) && base.edges.lock(face.edge) != .soft)
        {
            level.features.setMedusa(face, false)
        }
        for slot in 0 ..< genome.medusaCount {
            level.features.setMedusa(mounts[Int(genome.medusas[slot])].face, true)
        }
        for slot in 0 ..< genome.tileCount {
            apply(genome.tiles[slot], to: &level)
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
