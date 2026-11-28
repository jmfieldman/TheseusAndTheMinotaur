//
//  BoardText.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// Draws a level as ASCII art plus a legend: one character per tile, one
/// per edge, `+` corners, x right and y up from 0 (as the tool's
/// coordinates). Everything a glyph can't say (links, faces, mechanisms) is
/// listed under the board.
enum BoardText {
    static let key = """
    key: tiles  T entrance  E exit  M minotaur start (X on spikes)  S spikes  P weight plate  O pit
                C crumbling  I ice  > < ^ v conveyor  1-9 teleporter pair  A B toggle plates
                # groove box  : groove track  F moving floor (now)
         edges  | - wall  # = locked wall  , . locked open  p plate-linked  t toggle-linked
                G locking gate  * turnstile arm  @ wall with a Medusa face; a gap in the border is a door
       corners  + post  o turnstile pivot  r auto-turnstile pivot
    """

    static func render(_ level: Level) -> [String] {
        let width = level.width
        let height = level.height
        let features = level.features
        let mechanisms = features.mechanisms
        let gates = Set(mechanisms.gates.map(\.edge))
        let toggled = Set(mechanisms.toggleLinks.map(\.edge.edge))
        let linked = Set(features.links.map(\.edge))
        let faces = Set(features.medusas.map(\.edge))
        var arms = Set<Edge>()
        for turnstile in mechanisms.turnstiles {
            for direction in turnstile.armDirections {
                arms.insert(turnstile.pivot.arm(direction))
            }
        }
        let turnstilePivots = Set(mechanisms.turnstiles.map(\.pivot))
        let rotorPivots = Set(mechanisms.rotors.map(\.pivot))
        let floors = Set(mechanisms.movingFloors.map { $0.tile(after: 0) })
        var teleporterDigits: [Tile: Character] = [:]
        for (index, pair) in features.teleporters.enumerated() {
            let digit = Character(String((index % 9) + 1))
            teleporterDigits[pair.a] = digit
            teleporterDigits[pair.b] = digit
        }

        func tileGlyph(_ tile: Tile) -> Character {
            let here = features[tile]
            if tile == level.entrance.tile {
                return "T"
            }
            if tile == level.exit.tile {
                return "E"
            }
            if tile == level.minotaurStart {
                return here.contains(.spikes) ? "X" : "M"
            }
            if let groove = mechanisms.grooves.first(where: { $0.contains(tile) }) {
                return groove.boxTile == tile ? "#" : ":"
            }
            if floors.contains(tile) {
                return "F"
            }
            if let direction = features.conveyor(at: tile) {
                switch direction {
                case .north: return "^"
                case .east: return ">"
                case .south: return "v"
                case .west: return "<"
                }
            }
            if let digit = teleporterDigits[tile] {
                return digit
            }
            if let plate = features.togglePlate(at: tile) {
                return plate.role == .a ? "A" : "B"
            }
            let order: [(TileFeatures, Character)] = [(.pit, "O"), (.crumbling, "C"), (.ice, "I"), (.spikes, "S"), (.plate, "P")]
            for (feature, glyph) in order where here.contains(feature) {
                return glyph
            }
            return " "
        }

        func edgeGlyph(_ edge: Edge, vertical: Bool) -> Character {
            if arms.contains(edge) {
                return "*"
            }
            if gates.contains(edge) {
                return "G"
            }
            if toggled.contains(edge) {
                return "t"
            }
            if linked.contains(edge) {
                return "p"
            }
            let wall = level.edges.hasWall(edge)
            if wall, faces.contains(edge) {
                return "@"
            }
            switch (level.edges.lock(edge), wall) {
            case (.wall, _): return vertical ? "#" : "="
            case (.open, _): return vertical ? "," : "."
            case (.soft, true): return vertical ? "|" : "-"
            case (.soft, false): return " "
            }
        }

        func corner(_ x: Int, _ y: Int) -> Character {
            let junction = Junction(x: x, y: y)
            if turnstilePivots.contains(junction) {
                return "o"
            }
            if rotorPivots.contains(junction) {
                return "r"
            }
            return "+"
        }

        func isDoor(_ tile: Tile, _ side: Direction) -> Bool {
            (level.entrance.tile == tile && level.entrance.side == side) || (level.exit.tile == tile && level.exit.side == side)
        }

        var lines: [String] = []
        let pad = "    "
        if width > 10 {
            lines.append(pad + " " + (0 ..< width).map { $0 >= 10 ? String($0 / 10) : " " }.joined(separator: " "))
        }
        lines.append(pad + " " + (0 ..< width).map { String($0 % 10) }.joined(separator: " "))

        // The north border.
        var top = pad
        for x in 0 ..< width {
            top.append(corner(x, height))
            top.append(isDoor(Tile(x: x, y: height - 1), .north) ? " " : "-")
        }
        top.append(corner(width, height))
        lines.append(top)

        for y in stride(from: height - 1, through: 0, by: -1) {
            var cells = (y < 10 ? "  " : " ") + String(y) + " "
            cells.append(isDoor(Tile(x: 0, y: y), .west) ? " " : "|")
            var below = pad
            for x in 0 ..< width {
                let tile = Tile(x: x, y: y)
                cells.append(tileGlyph(tile))
                if x + 1 < width {
                    cells.append(edgeGlyph(Edge(tile: tile, side: .east), vertical: true))
                } else {
                    cells.append(isDoor(tile, .east) ? " " : "|")
                }
                below.append(corner(x, y))
                if y == 0 {
                    below.append(isDoor(tile, .south) ? " " : "-")
                } else {
                    below.append(edgeGlyph(Edge(tile: tile, side: .south), vertical: false))
                }
            }
            below.append(corner(width, y))
            lines.append(cells)
            lines.append(below)
        }
        return lines + legend(level)
    }

