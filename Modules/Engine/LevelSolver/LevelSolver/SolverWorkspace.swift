//
//  SolverWorkspace.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel

/// Reusable scratch memory for ``LevelSolver``.
///
/// The solver runs on raw buffers, allocated once and grown on demand, so
/// solving thousands of candidate levels in the generator never touches the
/// allocator or ARC in the hot loop.
///
/// A state's index is `aux * n² + theseus * n + minotaur` over compact tile
/// indices (`n` tiles). `aux` is 0 when no spike is raised, or `d + 1` when
/// the raised spike is Theseus's neighbor in direction `d`. Under the spike
/// rules the only spike that can be up is the tile Theseus just left, so
/// that covers every reachable state with at most 5 × n² ≤ 327 680 indices.
/// Levels without spikes use `aux` 0 only.
///
/// Not thread-safe: use one workspace per thread. It is
/// `@unchecked Sendable` only so a pool can be handed to worker threads.
public final class SolverWorkspace: @unchecked Sendable {
    /// Sentinel for "no state" in `next`.
    static let noState = UInt32.max
    /// Sentinel for "can't reach the exit" in `dist`.
    static let unreachable: UInt16 = 0xFFFF
    static let noAction: UInt8 = 0xFF

    private(set) var capacity = 0
    /// Tile count of the level last solved.
    public private(set) var tileCount = 0
    /// Board width of the level last solved.
    private(set) var width = 0
    /// 1, or 5 when the level has spikes.
    public private(set) var auxCount = 1
    /// The level last solved (for replaying routes).
    private(set) var level: CompiledLevel?
    /// States in the last solve: the dense index range, or the states the
    /// forward solver found.
    private(set) var stateCount = 0
    /// The forward solver's state index (`nil` for dense solves).
    var sparse: SparseIndex?
    /// The forward solver hit ``maxStates`` and gave up (nothing is winnable).
    public internal(set) var overflowed = false
    /// The most states the forward solver explores before giving up (the
    /// level then counts as unsolvable). About 100 bytes each.
    public static let maxStates = 1_500_000

    /// Minotaur reply per state index (`MinotaurReply.raw`), where the
    /// index's `aux` names the raised spike blocking him.
    var reply: UnsafeMutablePointer<UInt16>
    /// Theseus's wall-only landing tile per `tile * 5 + action` (-1 when blocked).
    var landing: UnsafeMutablePointer<Int16>
    /// Successor per `state * 5 + action`.
    var next: UnsafeMutablePointer<UInt32>
    /// Packed turn info per edge (see `EdgeInfo`).
    var edgeInfo: UnsafeMutablePointer<UInt8>
    /// Turns to escape per state.
    var dist: UnsafeMutablePointer<UInt16>
    /// Pessimistic interest of the optimal route per state.
    var interest: UnsafeMutablePointer<UInt32>
    /// Best action per state.
    var best: UnsafeMutablePointer<UInt8>
    /// Packed choice info per winnable state (see `ChoiceInfo`).
    var choice: UnsafeMutablePointer<UInt8>
    /// Visit stamps for reachability scans (see `reachability(from:)`).
    var mark: UnsafeMutablePointer<UInt32>
    /// Queue for reachability scans.
    var scan: UnsafeMutablePointer<UInt32>
    private var markStamp: UInt32 = 0
    /// Reverse-edge CSR offsets (`stateCount + 1`).
    var inStart: UnsafeMutablePointer<UInt32>
    var inCursor: UnsafeMutablePointer<UInt32>
    /// Reverse edges: predecessor states.
    var preds: UnsafeMutablePointer<UInt32>
    /// BFS queue; after a solve it holds every winnable state in
    /// non-decreasing distance order.
    var queue: UnsafeMutablePointer<UInt32>
    var queueCount = 0

    public init() {
        self.reply = .allocate(capacity: 1)
        self.landing = .allocate(capacity: 256 * 5)
        self.next = .allocate(capacity: 1)
        self.edgeInfo = .allocate(capacity: 1)
        self.dist = .allocate(capacity: 1)
        self.interest = .allocate(capacity: 1)
        self.best = .allocate(capacity: 1)
        self.choice = .allocate(capacity: 1)
        self.mark = .allocate(capacity: 1)
        self.scan = .allocate(capacity: 1)
        self.inStart = .allocate(capacity: 1)
        self.inCursor = .allocate(capacity: 1)
        self.preds = .allocate(capacity: 1)
        self.queue = .allocate(capacity: 1)
    }

