//
//  MechanicsRules.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// Receives what happens during a resolved turn. The solver resolves with
/// ``SilentTracer`` (compiled away); `step` records everything for
/// animation.
public protocol TurnTracer {
    mutating func theseus(_ tile: Int, _ kind: MoveKind)
    mutating func minotaur(_ tile: Int, _ kind: MoveKind)
    mutating func event(_ event: @autoclosure () -> TurnEvent)
}

/// A tracer that records nothing.
public struct SilentTracer: TurnTracer {
    public init() {}

    @inline(__always) public mutating func theseus(_: Int, _: MoveKind) {}
    @inline(__always) public mutating func minotaur(_: Int, _: MoveKind) {}
    @inline(__always) public mutating func event(_: @autoclosure () -> TurnEvent) {}
}

/// A tracer that keeps every move and event.
public struct RecordingTracer: TurnTracer {
    public var theseusMoves: [ActorMove] = []
    public var minotaurMoves: [ActorMove] = []
    public var events: [TurnEvent] = []

    public init() {}

    public mutating func theseus(_ tile: Int, _ kind: MoveKind) {
        theseusMoves.append(ActorMove(tile: UInt8(tile), kind: kind))
    }

    public mutating func minotaur(_ tile: Int, _ kind: MoveKind) {
        minotaurMoves.append(ActorMove(tile: UInt8(tile), kind: kind))
    }

    public mutating func event(_ event: @autoclosure () -> TurnEvent) {
        events.append(event())
    }
}

/// The outcome of resolving one action on a level with the newer mechanics.
public struct Resolution: Sendable {
    public enum Kind: UInt8, Sendable {
        case blocked
        case noOp
        case turn
    }

    public var kind: Kind
    public var next: GameState
    public var status: GameStatus
    /// Minotaur steps taken, forfeited, blocked or diverted by raised
    /// spikes, and changed by weight-plate doors.
    public var minotaurSteps: UInt8 = 0
    public var minotaurBlockedSteps: UInt8 = 0
    public var minotaurSpikeBlocks: UInt8 = 0
    public var minotaurPlateSteps: UInt8 = 0
    /// The Minotaur's tile after each of his two steps.
    public var step1: UInt8 = 0
    public var step2: UInt8 = 0

    static func blocked(_ state: GameState) -> Resolution {
        Resolution(kind: .blocked, next: state, status: .ongoing)
    }
}

public extension CompiledLevel {
    // MARK: Live board queries (levels with mechanics)

    /// The blocked sides of `tile` right now: static walls, mechanism walls
    /// (toggle links, locked gates, turnstile arms, auto-turnstile walls)
    /// and weight-plate doors held by Theseus, the Minotaur or a box.
    @inline(__always)
    func liveMask(_ tile: Int, theseus: Int, minotaur: Int, mech: UInt64, withPlates: Bool = true) -> UInt8 {
        var mask = wallMasks[tile]
        if let mechanics {
            mask = (mask & ~mechanics.ownedMask[tile]) | mechanics.dynamicWalls(tile, mech)
        }
        guard withPlates, plates.count > 0 else {
            return mask
        }

        var pressed: (Int, Int) = (-1, -1)
        for (k, under) in [theseus, minotaur].enumerated() {
            let plate = Int(plates.plateOf[under])
            if plate >= 0, plate != pressed.0 {
                mask ^= plates.toggles[plate * tileCount + tile]
                if k == 0 {
                    pressed.0 = plate
                } else {
                    pressed.1 = plate
                }
            }
        }
        if let mechanics {
            for g in mechanics.grooves.indices {
                let plate = Int(plates.plateOf[mechanics.boxTile(g, mech)])
                if plate >= 0, plate != pressed.0, plate != pressed.1 {
                    mask ^= plates.toggles[plate * tileCount + tile]
                }
            }
        }
        return mask
    }

    /// Whether `tile` is a chasm right now: a pit with no moving floor on
    /// it, or a collapsed crumbling floor.
    @inline(__always)
    func isChasm(_ tile: Int, mech: UInt64) -> Bool {
        guard let mechanics else {
            return false
        }

        if tileFlags[tile] & TileFeatures.pit.rawValue != 0 {
            return !(mechanics.hasFloors && mechanics.floorAt[mechanics.phase(mech) * tileCount + tile])
        }
        return mechanics.isCollapsed(tile, mech)
    }

