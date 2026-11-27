//
//  SolverWorkspace.swift
//  Copyright © 2026 Theseus.
//

import GameRules

/// Reusable scratch memory for ``LevelSolver``.
///
/// The solver runs on raw buffers, allocated once and grown on demand, so
/// solving thousands of candidate levels in the generator never touches the
/// allocator or ARC in the hot loop.
///
/// A state is `theseus * n + minotaur` over compact tile indices, where `n`
/// is the tile count (`n * n ≤ 65 536`). Not thread-safe: use one workspace
/// per thread. It is `@unchecked Sendable` only so a pool of workspaces can be
/// handed to worker threads.
public final class SolverWorkspace: @unchecked Sendable {
    /// Sentinel for "no state" in `next`. State 65 535 is `T == M == 255`, a
    /// capture, which is never stored as an edge target, so it can't collide.
    static let none: UInt16 = 0xFFFF
    /// Sentinel for "can't reach the exit" in `dist`.
    static let unreachable: UInt16 = 0xFFFF
    static let noAction: UInt8 = 0xFF

    private(set) var capacity = 0
    /// Tile count of the level last solved.
    public private(set) var tileCount = 0
    var stateCount: Int {
        tileCount * tileCount
    }

    /// Minotaur reply per `(theseus, minotaur)` state (`MinotaurReply.raw`).
    var reply: UnsafeMutablePointer<UInt16>
    /// Theseus's landing tile per `tile * 5 + action` (-1 when blocked).
    var landing: UnsafeMutablePointer<Int16>
    /// Successor per state and action, `state * 5 + action`.
    var next: UnsafeMutablePointer<UInt16>
    /// Packed turn info per edge: bits 0–1 Minotaur steps, 2–3 forfeited
    /// steps, bit 4 wait.
    var edgeInfo: UnsafeMutablePointer<UInt8>
    /// Turns to escape per state.
    var dist: UnsafeMutablePointer<UInt16>
    /// Pessimistic interest of the optimal route per state.
    var interest: UnsafeMutablePointer<UInt32>
    /// Best action per state.
    var best: UnsafeMutablePointer<UInt8>
    /// Reverse-edge CSR offsets (`stateCount + 1`).
    var inStart: UnsafeMutablePointer<UInt32>
    var inCursor: UnsafeMutablePointer<UInt32>
    /// Reverse edges: predecessor states.
    var preds: UnsafeMutablePointer<UInt16>
    /// BFS queue; after a solve it holds every winnable state in
    /// non-decreasing distance order.
    var queue: UnsafeMutablePointer<UInt16>
    var queueCount = 0

    public init() {
        self.reply = .allocate(capacity: 1)
        self.landing = .allocate(capacity: 256 * 5)
        self.next = .allocate(capacity: 1)
        self.edgeInfo = .allocate(capacity: 1)
        self.dist = .allocate(capacity: 1)
        self.interest = .allocate(capacity: 1)
        self.best = .allocate(capacity: 1)
        self.inStart = .allocate(capacity: 1)
        self.inCursor = .allocate(capacity: 1)
        self.preds = .allocate(capacity: 1)
        self.queue = .allocate(capacity: 1)
    }

    deinit {
        deallocateAll()
    }

    private func deallocateAll() {
        reply.deallocate()
        landing.deallocate()
        next.deallocate()
        edgeInfo.deallocate()
        dist.deallocate()
        interest.deallocate()
        best.deallocate()
        inStart.deallocate()
        inCursor.deallocate()
        preds.deallocate()
        queue.deallocate()
    }

    /// Makes room for a level with `tileCount` tiles.
    func prepare(tileCount: Int) {
        self.tileCount = tileCount
        let states = tileCount * tileCount
        guard states > capacity else {
            return
        }

        deallocateAll()
        capacity = states
        reply = .allocate(capacity: states)
        landing = .allocate(capacity: 256 * 5)
        next = .allocate(capacity: states * 5)
        edgeInfo = .allocate(capacity: states * 5)
        dist = .allocate(capacity: states)
        interest = .allocate(capacity: states)
        best = .allocate(capacity: states)
        inStart = .allocate(capacity: states + 1)
        inCursor = .allocate(capacity: states)
        preds = .allocate(capacity: states * 5)
        queue = .allocate(capacity: states)
    }

    // MARK: Queries on the last solve

    func stateIndex(_ state: GameState) -> Int {
        Int(state.theseus) * tileCount + Int(state.minotaur)
    }

    /// Turns until Theseus escapes from `state`, or `nil` if he can't.
    public func turnsToExit(from state: GameState) -> Int? {
        let value = dist[stateIndex(state)]
        return value == Self.unreachable ? nil : Int(value)
    }

    /// Interest of the pessimistic optimal route from `state`.
    public func interest(from state: GameState) -> Int? {
        let index = stateIndex(state)
        return dist[index] == Self.unreachable ? nil : Int(interest[index])
    }

    /// The optimal action from `state` (ties go to the least interesting
    /// route), or `nil` if the state is terminal or unwinnable.
    public func bestAction(from state: GameState) -> Action? {
        let raw = best[stateIndex(state)]
        return raw == Self.noAction ? nil : Action(rawValue: raw)
    }

    /// Totals along the chosen optimal route from `state`.
    public func routeStatistics(from state: GameState) -> RouteStatistics? {
        var index = stateIndex(state)
        guard dist[index] != Self.unreachable else {
            return nil
        }

        var statistics = RouteStatistics(turns: Int(dist[index]), interest: Int(interest[index]))
        while dist[index] > 0 {
            let action = Int(best[index])
            let info = edgeInfo[index * 5 + action]
            if info & 0b11 != 0 {
                statistics.minotaurActiveTurns += 1
            }
            statistics.minotaurBlockedSteps += Int((info >> 2) & 0b11)
            if info & 0x10 != 0 {
                statistics.waits += 1
            }
            index = Int(next[index * 5 + action])
        }
        return statistics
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

    public init(turns: Int, interest: Int) {
        self.turns = turns
        self.interest = interest
    }

    /// Share of turns in which the Minotaur moved (1 when there are no turns).
    public var minotaurActiveRatio: Double {
        turns == 0 ? 1 : Double(minotaurActiveTurns) / Double(turns)
    }
}