    deinit {
        landing.deallocate()
        deallocateStateBuffers()
    }

    private func deallocateStateBuffers() {
        reply.deallocate()
        next.deallocate()
        edgeInfo.deallocate()
        dist.deallocate()
        interest.deallocate()
        best.deallocate()
        choice.deallocate()
        mark.deallocate()
        scan.deallocate()
        inStart.deallocate()
        inCursor.deallocate()
        preds.deallocate()
        queue.deallocate()
    }

    /// Makes room for `level` (dense solves).
    func prepare(for level: CompiledLevel) {
        self.level = level
        tileCount = level.tileCount
        width = level.width
        auxCount = level.hasSpikes ? 5 : 1
        sparse = nil
        overflowed = false
        stateCount = auxCount * tileCount * tileCount
        reserve(stateCount)
    }

    /// Makes room for a forward solve of `level` with `states` states.
    func prepare(for level: CompiledLevel, sparse index: SparseIndex, states: Int) {
        self.level = level
        tileCount = level.tileCount
        width = level.width
        auxCount = 1
        sparse = index
        overflowed = false
        stateCount = states
        reserve(max(states, 1))
    }

    /// Grows the state buffers to hold `states` states.
    private func reserve(_ states: Int) {
        guard states > capacity else {
            return
        }

        deallocateStateBuffers()
        capacity = states
        reply = .allocate(capacity: states)
        next = .allocate(capacity: states * 5)
        edgeInfo = .allocate(capacity: states * 5)
        dist = .allocate(capacity: states)
        interest = .allocate(capacity: states)
        best = .allocate(capacity: states)
        choice = .allocate(capacity: states)
        mark = .allocate(capacity: states)
        mark.initialize(repeating: 0, count: states)
        markStamp = 0
        scan = .allocate(capacity: states)
        inStart = .allocate(capacity: states + 1)
        inCursor = .allocate(capacity: states)
        preds = .allocate(capacity: states * 5)
        queue = .allocate(capacity: states)
    }

    var indexer: StateIndexer {
        StateIndexer(tileCount: tileCount, width: width, auxCount: auxCount, sparse: sparse)
    }

    @inline(__always)
    func auxTile(_ aux: Int, of tile: Int) -> Int {
        indexer.auxTile(aux, of: tile)
    }

    func stateIndex(_ state: GameState) -> Int? {
        indexer.index(state)
    }

    // MARK: Queries on the last solve

    /// Turns until Theseus escapes from `state`, or `nil` if he can't.
    public func turnsToExit(from state: GameState) -> Int? {
        guard let index = stateIndex(state), dist[index] != Self.unreachable else {
            return nil
        }

        return Int(dist[index])
    }

    /// Interest of the pessimistic optimal route from `state`.
    public func interest(from state: GameState) -> Int? {
        guard let index = stateIndex(state), dist[index] != Self.unreachable else {
            return nil
        }

        return Int(interest[index])
    }

    /// The optimal action from `state` (ties go to the least interesting
    /// route), or `nil` if the state is terminal or unwinnable.
    public func bestAction(from state: GameState) -> Action? {
        guard let index = stateIndex(state) else {
            return nil
        }

        let raw = best[index]
        return raw == Self.noAction ? nil : Action(rawValue: raw)
    }

    /// Totals along the chosen optimal route from `state`. With
    /// `levelWide`, also scans every state reachable from `state` (lostness)
    /// and replays the route to see which elements it uses (unused elements
    /// are docked), adjusting the interest. The generator skips that while
    /// comparing Minotaur starts, then adds it for the winner.
    public func routeStatistics(from state: GameState, weights: InterestWeights, levelWide: Bool = true) -> RouteStatistics? {
        guard var index = stateIndex(state), dist[index] != Self.unreachable else {
            return nil
        }

        var statistics = RouteStatistics(turns: Int(dist[index]), interest: Int(interest[index]))
        let start = index
        var actions: [Action] = []
        while dist[index] > 0 {
            let action = Int(best[index])
            statistics.add(edgeInfo: edgeInfo[index * 5 + action], choice: choice[index])
            if levelWide {
                actions.append(Action(rawValue: UInt8(action)) ?? .wait)
            }
            index = Int(next[index * 5 + action])
        }
        if levelWide {
            statistics.addReachability(reachability(from: start), weights: weights)
            if let level {
                statistics.addUsage(ElementUsage.measure(level, start: state, actions: actions), weights: weights)
            }
        }
        return statistics
    }