    /// Whether a groove box sits on `tile`.
    @inline(__always)
    func hasBox(_ tile: Int, mech: UInt64) -> Bool {
        mechanics?.hasBox(tile, mech) ?? false
    }

    /// Whether an actor can't enter `tile` (chasm or box), walls aside.
    @inline(__always)
    func isBlockedTile(_ tile: Int, mech: UInt64) -> Bool {
        isChasm(tile, mech: mech) || hasBox(tile, mech: mech)
    }

    /// Whether a Medusa face sees Theseus on `theseus` moving `direction`,
    /// with live walls; the Minotaur and boxes block the gaze.
    func faceSees(theseus: Int, direction: Direction, minotaur: Int, mech: UInt64) -> Bool {
        guard hasMedusas else {
            return false
        }

        let step = offset(direction)
        var current = theseus
        var guardCount = 0
        while liveMask(current, theseus: theseus, minotaur: minotaur, mech: mech) & direction.bit == 0, guardCount < tileCount {
            current += step
            guardCount += 1
            if current == minotaur || hasBox(current, mech: mech) {
                return false
            }
        }
        return faceMasks[current] & direction.bit != 0
    }

    /// Status for levels with mechanics (adds falling into the chasm).
    @inline(__always)
    func mechanicsStatus(of state: GameState) -> GameStatus {
        if state.isPetrified {
            return .petrified
        }
        if state.theseus == state.minotaur {
            return .captured
        }
        if Int(state.raisedSpike) == Int(state.theseus) {
            return .impaled
        }
        if isChasm(Int(state.theseus), mech: state.mech) {
            return .fell
        }
        if Int(state.theseus) == exit {
            return .escaped
        }
        return .ongoing
    }

    // MARK: Resolving a turn

