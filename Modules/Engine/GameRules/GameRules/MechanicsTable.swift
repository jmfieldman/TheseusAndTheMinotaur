//
//  MechanicsTable.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// The newer mechanics (pits, crumbling floors, ice, conveyors, teleporters,
/// toggle plates, locking gates, groove boxes, turnstiles and moving
/// floors) flattened into tables for the general resolver
/// (`MechanicsRules.swift`). Levels without any of them have no table and
/// keep the original fast rules path.
///
/// Dynamic state lives in `GameState.mech`, laid out as:
/// collapsed crumbling floors (1 bit each) · toggle groups (2 bits: 0 rest,
/// 1 A pressed last, 2 B) · locking gates (1 bit, locked) · groove box
/// offsets · manual turnstile arm masks (4 bits) · the clockwork phase.
public struct MechanicsTable: Sendable, Equatable {
    /// A wall that can change: the two wall-mask bits of one edge.
    public struct DynamicEdge: Sendable, Equatable {
        public let tileA: Int
        public let bitA: UInt8
        public let tileB: Int
        public let bitB: UInt8

        init(_ edge: Edge, width: Int) {
            let neighbor = edge.neighbor
            self.tileA = edge.tile.x + edge.tile.y * width
            self.bitA = edge.side.bit
            self.tileB = neighbor.x + neighbor.y * width
            self.bitB = edge.side.opposite.bit
        }
    }

    /// What decides one dynamic wall bit on a tile.
    enum Source: Sendable, Equatable {
        /// Toggle group `group`: rest wall, and the wall after plate A.
        case toggle(group: Int, rest: Bool, wallWhenA: Bool)
        /// Locking gate `gate` (a wall once locked).
        case gate(Int)
        /// Arm `direction` of manual turnstile `turnstile`.
        case arm(turnstile: Int, direction: Int)
        /// Slot `slot` of auto-turnstile `rotor`'s block.
        case rotorEdge(rotor: Int, slot: Int)
    }

    struct Entry: Sendable, Equatable {
        let bit: UInt8
        let source: Source
    }

    struct GrooveInfo: Sendable, Equatable {
        let tiles: [Int]
        /// `Direction` raw value of the track (east or north).
        let axis: Int
        let shift: Int
        let width: Int
    }

    struct TurnstileInfo: Sendable, Equatable {
        /// NW, NE, SE, SW tile indices.
        let quadrants: [Int]
        /// Arm edges by direction (N, E, S, W).
        let arms: [DynamicEdge]
        let shift: Int
    }

    struct RotorInfo: Sendable, Equatable {
        let quadrants: [Int]
        let clockwise: Bool
        let edges: [DynamicEdge]
        /// Wall pattern (bit per slot) after r clockwise quarter turns.
        let patterns: [UInt16]
    }

    let tileCount: Int
    /// Wall-mask bits per tile whose state is dynamic (cleared from the
    /// static masks and supplied by `entries`).
    let ownedMask: [UInt8]
    /// `entryStart[tile] ..< entryStart[tile + 1]` index `entries`.
    let entryStart: [Int32]
    let entries: [Entry]

    let crumbleIndex: [Int8]
    let crumbleShift: Int
    public let crumbleCount: Int

    /// Conveyor direction raw value per tile, or -1.
    let conveyor: [Int8]
    /// Teleporter partner per tile, or -1.
    let teleport: [Int16]

    /// Toggle plate per tile: group, or -1; and role (0 = A, 1 = B).
    let toggleGroup: [Int8]
    let toggleRole: [UInt8]
    let toggleShift: Int
    public let toggleGroupCount: Int
    /// The level's group number for each dense group index.
    public let toggleGroupIDs: [Int]

    /// `tile * 4 + direction`: the locking gate crossed, or -1.
    let gateAt: [Int8]
    let gateShift: Int
    public let gateCount: Int
    let gateEdges: [DynamicEdge]

    let grooves: [GrooveInfo]
    /// Groove per tile, or -1.
    let grooveOf: [Int8]