    /// What the glyphs can't show.
    static func legend(_ level: Level) -> [String] {
        let features = level.features
        let mechanisms = features.mechanisms
        var lines: [String] = []
        lines.append("doors: entrance \(level.entrance.tile.short) \(level.entrance.side.name), exit \(level.exit.tile.short) \(level.exit.side.name); minotaur starts \(level.minotaurStart.short)\(level.isMinotaurStartPinned ? " (pinned)" : " (not pinned: the generator may move it)")")
        for plate in features.plates {
            let links = features.links(of: plate).map { "\($0.short) (\(level.edges.hasWall($0) ? "wall" : "open") at rest)" }
            lines.append("plate \(plate.short) toggles " + (links.isEmpty ? "nothing" : links.joined(separator: ", ")))
        }
        for face in features.medusas {
            lines.append("medusa on the \(face.side.letter) wall of \(face.tile.short), looking \(face.gaze.name)")
        }
        for (index, pair) in features.teleporters.enumerated() {
            lines.append("teleporter \((index % 9) + 1): \(pair.a.short) <-> \(pair.b.short)")
        }
        let groups = Set(features.togglePlates.map(\.group)).sorted()
        for group in groups {
            let plates = features.togglePlates(in: group).map { "\($0.role == .a ? "A" : "B") \($0.tile.short)" }
            let edges = mechanisms.toggleLinks.filter { $0.group == group }.map { "\($0.edge.edge.short) (\($0.wallWhenA ? "wall" : "open") after A)" }
            lines.append("toggle group \(group): \(plates.joined(separator: ", ")); edges " + (edges.isEmpty ? "none" : edges.joined(separator: ", ")))
        }
        if !mechanisms.gates.isEmpty {
            lines.append("locking gates: " + mechanisms.gates.map(\.edge.short).joined(separator: ", "))
        }
        for groove in mechanisms.grooves {
            lines.append("groove from \(groove.start.short) \(groove.direction.name) ×\(groove.length), box at \(groove.boxTile.short)")
        }
        for turnstile in mechanisms.turnstiles {
            lines.append("turnstile pivot \(turnstile.pivot.x),\(turnstile.pivot.y) (corner below-left of tile \(turnstile.pivot.x),\(turnstile.pivot.y)), arms \(turnstile.armDirections.map(\.letter).joined(separator: ","))")
        }
        for rotor in mechanisms.rotors {
            lines.append("auto-turnstile pivot \(rotor.pivot.x),\(rotor.pivot.y), \(rotor.clockwise ? "clockwise" : "anticlockwise")")
        }
        for floor in mechanisms.movingFloors {
            lines.append("moving floor \(floor.loops ? "loop" : "back and forth"): " + floor.path.map(\.short).joined(separator: " -> ") + ", now at \(floor.tile(after: 0).short)")
        }
        let locked = features.lockedTiles
        if !locked.isEmpty {
            lines.append("generator-locked tiles: " + locked.map(\.short).joined(separator: " "))
        }
        return lines
    }
}