    /// Resolves `action` from `state` under every rule
    /// (`docs/game/turn-resolution.md`, the Swift engine order). The state
    /// must be ongoing.
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func resolve(_ state: GameState, _ action: Action, tracer: inout some TurnTracer) -> Resolution {
        guard let mx = mechanics else {
            return .blocked(state)
        }

        let n = tileCount
        let from = Int(state.theseus)
        var t = from
        var m = Int(state.minotaur)
        var mech = state.mech
        let oldRaised = Int(state.raisedSpike)
        var stayed = false
        var result = Resolution(kind: .turn, next: state, status: .ongoing, step1: state.minotaur, step2: state.minotaur)
        var minotaurPhase = false

        func finish(_ status: GameStatus) -> Resolution {
            result.next = GameState(theseus: UInt8(t), minotaur: UInt8(m), raisedSpike: result.next.raisedSpike, mech: mech)
            result.status = status
            if !minotaurPhase {
                result.step1 = UInt8(m)
                result.step2 = UInt8(m)
            }
            return result
        }
        func lockGate(_ tile: Int, _ direction: Direction, _ tracer: inout some TurnTracer) {
            let g = Int(mx.gateAt[tile * 4 + Int(direction.rawValue)])
            if g >= 0, !mx.isLocked(g, mech) {
                mech |= 1 << UInt64(mx.gateShift + g)
                tracer.event(.gateLocked(gate: g))
            }
        }
        func press(_ tile: Int, _ tracer: inout some TurnTracer) {
            let g = Int(mx.toggleGroup[tile])
            if g >= 0 {
                let role = Int(mx.toggleRole[tile])
                if mx.toggleState(g, mech) != role + 1 {
                    MechanicsTable.setField(&mech, shift: mx.toggleShift + g * 2, width: 2, to: role + 1)
                    tracer.event(.togglePressed(group: g, role: role))
                }
            }
        }

        // ── Phase 1: Theseus ──
        if let d = action.direction {
            let step = offset(d)
            let mask = liveMask(from, theseus: from, minotaur: m, mech: mech)
            let target = from + step
            // A wall in the way: maybe a turnstile arm. He pushes it round a
            // quarter turn and walks through behind it.
            var pushed: (index: Int, arms: UInt8, clockwise: Bool, doorway: UInt8)?
            if mask & d.bit != 0 {
                guard let turned = turnstilePush(mx, from: from, direction: d, minotaur: m, mech: mech) else {
                    return .blocked(state)
                }

                pushed = turned
            }
            if pushed == nil, mx.hasBox(target, mech) {
                // Push the box along its groove, if it can go.
                let g = Int(mx.grooveOf[target])
                let axis = mx.grooves[g].axis
                let along = d == .east || d == .west ? axis == Int(Direction.east.rawValue) : axis == Int(Direction.north.rawValue)
                let dest = target + step
                guard along,
                      liveMask(target, theseus: from, minotaur: m, mech: mech) & d.bit == 0,
                      Int(mx.grooveOf[dest]) == g, dest != m, !isChasm(dest, mech: mech)
                else {
                    return .blocked(state)
                }

                if faceSees(theseus: from, direction: d, minotaur: m, mech: mech) {
                    result.next.isPetrified = true
                    result.next.mech = mech
                    result.status = .petrified
                    return result
                }
                let offset = mx.boxOffset(g, mech) + (d == .east || d == .north ? 1 : -1)
                MechanicsTable.setField(&mech, shift: mx.grooves[g].shift, width: mx.grooves[g].width, to: offset)
                tracer.event(.boxMoved(groove: g, from: UInt8(target), to: UInt8(dest)))
                t = target
                tracer.theseus(t, .push)
                lockGate(from, d, &tracer)
            } else {
                if isChasm(target, mech: mech) {
                    return .blocked(state)
                }
                // Stepping toward a Medusa face that sees him: stone first.
                // Through a turnstile she sees along the opened doorway.
                var sight = mech
                if let pushed {
                    MechanicsTable.setField(&sight, shift: mx.turnstiles[pushed.index].shift, width: 4, to: Int(pushed.doorway))
                }
                if faceSees(theseus: from, direction: d, minotaur: m, mech: sight) {
                    result.next.isPetrified = true
                    result.status = .petrified
                    return result
                }
                if let pushed {
                    MechanicsTable.setField(&mech, shift: mx.turnstiles[pushed.index].shift, width: 4, to: Int(pushed.arms))
                    tracer.event(.turnstileTurned(turnstile: pushed.index, clockwise: pushed.clockwise, arms: pushed.arms))
                }
                t = target
                tracer.theseus(t, .step)
                lockGate(from, d, &tracer)
                if t == m {
                    return finish(.captured)
                }
                if t == oldRaised {
                    return finish(.impaled)
                }
                // Ice: keep sliding while on ice and the way is open.
                if tileFlags[t] & TileFeatures.ice.rawValue != 0 {
                    var slid = 0
                    while tileFlags[t] & TileFeatures.ice.rawValue != 0, slid < n {
                        slid += 1
                        if liveMask(t, theseus: t, minotaur: m, mech: mech) & d.bit != 0 {
                            break
                        }
                        let next = t + step
                        if isBlockedTile(next, mech: mech) {
                            break
                        }
                        let before = t
                        t = next
                        tracer.theseus(t, .slide)
                        lockGate(before, d, &tracer)
                        if t == m {
                            return finish(.captured)
                        }
                        if t == oldRaised {
                            return finish(.impaled)
                        }
                    }
                }
            }
            // Arrival: teleporter, then toggle plate.
            let partner = Int(mx.teleport[t])
            if partner >= 0 {
                t = partner
                tracer.theseus(t, .teleport)
                if t == m {
                    return finish(.captured)
                }
            }
            press(t, &tracer)
            // He left a crumbling floor: it collapses at once.
            let c = Int(mx.crumbleIndex[from])
            if c >= 0 {
                mech |= 1 << UInt64(mx.crumbleShift + c)
                tracer.event(.crumbled(tile: UInt8(from)))
            }
        } else {
            stayed = true
        }
        // Staying on a crumbling floor: it gives way under him.
        if stayed {
            let c = Int(mx.crumbleIndex[from])
            if c >= 0 {
                mech |= 1 << UInt64(mx.crumbleShift + c)
                tracer.event(.crumbled(tile: UInt8(from)))
                return finish(.fell)
            }
        }

        // ── Phase 2: environment ──
        // 1. Spikes: last turn's drop; the one he started on (if any) rises.
        let raised = isSpike(from) ? from : -1
        result.next.raisedSpike = Int16(raised)
        if raised >= 0, raised == t {
            return finish(.impaled)
        }
        // 2–3. Clockwork: auto-turnstiles turn and moving floors move,
        //      carrying whoever stands on them.
        if mx.period > 1 {
            let phase = mx.phase(mech)
            func carried(_ tile: Int) -> Int {
                if mx.rotorOf[tile] >= 0 {
                    return mx.rotorStep(tile)
                }
                if mx.hasFloors, mx.floorAt[phase * n + tile] {
                    return Int(mx.floorNext[phase * n + tile])
                }
                return tile
            }
            let newT = carried(t)
            let newM = carried(m)
            MechanicsTable.setField(&mech, shift: mx.phaseShift, width: mx.phaseWidth, to: (phase + 1) % mx.period)
            tracer.event(.clockTicked(phase: (phase + 1) % mx.period))
            if newT != t {
                t = newT
                tracer.theseus(t, .carried)
            }
            if newM != m {
                m = newM
                tracer.minotaur(m, .carried)
            }
            if t == m {
                return finish(.captured)
            }
        }
        // 4. Conveyors: Theseus, then the Minotaur, one tile each.
        let tBelt = Int(mx.conveyor[t])
        if tBelt >= 0, let d = Direction(rawValue: UInt8(tBelt)) {
            let next = t + offset(d)
            if liveMask(t, theseus: t, minotaur: m, mech: mech) & d.bit == 0, !isBlockedTile(next, mech: mech) {
                let before = t
                t = next
                tracer.theseus(t, .conveyor)
                lockGate(before, d, &tracer)
                if t == m {
                    return finish(.captured)
                }
                if t == raised {
                    return finish(.impaled)
                }
                let partner = Int(mx.teleport[t])
                if partner >= 0 {
                    t = partner
                    tracer.theseus(t, .teleport)
                    if t == m {
                        return finish(.captured)
                    }
                }
                press(t, &tracer)
            }
        }
        let mBelt = Int(mx.conveyor[m])
        if mBelt >= 0, let d = Direction(rawValue: UInt8(mBelt)) {
            let next = m + offset(d)
            if liveMask(m, theseus: t, minotaur: m, mech: mech) & d.bit == 0, !isBlockedTile(next, mech: mech), next != raised {
                let before = m
                m = next
                tracer.minotaur(m, .conveyor)
                lockGate(before, d, &tracer)
                if t == m {
                    return finish(.captured)
                }
                let partner = Int(mx.teleport[m])
                if partner >= 0 {
                    m = partner
                    tracer.minotaur(m, .teleport)
                    if t == m {
                        return finish(.captured)
                    }
                }
                press(m, &tracer)
            }
        }

        // ── Phase 3: the Minotaur's two steps ──
        minotaurPhase = true
        result.step1 = UInt8(m)
        var steps: UInt8 = 0
        var forfeited: UInt8 = 0
        for k in 0 ..< 2 {
            let mask = liveMask(m, theseus: t, minotaur: m, mech: mech)
            let next = minotaurStep(m, theseus: t, mask: mask, mech: mech, raised: raised)
            if raised >= 0, next != minotaurStep(m, theseus: t, mask: mask, mech: mech, raised: -1) {
                result.minotaurSpikeBlocks += 1
            }
            if plates.count > 0 {
                let bare = liveMask(m, theseus: t, minotaur: m, mech: mech, withPlates: false)
                if bare != mask, next != minotaurStep(m, theseus: t, mask: bare, mech: mech, raised: raised) {
                    result.minotaurPlateSteps += 1
                }
            }
            if next == m {
                forfeited += 1
            } else {
                steps += 1
                let d: Direction = next == m + 1 ? .east : next == m - 1 ? .west : next > m ? .north : .south
                let before = m
                m = next
                tracer.minotaur(m, .step)
                lockGate(before, d, &tracer)
                if m == t {
                    result.minotaurSteps = steps
                    result.step1 = UInt8(m)
                    result.step2 = UInt8(m)
                    return finish(.captured)
                }
                let partner = Int(mx.teleport[m])
                if partner >= 0 {
                    m = partner
                    tracer.minotaur(m, .teleport)
                    if m == t {
                        result.minotaurSteps = steps
                        result.step1 = UInt8(m)
                        result.step2 = UInt8(m)
                        return finish(.captured)
                    }
                }
                press(m, &tracer)
            }
            if k == 0 {
                result.step1 = UInt8(m)
            }
        }
        result.step2 = UInt8(m)
        result.minotaurSteps = steps
        result.minotaurBlockedSteps = forfeited

        let next = GameState(theseus: UInt8(t), minotaur: UInt8(m), raisedSpike: Int16(raised), mech: mech)
        if next == state {
            result.kind = .noOp
            return result
        }
        result.next = next
        result.status = t == exit ? .escaped : .ongoing
        return result
    }

