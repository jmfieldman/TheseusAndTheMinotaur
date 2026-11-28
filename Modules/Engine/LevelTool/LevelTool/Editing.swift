//
//  Editing.swift
//  Copyright © 2026 Theseus.
//

import LevelModel

/// The `edit` command's operations. Each is a word followed by a fixed
/// number of arguments; several can follow one another in one call:
///
///     edit level-0001 wall 2,3,n on  spike 4,4 on  minotaur 5,5
enum Editing {
    struct Operation: Sendable {
        let name: String
        let arguments: [String]
        let apply: @Sendable (inout Level, [String]) throws(ToolError) -> Void
    }

    static let usage = """
    edit operations (x,y = tile, x,y,s = the s side of that tile; s is n, e, s or w):
      wall x,y,s on|off          add or remove an interior wall
      lock x,y,s soft|wall|open  how the generator may treat that wall
      clear-walls                remove every unlocked interior wall
      spike|plate|pit|crumbling|ice x,y on|off   set or clear a tile feature
      clear x,y                  remove every feature from a tile
      conveyor x,y n|e|s|w|off   a conveyor belt pushing that way
      teleport x,y x,y           pair two tiles as teleporters
      link px,py x,y,s on|off    weight plate px,py opens/closes that wall
      medusa x,y,s on|off        a Medusa face on that wall, looking into tile x,y
      gate x,y,s on|off          a locking gate on that edge
      tile-lock x,y on|off       lock a tile's contents against the generator
      minotaur x,y               the Minotaur's start
      pin on|off                 pin the Minotaur start (the generator won't move it)
      entrance x,y,s             entrance door: tile and boundary side
      exit x,y,s                 exit door: tile and boundary side
      resize WxH                 resize the board (4–16 per side)
      name TEXT | notes TEXT     the display name / designer notes
    Other mechanisms (toggle plates, grooves, turnstiles, auto-turnstiles,
    moving floors) are edited in the level JSON directly; run `solve --save`
    afterwards to refresh the stored summary.
    """