    /// Counts the states reachable from state index `start` by legal,
    /// non-fatal turns, and how many of them can never win.
    func reachability(from start: Int) -> Reachability {
        markStamp &+= 1
        if markStamp == 0 {
            mark.update(repeating: 0, count: capacity)
            markStamp = 1
        }
        let stamp = markStamp
        mark[start] = stamp
        scan[0] = UInt32(truncatingIfNeeded: start)
        var head = 0
        var tail = 1
        var doomed = 0
        while head < tail {
            let state = Int(scan[head])
            head += 1
            if dist[state] == Self.unreachable {
                doomed += 1
            }
            let base = state * 5
            for action in 0 ..< 5 {
                let successor = next[base + action]
                if successor != Self.noState, mark[Int(successor)] != stamp {
                    mark[Int(successor)] = stamp
                    scan[tail] = successor
                    tail += 1
                }
            }
        }
        return Reachability(states: tail, doomed: doomed)
    }
}

/// How much of the game a player can wander into from a start.
public struct Reachability: Hashable, Sendable {
    /// States reachable by legal, non-fatal turns (including the start).
    public var states: Int
    /// Reachable states from which Theseus can never win.
    public var doomed: Int

    public init(states: Int, doomed: Int) {
        self.states = states
        self.doomed = doomed
    }

    /// Share of reachable states that are doomed.
    public var doomedRatio: Double {
        states == 0 ? 0 : Double(doomed) / Double(states)
    }
}

/// Totals along one optimal route.
public struct RouteStatistics: Hashable, Sendable {
    /// Turns to stand on the exit tile alive.
    public var turns: Int
    public var interest: Int
    public var minotaurActiveTurns = 0
    public var minotaurBlockedSteps = 0
    public var waits = 0
    public var minotaurSpikeBlocks = 0
    /// Minotaur steps changed by weight-plate doors.
    public var minotaurPlateSteps = 0
    /// Route turns where the player faced a real choice.
    public var decisionTurns = 0
    /// Trap options passed up at decision turns.
    public var trapOptions = 0
    /// Route turns where a Medusa face forbade a move the walls allow.
    public var gazeTurns = 0
    /// States reachable from the start, and how many are doomed.
    public var reachability = Reachability(states: 0, doomed: 0)
    /// Interest from lostness (already included in `interest`).
    public var lostnessPoints = 0
    /// Which elements the route uses.
    public var usage = ElementUsage()
    /// Points taken off for unused elements (already subtracted from `interest`).
    public var unusedPoints = 0

    public init(turns: Int, interest: Int) {
        self.turns = turns
        self.interest = interest
    }

    /// Share of turns in which the Minotaur moved (1 when there are no turns).
    public var minotaurActiveRatio: Double {
        turns == 0 ? 1 : Double(minotaurActiveTurns) / Double(turns)
    }

    /// Share of turns that were decisions (0 when there are no turns).
    public var decisionRatio: Double {
        turns == 0 ? 0 : Double(decisionTurns) / Double(turns)
    }

    mutating func add(edgeInfo info: UInt8, choice: UInt8) {
        if choice & ChoiceInfo.gazeBit != 0 {
            gazeTurns += 1
        }
        if choice & ChoiceInfo.decisionBit != 0 {
            decisionTurns += 1
            trapOptions += ChoiceInfo.traps(choice)
        }
        add(edgeInfo: info)
    }

    mutating func addUsage(_ usage: ElementUsage, weights: InterestWeights) {
        self.usage = usage
        unusedPoints = weights.unusedPoints(usage)
        interest -= unusedPoints
    }

    mutating func addReachability(_ reachability: Reachability, weights: InterestWeights) {
        self.reachability = reachability
        lostnessPoints = weights.lostnessPoints(reachable: reachability.states, doomed: reachability.doomed)
        interest += lostnessPoints
    }

    mutating func add(edgeInfo info: UInt8) {
        if info & EdgeInfo.blockedMask != 0b10 {
            minotaurActiveTurns += 1
        }
        minotaurBlockedSteps += Int(info & EdgeInfo.blockedMask)
        if info & EdgeInfo.waitBit != 0 {
            waits += 1
        }
        minotaurSpikeBlocks += Int((info >> EdgeInfo.spikeShift) & 0b11)
        minotaurPlateSteps += Int((info >> EdgeInfo.plateShift) & 0b11)
    }
}

