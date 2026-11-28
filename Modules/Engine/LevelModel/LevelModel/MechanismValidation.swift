//
//  MechanismValidation.swift
//  Copyright © 2026 Theseus.
//

/// A reason a level's mechanisms can't be played as authored.
public enum MechanismIssue: Hashable, Sendable, CustomStringConvertible {
    case teleporterUnpaired(Tile)
    case toggleGroupInvalid(Int)
    case toggleLinkInvalid(Edge)
    case gateInvalid(Edge)
    case grooveInvalid(Int)
    case turnstileInvalid(Junction)
    case rotorInvalid(Junction)
    case movingFloorInvalid(Int)
    case movingFloorsCollide(Int, Int)
    case clockTooLong(Int)
    case tooMuchState(bits: Int)
    case actorStartBlocked

    public var description: String {
        switch self {
        case let .teleporterUnpaired(tile): "The teleporter at \(tile) has no partner"
        case let .toggleGroupInvalid(group): "Toggle group \(group) needs one plate (A) or two (A and B) and at least one linked edge"
        case let .toggleLinkInvalid(edge): "The toggle link on \(edge) must be an interior edge no other mechanism uses"
        case let .gateInvalid(edge): "The locking gate on \(edge) must be an open interior edge no other mechanism uses"
        case let .grooveInvalid(index): "Groove \(index + 1) must be a straight track of 2+ tiles that doesn't cross another, the doors or other features"
        case let .turnstileInvalid(pivot): "The turnstile at \(pivot) needs an interior corner, at least one arm, and arms free of walls and other mechanisms"
        case let .rotorInvalid(pivot): "The auto-turnstile at \(pivot) must keep its 2×2 block off the board edge, the doors, features and other mechanisms"
        case let .movingFloorInvalid(index): "Moving floor \(index + 1) needs a path of adjacent pit tiles with no walls along it"
        case let .movingFloorsCollide(a, b): "Moving floors \(a + 1) and \(b + 1) would meet"
        case let .clockTooLong(period): "The clockwork repeats every \(period) turns; at most \(Level.maxClockPeriod) are allowed"
        case let .tooMuchState(bits): "The mechanisms need \(bits) bits of state; at most 64 are allowed"
        case .actorStartBlocked: "An actor starts on a pit, a box or a moving floor's path"
        }
    }
}

public extension Level {
    /// The longest clockwork cycle (auto-turnstiles and moving floors).
    static let maxClockPeriod = 240

    /// Bits a groove's box offset needs.
    static func offsetBits(_ length: Int) -> Int {
        length <= 1 ? 0 : Int.bitWidth - (length - 1).leadingZeroBitCount
    }

    /// The clockwork period: the lcm of every auto-turnstile's (4) and
    /// moving floor's period, or 1 without clockwork.
    var clockPeriod: Int {
        var period = 1
        if !features.mechanisms.rotors.isEmpty {
            period = 4
        }
        for floor in features.mechanisms.movingFloors {
            period = lcm(period, floor.period)
            if period > Self.maxClockPeriod * 64 {
                return period
            }
        }
        return period
    }

    /// Bits of dynamic state the mechanisms need (`GameState.mech`).
    var mechanismStateBits: Int {
        let mechanisms = features.mechanisms
        var bits = features.tiles(with: .crumbling).count
        bits += Set(features.togglePlates.map(\.group)).count * 2
        bits += mechanisms.gates.count
        bits += mechanisms.grooves.reduce(0) { $0 + Self.offsetBits($1.length) }
        bits += mechanisms.turnstiles.count * 4
        bits += Self.offsetBits(clockPeriod)
        return bits
    }