    static let operations: [Operation] = [
        Operation(name: "wall", arguments: ["edge", "on|off"]) { level, args throws(ToolError) in
            let edge = try interiorEdge(args[0], in: level)
            try level.edges.setWall(edge, Parse.onOff(args[1]))
        },
        Operation(name: "lock", arguments: ["edge", "soft|wall|open"]) { level, args throws(ToolError) in
            let edge = try interiorEdge(args[0], in: level)
            let lock: WallLock =
                switch args[1].localizedLowercase {
                case "soft", "none", "off": .soft
                case "wall": .wall
                case "open": .open
                default: throw .usage("lock takes soft, wall or open, not “\(args[1])”")
                }
            level.edges.setLock(edge, lock)
        },
        Operation(name: "clear-walls", arguments: []) { level, _ throws(ToolError) in
            for edge in level.edges.interiorEdges where level.edges.lock(edge) == .soft {
                level.edges.setWall(edge, false)
            }
        },
        feature("spike", .spikes),
        feature("plate", .plate),
        feature("pit", .pit),
        feature("crumbling", .crumbling),
        feature("ice", .ice),
        Operation(name: "clear", arguments: ["tile"]) { level, args throws(ToolError) in
            let tile = try boardTile(args[0], in: level)
            level.features[tile] = []
        },
        Operation(name: "conveyor", arguments: ["tile", "side|off"]) { level, args throws(ToolError) in
            let tile = try boardTile(args[0], in: level)
            if args[1].localizedLowercase == "off" {
                level.features.setConveyor(tile, nil)
            } else {
                try level.features.setConveyor(tile, Parse.direction(args[1]))
            }
        },
        Operation(name: "teleport", arguments: ["tile", "tile"]) { level, args throws(ToolError) in
            let a = try boardTile(args[0], in: level)
            let b = try boardTile(args[1], in: level)
            guard a != b else {
                throw .usage("A teleporter needs two different tiles")
            }

            level.features.pairTeleporters(a, b)
        },
        Operation(name: "link", arguments: ["plate", "edge", "on|off"]) { level, args throws(ToolError) in
            let plate = try boardTile(args[0], in: level)
            guard level.features[plate].contains(.plate) else {
                throw .failure("\(plate.short) isn't a weight plate (add one with plate \(plate.short) on)")
            }

            let edge = try interiorEdge(args[1], in: level)
            try level.features.setLink(edge, to: Parse.onOff(args[2]) ? plate : nil)
        },
        Operation(name: "medusa", arguments: ["edge", "on|off"]) { level, args throws(ToolError) in
            let (tile, side) = try Parse.side(args[0])
            guard level.contains(tile) else {
                throw .usage("\(tile.short) is off the board")
            }

            try level.features.setMedusa(MedusaFace(tile: tile, side: side), Parse.onOff(args[1]))
        },
        Operation(name: "gate", arguments: ["edge", "on|off"]) { level, args throws(ToolError) in
            let edge = try interiorEdge(args[0], in: level)
            var gates = level.features.mechanisms.gates.filter { $0.edge != edge }
            if try Parse.onOff(args[1]) {
                gates.append(EdgeRecord(edge))
            }
            level.features.mechanisms.gates = gates
        },
        Operation(name: "tile-lock", arguments: ["tile", "on|off"]) { level, args throws(ToolError) in
            let tile = try boardTile(args[0], in: level)
            try level.features.setLocked(tile, Parse.onOff(args[1]))
        },
        Operation(name: "minotaur", arguments: ["tile"]) { level, args throws(ToolError) in
            level.minotaurStart = try boardTile(args[0], in: level)
        },
        Operation(name: "pin", arguments: ["on|off"]) { level, args throws(ToolError) in
            level.isMinotaurStartPinned = try Parse.onOff(args[0])
        },
        Operation(name: "entrance", arguments: ["door"]) { level, args throws(ToolError) in
            let (tile, side) = try Parse.side(args[0])
            level.entrance = Door(tile: tile, side: side)
        },
        Operation(name: "exit", arguments: ["door"]) { level, args throws(ToolError) in
            let (tile, side) = try Parse.side(args[0])
            level.exit = Door(tile: tile, side: side)
        },
        Operation(name: "resize", arguments: ["WxH"]) { level, args throws(ToolError) in
            let size = try Parse.size(args[0])
            guard (Level.minSide ... Level.maxSide).contains(size.width), (Level.minSide ... Level.maxSide).contains(size.height) else {
                throw .usage("Sides must be \(Level.minSide)–\(Level.maxSide)")
            }

            level.resize(width: size.width, height: size.height)
        },
        Operation(name: "name", arguments: ["text"]) { level, args throws(ToolError) in
            level.name = args[0]
        },
        Operation(name: "notes", arguments: ["text"]) { level, args throws(ToolError) in
            level.notes = args[0]
        },
    ]

    /// Applies every operation in `words`, in order.
    static func apply(_ words: [String], to level: inout Level) throws(ToolError) -> Int {
        var index = 0
        var count = 0
        while index < words.count {
            let word = words[index].localizedLowercase
            guard let operation = operations.first(where: { $0.name == word }) else {
                throw .usage("Unknown edit operation “\(words[index])”. Run `theseus-level help edit`.")
            }

            let end = index + 1 + operation.arguments.count
            guard end <= words.count else {
                throw .usage("\(operation.name) needs: \(operation.arguments.joined(separator: " "))")
            }

            try operation.apply(&level, Array(words[index + 1 ..< end]))
            index = end
            count += 1
        }
        return count
    }

    private static func feature(_ name: String, _ feature: TileFeatures) -> Operation {
        Operation(name: name, arguments: ["tile", "on|off"]) { level, args throws(ToolError) in
            let tile = try boardTile(args[0], in: level)
            var here = level.features[tile]
            if try Parse.onOff(args[1]) {
                here.insert(feature)
            } else {
                here.remove(feature)
            }
            level.features[tile] = here
        }
    }

    private static func boardTile(_ text: String, in level: Level) throws(ToolError) -> Tile {
        let tile = try Parse.tile(text)
        guard level.contains(tile) else {
            throw .usage("\(tile.short) is off the \(level.width)×\(level.height) board")
        }

        return tile
    }

    private static func interiorEdge(_ text: String, in level: Level) throws(ToolError) -> Edge {
        let (tile, side) = try Parse.side(text)
        guard level.contains(tile) else {
            throw .usage("\(tile.short) is off the board")
        }

        let edge = Edge(tile: tile, side: side)
        guard level.edges.isInterior(edge) else {
            throw .usage("\(text) is on the border; only interior walls can change")
        }

        return edge
    }
}
