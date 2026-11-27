//
//  Level+ASCII.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// Builds levels from ASCII art, so tests read like the board they describe.
///
/// The first line is the north boundary. Cell rows alternate with edge rows:
///
/// ```
/// +-+-+-+
/// |T  |M|
/// + +-+ +
/// |    E|
/// +-+-+-+
/// ```
///
/// In a cell row, the character at each odd column is the tile (`T` entrance,
/// `E` exit, `M` Minotaur, `S` spikes, `X` spikes under the Minotaur, `P` a weight plate (link it with `features.setLink`), anything else empty) and a `|` between two tiles is
/// a wall. In an edge row a `-` under a tile is a wall on that tile's south
/// edge. Boundary characters are ignored (the boundary is always walled).
public extension Level {
    static func ascii(
        _ lines: [String],
        id: String = "test",
        entranceSide: Direction? = nil,
        exitSide: Direction? = nil,
        pinMinotaur: Bool = false,
    ) -> Level {
        let rows = lines.map { Array($0) }
        precondition(rows.count >= 3 && rows.count % 2 == 1, "ASCII level needs an odd number of lines")
        let height = (rows.count - 1) / 2
        let width = (rows[0].count - 1) / 2
        var edges = EdgeGrid(width: width, height: height)
        var features = FeatureGrid(width: width, height: height)
        var entrance: Tile?
        var exit: Tile?
        var minotaur: Tile?

        func char(_ row: Int, _ column: Int) -> Character {
            column < rows[row].count ? rows[row][column] : " "
        }

        for y in 0 ..< height {
            // ASCII row 1 is the northernmost tile row.
            let cellRow = 1 + 2 * (height - 1 - y)
            for x in 0 ..< width {
                let tile = Tile(x: x, y: y)
                switch char(cellRow, 1 + 2 * x) {
                case "T": entrance = tile

                case "E": exit = tile

                case "M": minotaur = tile

                case "S": features[tile] = .spikes

                case "P": features[tile] = .plate

                case "X":
                    minotaur = tile
                    features[tile] = .spikes

                default: break
                }
                if x + 1 < width, char(cellRow, 2 + 2 * x) == "|" {
                    edges.setWall(Edge(tile: tile, side: .east), true)
                }
                if y > 0, char(cellRow + 1, 1 + 2 * x) == "-" {
                    edges.setWall(Edge(tile: tile, side: .south), true)
                }
            }
        }

        guard let entrance, let exit, let minotaur else {
            preconditionFailure("ASCII level needs T, E and M")
        }

        let probe = Level(id: id, width: width, height: height, entrance: Door(tile: entrance, side: .west), exit: Door(tile: exit, side: .east), minotaurStart: minotaur)
        let entranceDoor = Door(tile: entrance, side: entranceSide ?? probe.boundarySides(of: entrance).first ?? .west)
        let exitDoor = Door(tile: exit, side: exitSide ?? probe.boundarySides(of: exit).first ?? .east)
        return Level(
            id: id,
            width: width,
            height: height,
            entrance: entranceDoor,
            exit: exitDoor,
            minotaurStart: minotaur,
            isMinotaurStartPinned: pinMinotaur,
            edges: edges,
            features: features,
        )
    }

    /// The level drawn in the same ASCII format ``ascii(_:id:entranceSide:exitSide:pinMinotaur:)`` reads.
    var asciiArt: [String] {
        var lines: [String] = []
        let border = "+" + String(repeating: "-+", count: width)
        lines.append(border)
        for y in stride(from: height - 1, through: 0, by: -1) {
            var cells = "|"
            var below = "+"
            for x in 0 ..< width {
                let tile = Tile(x: x, y: y)
                let spiked = features[tile].contains(.spikes)
                let mark: Character = tile == entrance.tile ? "T" : tile == exit.tile ? "E" : tile == minotaurStart ? (spiked ? "X" : "M") : (spiked ? "S" : " ")
                cells.append(mark)
                cells.append(x + 1 < width ? (edges.hasWall(at: tile, side: .east) ? "|" : " ") : "|")
                below.append(y == 0 || edges.hasWall(at: tile, side: .south) ? "-" : " ")
                below.append("+")
            }
            lines.append(cells)
            lines.append(below)
        }
        return lines
    }
}