    /// Every rule the mechanisms break.
    var mechanismIssues: [MechanismIssue] {
        var issues: [MechanismIssue] = []
        let mechanisms = features.mechanisms
        let doors: Set<Tile> = [entrance.tile, exit.tile]

        // Edges owned by something; each may have one owner.
        var owned = Set<Edge>()
        for link in features.links {
            owned.insert(link.edge)
        }
        let faceEdges = Set(features.medusas.map(\.edge))

        for tile in features.tiles(with: .teleporter) where features.teleporterPartner(of: tile) == nil {
            issues.append(.teleporterUnpaired(tile))
        }

        // Toggle groups: one plate (A) or two (A and B), and some links.
        let groups = Set(features.togglePlates.map(\.group)).union(features.mechanisms.toggleLinks.map(\.group))
        for group in groups.sorted() {
            let plates = features.togglePlates(in: group)
            let roles = plates.map(\.role).sorted { $0.rawValue < $1.rawValue }
            let validRoles = roles == [.a] || roles == [.a, .b]
            let linkCount = mechanisms.toggleLinks.count { $0.group == group }
            if !validRoles || linkCount == 0 {
                issues.append(.toggleGroupInvalid(group))
            }
        }
        let reserved = mechanisms.reservedEdges
        for link in mechanisms.toggleLinks {
            let edge = link.edge.edge
            if !edges.isInterior(edge) || owned.contains(edge) || reserved.contains(edge) || faceEdges.contains(edge) {
                issues.append(.toggleLinkInvalid(edge))
            }
            owned.insert(edge)
        }
        for gate in mechanisms.gates {
            let edge = gate.edge
            if !edges.isInterior(edge) || edges.hasWall(edge) || owned.contains(edge) || reserved.contains(edge) || faceEdges.contains(edge) {
                issues.append(.gateInvalid(edge))
            }
            owned.insert(edge)
        }

        // Grooves: straight, in bounds, never crossing, only weight plates on them.
        var grooveTiles = Set<Tile>()
        for (index, groove) in mechanisms.grooves.enumerated() {
            let tiles = groove.tiles
            let straight = groove.direction == .east || groove.direction == .north
            let fits = tiles.allSatisfy(contains)
            let clear = tiles.allSatisfy { tile in
                !doors.contains(tile) && features[tile].subtracting(.plate).isEmpty && !grooveTiles.contains(tile)
            }
            if !straight || groove.length < 2 || !fits || !clear || groove.box < 0 || groove.box >= groove.length {
                issues.append(.grooveInvalid(index))
            }
            grooveTiles.formUnion(tiles)
        }

        // Turnstiles and rotors.
        var armEdges = Set<Edge>()
        for turnstile in mechanisms.turnstiles {
            let arms = turnstile.pivot.arms
            let ok = turnstile.pivot.isInterior(width: width, height: height) && turnstile.arms != 0
                && arms.allSatisfy { !edges.hasWall($0) && !owned.contains($0) && !faceEdges.contains($0) && !armEdges.contains($0) }
            if !ok {
                issues.append(.turnstileInvalid(turnstile.pivot))
            }
            armEdges.formUnion(arms)
        }
        var blockTiles = Set<Tile>()
        for rotor in mechanisms.rotors {
            let pivot = rotor.pivot
            let quadrants = pivot.quadrants
            let block = pivot.blockEdges
            let ok = pivot.x >= 2 && pivot.y >= 2 && pivot.x <= width - 2 && pivot.y <= height - 2
                && quadrants.allSatisfy { !doors.contains($0) && features[$0].isEmpty && !grooveTiles.contains($0) && !blockTiles.contains($0) }
                && block.allSatisfy { !owned.contains($0) && !faceEdges.contains($0) && !armEdges.contains($0) }
            if !ok {
                issues.append(.rotorInvalid(pivot))
            }
            blockTiles.formUnion(quadrants)
            armEdges.formUnion(block)
        }

        // Moving floors: adjacent pit tiles, no walls along the path.
        for (index, floor) in mechanisms.movingFloors.enumerated() {
            var ok = floor.path.count >= 2 && floor.start >= 0 && floor.start < floor.period
            for tile in floor.path {
                if !contains(tile) || features[tile] != .pit || doors.contains(tile) || blockTiles.contains(tile) || grooveTiles.contains(tile) {
                    ok = false
                }
            }
            if ok {
                var steps = Array(zip(floor.path, floor.path.dropFirst()))
                if floor.loops {
                    steps.append((floor.path[floor.path.count - 1], floor.path[0]))
                }
                for (a, b) in steps {
                    guard let side = Direction.allCases.first(where: { a.moved($0) == b }) else {
                        ok = false
                        break
                    }

                    if edges.hasWall(at: a, side: side) || owned.contains(Edge(tile: a, side: side)) || armEdges.contains(Edge(tile: a, side: side)) {
                        ok = false
                    }
                }
            }
            if !ok {
                issues.append(.movingFloorInvalid(index))
            }
        }
        let period = clockPeriod
        if period > Self.maxClockPeriod {
            issues.append(.clockTooLong(period))
        } else {
            let floors = mechanisms.movingFloors
            for a in floors.indices {
                for b in floors.indices where b > a {
                    let meets = (0 ..< period).contains { turn in
                        let now = (floors[a].tile(after: turn), floors[b].tile(after: turn))
                        let next = (floors[a].tile(after: turn + 1), floors[b].tile(after: turn + 1))
                        return now.0 == now.1 || (now.0 == next.1 && now.1 == next.0)
                    }
                    if meets {
                        issues.append(.movingFloorsCollide(a, b))
                    }
                }
            }
        }

        let bits = mechanismStateBits
        if bits > 64 {
            issues.append(.tooMuchState(bits: bits))
        }

        // Neither actor may start inside a pit, on a box or a floor's path.
        let boxes = Set(mechanisms.grooves.map(\.boxTile))
        let paths = Set(mechanisms.movingFloors.flatMap(\.path))
        for start in [entrance.tile, minotaurStart] where features[start].contains(.pit) || boxes.contains(start) || paths.contains(start) {
            issues.append(.actorStartBlocked)
            break
        }
        return issues
    }
}

private func gcd(_ a: Int, _ b: Int) -> Int {
    b == 0 ? a : gcd(b, a % b)
}

private func lcm(_ a: Int, _ b: Int) -> Int {
    a / gcd(a, b) * b
}