    let turnstiles: [TurnstileInfo]
    let rotors: [RotorInfo]
    /// Rotor per tile, or -1.
    let rotorOf: [Int8]

    /// Clockwork period (1 without clockwork) and where the phase is stored.
    public let period: Int
    let phaseShift: Int
    let phaseWidth: Int
    /// `phase * tileCount + tile`: whether a moving floor is there.
    let floorAt: [Bool]
    /// `phase * tileCount + tile`: where the floor on that tile goes next turn.
    let floorNext: [Int16]
    let hasFloors: Bool

    /// `GameState.mech` at the start.
    public let initialMech: UInt64
    /// Bits of `mech` in use.
    public let stateBits: Int

    /// Whether `level` uses any mechanic this table covers.
    public static func isNeeded(for level: Level) -> Bool {
        let kinds: TileFeatures = [.pit, .crumbling, .ice, .conveyor, .teleporter, .toggle]
        return level.features.occupiedTiles.contains { !level.features[$0].intersection(kinds).isEmpty }
            || !level.features.mechanisms.isEmpty
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    public init(_ level: Level) {
        let width = level.width
        let n = level.width * level.height
        let features = level.features
        let mechanisms = features.mechanisms
        func index(_ tile: Tile) -> Int {
            tile.x + tile.y * width
        }
        self.tileCount = n

        var shift = 0
        var initial: UInt64 = 0
        var perTile = [[Entry]](repeating: [], count: n)
        var owned = [UInt8](repeating: 0, count: n)
        func own(_ edge: DynamicEdge, _ source: Source) {
            owned[edge.tileA] |= edge.bitA
            owned[edge.tileB] |= edge.bitB
            perTile[edge.tileA].append(Entry(bit: edge.bitA, source: source))
            perTile[edge.tileB].append(Entry(bit: edge.bitB, source: source))
        }

        // Crumbling floors.
        var crumble = [Int8](repeating: -1, count: n)
        let crumbling = features.tiles(with: .crumbling).filter(level.contains)
        for (i, tile) in crumbling.enumerated() {
            crumble[index(tile)] = Int8(i)
        }
        self.crumbleIndex = crumble
        self.crumbleShift = shift
        self.crumbleCount = crumbling.count
        shift += crumbling.count

        // Conveyors and teleporters.
        var belts = [Int8](repeating: -1, count: n)
        for belt in features.conveyors where level.contains(belt.tile) {
            belts[index(belt.tile)] = Int8(belt.direction.rawValue)
        }
        self.conveyor = belts
        var partners = [Int16](repeating: -1, count: n)
        for pair in features.teleporters where level.contains(pair.a) && level.contains(pair.b) {
            partners[index(pair.a)] = Int16(index(pair.b))
            partners[index(pair.b)] = Int16(index(pair.a))
        }
        self.teleport = partners

        // Toggle groups, renumbered densely in group order.
        let groupIDs = Array(Set(features.togglePlates.map(\.group)).union(mechanisms.toggleLinks.map(\.group))).sorted()
        var groupOfTile = [Int8](repeating: -1, count: n)
        var roleOfTile = [UInt8](repeating: 0, count: n)
        for plate in features.togglePlates where level.contains(plate.tile) {
            if let dense = groupIDs.firstIndex(of: plate.group) {
                groupOfTile[index(plate.tile)] = Int8(dense)
                roleOfTile[index(plate.tile)] = plate.role == .a ? 0 : 1
            }
        }
        self.toggleGroup = groupOfTile
        self.toggleRole = roleOfTile
        self.toggleShift = shift
        self.toggleGroupCount = groupIDs.count
        self.toggleGroupIDs = groupIDs
        shift += groupIDs.count * 2
        for link in mechanisms.toggleLinks {
            let edge = link.edge.edge
            guard level.contains(edge.tile), level.contains(edge.neighbor), let dense = groupIDs.firstIndex(of: link.group) else {
                continue
            }

            own(DynamicEdge(edge, width: width), .toggle(group: dense, rest: level.edges.hasWall(edge), wallWhenA: link.wallWhenA))
        }

        // Locking gates.
        var gates = [Int8](repeating: -1, count: n * 4)
        var gateList: [DynamicEdge] = []
        for gate in mechanisms.gates {
            let edge = gate.edge
            guard level.contains(edge.tile), level.contains(edge.neighbor) else {
                continue
            }

            let dynamic = DynamicEdge(edge, width: width)
            let g = gateList.count
            gateList.append(dynamic)
            gates[dynamic.tileA * 4 + Int(edge.side.rawValue)] = Int8(g)
            gates[dynamic.tileB * 4 + Int(edge.side.opposite.rawValue)] = Int8(g)
            own(dynamic, .gate(g))
        }
        self.gateAt = gates
        self.gateShift = shift
        self.gateCount = gateList.count
        self.gateEdges = gateList
        shift += gateList.count

        // Grooves and their boxes.
        var grooveTable = [Int8](repeating: -1, count: n)
        var grooveInfos: [GrooveInfo] = []
        for groove in mechanisms.grooves where groove.tiles.allSatisfy(level.contains) && groove.length >= 2 {
            let bits = Level.offsetBits(groove.length)
            let tiles = groove.tiles.map(index)
            for tile in tiles {
                grooveTable[tile] = Int8(grooveInfos.count)
            }
            grooveInfos.append(GrooveInfo(tiles: tiles, axis: Int(groove.direction.rawValue), shift: shift, width: bits))
            initial |= UInt64(max(0, min(groove.length - 1, groove.box))) << UInt64(shift)
            shift += bits
        }
        self.grooves = grooveInfos
        self.grooveOf = grooveTable

        // Manual turnstiles.
        var turnstileInfos: [TurnstileInfo] = []
        for turnstile in mechanisms.turnstiles where turnstile.pivot.isInterior(width: level.width, height: level.height) {
            let arms = Direction.allCases.map { DynamicEdge(turnstile.pivot.arm($0), width: width) }
            let t = turnstileInfos.count
            for direction in Direction.allCases {
                own(arms[Int(direction.rawValue)], .arm(turnstile: t, direction: Int(direction.rawValue)))
            }
            turnstileInfos.append(TurnstileInfo(quadrants: turnstile.pivot.quadrants.map(index), arms: arms, shift: shift))
            initial |= UInt64(turnstile.arms & 0x0F) << UInt64(shift)
            shift += 4
        }
        self.turnstiles = turnstileInfos

        // Auto-turnstiles.
        var rotorTable = [Int8](repeating: -1, count: n)
        var rotorInfos: [RotorInfo] = []
        for rotor in mechanisms.rotors where rotor.pivot.isInterior(width: level.width, height: level.height) {
            let pivot = rotor.pivot
            let quadrants = pivot.quadrants
            let edges = pivot.blockEdges
            // Each edge as (quadrant, side) seen from a block tile; a
            // clockwise quarter turn maps quadrant q to q + 1 and turns the side.
            func slot(of edge: Edge) -> Int {
                edges.firstIndex(of: edge) ?? -1
            }
            func rotated(_ edge: Edge) -> Edge {
                let (tile, side) = quadrants.contains(edge.tile) ? (edge.tile, edge.side) : (edge.neighbor, edge.side.opposite)
                let q = quadrants.firstIndex(of: tile) ?? 0
                return Edge(tile: quadrants[(q + 1) % 4], side: Direction(rawValue: (side.rawValue + 1) % 4) ?? side)
            }
            var pattern: UInt16 = 0
            for (k, edge) in edges.enumerated() where level.edges.hasWall(edge) {
                pattern |= 1 << UInt16(k)
            }
            var patterns = [pattern]
            for _ in 0 ..< 3 {
                var turned: UInt16 = 0
                for k in edges.indices where pattern & (1 << UInt16(k)) != 0 {
                    turned |= 1 << UInt16(slot(of: rotated(edges[k])))
                }
                pattern = turned
                patterns.append(pattern)
            }
            let r = rotorInfos.count
            let dynamicEdges = edges.map { DynamicEdge($0, width: width) }
            for k in edges.indices {
                own(dynamicEdges[k], .rotorEdge(rotor: r, slot: k))
            }
            for tile in quadrants {
                rotorTable[index(tile)] = Int8(r)
            }
            rotorInfos.append(RotorInfo(quadrants: quadrants.map(index), clockwise: rotor.clockwise, edges: dynamicEdges, patterns: patterns))
        }
        self.rotors = rotorInfos
        self.rotorOf = rotorTable

        // Clockwork phase and moving floors.
        let clock = level.clockPeriod
        self.period = min(max(1, clock), Level.maxClockPeriod)
        self.phaseShift = shift
        self.phaseWidth = period > 1 ? Level.offsetBits(period) : 0
        shift += phaseWidth
        let floors = mechanisms.movingFloors.filter { $0.path.count >= 2 && $0.path.allSatisfy(level.contains) }
        self.hasFloors = !floors.isEmpty
        if hasFloors {
            var at = [Bool](repeating: false, count: period * n)
            var next = [Int16](repeating: -1, count: period * n)
            for phase in 0 ..< period {
                for floor in floors {
                    let here = index(floor.tile(after: phase))
                    at[phase * n + here] = true
                    next[phase * n + here] = Int16(index(floor.tile(after: phase + 1)))
                }
            }
            self.floorAt = at
            self.floorNext = next
        } else {
            self.floorAt = []
            self.floorNext = []
        }

        var start = [Int32](repeating: 0, count: n + 1)
        var flat: [Entry] = []
        for tile in 0 ..< n {
            start[tile] = Int32(flat.count)
            flat += perTile[tile]
        }
        start[n] = Int32(flat.count)
        self.entryStart = start
        self.entries = flat
        self.ownedMask = owned
        self.initialMech = initial
        self.stateBits = shift
    }

    // MARK: Public readouts (for display)

    /// The plate pressed last in each toggle group (by the level's group
    /// number); groups at rest are absent.
    public func lastPressed(_ mech: UInt64) -> [Int: ToggleRole] {
        var pressed: [Int: ToggleRole] = [:]
        for (dense, id) in toggleGroupIDs.enumerated() {
            switch toggleState(dense, mech) {
            case 1: pressed[id] = .a
            case 2: pressed[id] = .b
            default: break
            }
        }
        return pressed
    }

    /// Whether gate `index` (in the level's gate order) has locked.
    public func isGateLocked(_ index: Int, _ mech: UInt64) -> Bool {
        index < gateCount && isLocked(index, mech)
    }

    /// The compact tile of groove `index`'s box, and its offset.
    public func box(ofGroove index: Int, _ mech: UInt64) -> (tile: Int, offset: Int)? {
        guard index < grooves.count else {
            return nil
        }

        return (boxTile(index, mech), boxOffset(index, mech))
    }

    public var grooveCount: Int {
        grooves.count
    }

    public var turnstileCount: Int {
        turnstiles.count
    }

    public var rotorCount: Int {
        rotors.count
    }

    /// The auto-turnstile whose block holds compact `tile`, if any.
    public func rotor(at tile: Int) -> Int? {
        let r = Int(rotorOf[tile])
        return r >= 0 ? r : nil
    }

    /// Whether moving floors exist.
    public var hasMovingFloors: Bool {
        hasFloors
    }

    /// The teleporter partner of compact `tile`, if it's a teleporter.
    public func teleporterPartner(of tile: Int) -> Int? {
        let partner = Int(teleport[tile])
        return partner >= 0 ? partner : nil
    }

    /// The arms (`Direction.bit`s) of manual turnstile `index` now.
    public func turnstileArms(_ index: Int, _ mech: UInt64) -> UInt8 {
        index < turnstiles.count ? armMask(index, mech) : 0
    }

    // MARK: Reading `mech`

    @inline(__always)
    static func field(_ mech: UInt64, shift: Int, width: Int) -> Int {
        width == 0 ? 0 : Int((mech >> UInt64(shift)) & ((1 << UInt64(width)) - 1))
    }

    @inline(__always)
    static func setField(_ mech: inout UInt64, shift: Int, width: Int, to value: Int) {
        guard width > 0 else {
            return
        }

        let mask: UInt64 = ((1 << UInt64(width)) - 1) << UInt64(shift)
        mech = (mech & ~mask) | ((UInt64(value) << UInt64(shift)) & mask)
    }

    /// Whether crumbling floor `tile` has collapsed.
    @inline(__always)
    func isCollapsed(_ tile: Int, _ mech: UInt64) -> Bool {
        let i = Int(crumbleIndex[tile])
        return i >= 0 && (mech >> UInt64(crumbleShift + i)) & 1 != 0
    }

    @inline(__always)
    func toggleState(_ group: Int, _ mech: UInt64) -> Int {
        Self.field(mech, shift: toggleShift + group * 2, width: 2)
    }

    @inline(__always)
    func isLocked(_ gate: Int, _ mech: UInt64) -> Bool {
        (mech >> UInt64(gateShift + gate)) & 1 != 0
    }

    @inline(__always)
    func boxOffset(_ groove: Int, _ mech: UInt64) -> Int {
        Self.field(mech, shift: grooves[groove].shift, width: grooves[groove].width)
    }

    @inline(__always)
    func boxTile(_ groove: Int, _ mech: UInt64) -> Int {
        grooves[groove].tiles[min(boxOffset(groove, mech), grooves[groove].tiles.count - 1)]
    }

    @inline(__always)
    func armMask(_ turnstile: Int, _ mech: UInt64) -> UInt8 {
        UInt8(Self.field(mech, shift: turnstiles[turnstile].shift, width: 4))
    }

    @inline(__always)
    public func phase(_ mech: UInt64) -> Int {
        Self.field(mech, shift: phaseShift, width: phaseWidth)
    }

    /// Whether a box sits on `tile`.
    @inline(__always)
    func hasBox(_ tile: Int, _ mech: UInt64) -> Bool {
        let g = Int(grooveOf[tile])
        return g >= 0 && boxTile(g, mech) == tile
    }

    /// The live wall state of the dynamic bits of `tile`, ORed into the
    /// static mask with the dynamic bits cleared.
    @inline(__always)
    func dynamicWalls(_ tile: Int, _ mech: UInt64) -> UInt8 {
        var walls: UInt8 = 0
        let end = Int(entryStart[tile + 1])
        var i = Int(entryStart[tile])
        while i < end {
            let entry = entries[i]
            let isWall: Bool =
                switch entry.source {
                case let .toggle(group, rest, wallWhenA):
                    switch toggleState(group, mech) {
                    case 1: wallWhenA
                    case 2: !wallWhenA
                    default: rest
                    }

                case let .gate(gate):
                    isLocked(gate, mech)

                case let .arm(turnstile, direction):
                    armMask(turnstile, mech) & (1 << UInt8(direction)) != 0

                case let .rotorEdge(rotor, slot):
                    rotors[rotor].patterns[rotation(of: rotor, phase: phase(mech))] & (1 << UInt16(slot)) != 0
                }
            if isWall {
                walls |= entry.bit
            }
            i += 1
        }
        return walls
    }

    /// Quarter turns clockwise rotor `rotor` has made at `phase`.
    @inline(__always)
    func rotation(of rotor: Int, phase: Int) -> Int {
        let r = phase & 3
        return rotors[rotor].clockwise ? r : (4 - r) & 3
    }

    /// Where a block tile goes in one turn of its rotor.
    @inline(__always)
    func rotorStep(_ tile: Int) -> Int {
        let r = Int(rotorOf[tile])
        guard r >= 0 else {
            return tile
        }

        let quadrants = rotors[r].quadrants
        let q = quadrants.firstIndex(of: tile) ?? 0
        return quadrants[rotors[r].clockwise ? (q + 1) & 3 : (q + 3) & 3]
    }
}