    /// One greedy Minotaur step with live walls `mask`: chasms, boxes and
    /// the raised spike `raised` block him.
    @inline(__always)
    private func minotaurStep(_ minotaur: Int, theseus: Int, mask: UInt8, mech: UInt64, raised: Int) -> Int {
        let mx = Int(columns[minotaur]), tx = Int(columns[theseus])
        func open(_ tile: Int) -> Bool {
            tile != raised && !isBlockedTile(tile, mech: mech)
        }
        if tx < mx, mask & Direction.west.bit == 0, open(minotaur - 1) {
            return minotaur - 1
        }
        if tx > mx, mask & Direction.east.bit == 0, open(minotaur + 1) {
            return minotaur + 1
        }
        let my = Int(rows[minotaur]), ty = Int(rows[theseus])
        if ty < my, mask & Direction.south.bit == 0, open(minotaur - width) {
            return minotaur - width
        }
        if ty > my, mask & Direction.north.bit == 0, open(minotaur + width) {
            return minotaur + width
        }
        return minotaur
    }

    /// The turnstile arm Theseus on `from` pushes moving `direction`: the
    /// arms after the quarter turn, the arms with only the pushed one gone
    /// (the doorway he walks through), or `nil` if there's no arm there or
    /// a sweeping arm would have to push the Minotaur or a box. An arm
    /// sweeping in behind him is fine: he walks out ahead of it.
    private func turnstilePush(_ mx: MechanicsTable, from: Int, direction: Direction, minotaur: Int, mech: UInt64)
        -> (index: Int, arms: UInt8, clockwise: Bool, doorway: UInt8)?
    {
        for (k, turnstile) in mx.turnstiles.enumerated() {
            guard let q = turnstile.quadrants.firstIndex(of: from) else {
                continue
            }

            // The arm on his push side (each quadrant touches two arms).
            let arms = mx.armMask(k, mech)
            for a in 0 ..< 4 where arms & (1 << UInt8(a)) != 0 {
                let edge = turnstile.arms[a]
                let touches = (edge.tileA == from && edge.bitA == direction.bit) || (edge.tileB == from && edge.bitB == direction.bit)
                guard touches else {
                    continue
                }

                // Which way it turns (quadrant NW, NE, SE, SW pushing toward the arm):
                // NW: E→CW, S→CCW · NE: S→CW, W→CCW · SE: W→CW, N→CCW · SW: N→CW, E→CCW.
                let clockwiseDirections: [Direction] = [.east, .south, .west, .north]
                let clockwise = direction == clockwiseDirections[q]
                // Each arm sweeps one quadrant: clockwise arm a sweeps a + 1, else a.
                for b in 0 ..< 4 where arms & (1 << UInt8(b)) != 0 {
                    let swept = turnstile.quadrants[clockwise ? (b + 1) & 3 : b]
                    if swept == minotaur || mx.hasBox(swept, mech) {
                        return nil
                    }
                }
                let turned = clockwise ? ((arms << 1) | (arms >> 3)) & 0x0F : ((arms >> 1) | (arms << 3)) & 0x0F
                return (k, turned, clockwise, arms & ~(1 << UInt8(a)))
            }
        }
        return nil
    }
}