/// Maps game states to solver state indices (see ``SolverWorkspace``).
struct StateIndexer: Sendable {
    let tileCount: Int
    let width: Int
    let auxCount: Int
    /// Set for forward solves: states are numbered as found.
    let sparse: SparseIndex?

    /// The neighbor of `tile` in direction `aux - 1`, or -1 if it's off the
    /// board (or `aux` is 0).
    @inline(__always)
    func auxTile(_ aux: Int, of tile: Int) -> Int {
        guard aux > 0 else {
            return -1
        }

        let column = tile % width
        switch aux - 1 {
        case 0: return tile + width < tileCount ? tile + width : -1
        case 1: return column + 1 < width ? tile + 1 : -1
        case 2: return tile - width >= 0 ? tile - width : -1
        default: return column > 0 ? tile - 1 : -1
        }
    }

    /// The index of `state`, or `nil` if it can't occur under the rules (a
    /// raised spike that isn't next to Theseus).
    func index(_ state: GameState) -> Int? {
        if let sparse {
            return sparse.index(of: state)
        }
        let theseus = Int(state.theseus)
        let minotaur = Int(state.minotaur)
        guard theseus < tileCount, minotaur < tileCount else {
            return nil
        }

        var aux = 0
        if state.raisedSpike >= 0 {
            guard let found = (1 ... 4).first(where: { auxTile($0, of: theseus) == Int(state.raisedSpike) }), found < auxCount else {
                return nil
            }

            aux = found
        }
        return (aux * tileCount + theseus) * tileCount + minotaur
    }
}

/// The forward solver's state numbering: an open-addressing hash map from a
/// packed state (`mech`, and Theseus, Minotaur and raised spike in 32 bits)
/// to the state's index. Immutable once built, so tables can share it.
struct SparseIndex: Sendable {
    private(set) var mechs: [UInt64] = []
    private(set) var positions: [UInt32] = []
    private var slots: [Int32]
    private var mask: Int

    init(expected: Int = 1 << 12) {
        var size = 16
        while size < expected * 2 {
            size <<= 1
        }
        self.slots = [Int32](repeating: -1, count: size)
        self.mask = size - 1
    }

    var count: Int {
        mechs.count
    }

    @inline(__always)
    static func position(_ state: GameState) -> UInt32 {
        UInt32(state.theseus) | UInt32(state.minotaur) << 8 | UInt32(UInt16(bitPattern: state.raisedSpike &+ 1)) << 16
    }

    @inline(__always)
    private static func hash(_ mech: UInt64, _ position: UInt32) -> Int {
        var h = mech &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(position) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 29
        h = h &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 32
        return Int(truncatingIfNeeded: h)
    }

    /// The state with index `index`.
    func state(_ index: Int) -> GameState {
        let position = positions[index]
        return GameState(
            theseus: UInt8(position & 0xFF),
            minotaur: UInt8((position >> 8) & 0xFF),
            raisedSpike: Int16(bitPattern: UInt16(position >> 16)) &- 1,
            mech: mechs[index],
        )
    }

    func index(of state: GameState) -> Int? {
        guard !state.isPetrified else {
            return nil
        }

        let position = Self.position(state)
        var slot = Self.hash(state.mech, position) & mask
        while true {
            let found = Int(slots[slot])
            if found < 0 {
                return nil
            }
            if positions[found] == position, mechs[found] == state.mech {
                return found
            }
            slot = (slot + 1) & mask
        }
    }

    /// The index of `state`, adding it if new. `isNew` says which.
    mutating func insert(_ state: GameState) -> (index: Int, isNew: Bool) {
        let position = Self.position(state)
        var slot = Self.hash(state.mech, position) & mask
        while true {
            let found = Int(slots[slot])
            if found < 0 {
                break
            }
            if positions[found] == position, mechs[found] == state.mech {
                return (found, false)
            }
            slot = (slot + 1) & mask
        }
        let index = mechs.count
        mechs.append(state.mech)
        positions.append(position)
        slots[slot] = Int32(index)
        if mechs.count * 2 > slots.count {
            grow()
        }
        return (index, true)
    }

    private mutating func grow() {
        let size = slots.count * 2
        slots = [Int32](repeating: -1, count: size)
        mask = size - 1
        for index in mechs.indices {
            var slot = Self.hash(mechs[index], positions[index]) & mask
            while slots[slot] >= 0 {
                slot = (slot + 1) & mask
            }
            slots[slot] = Int32(index)
        }
    }
}
