//
//  LevelTool.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelGenerator
import LevelModel
import LevelSolver

/// `theseus-level`: create, inspect, solve, edit and generate level files
/// from the command line (`docs/engineering/level-tool.md`). Built for an
/// agent (or a person) iterating on many levels: every command reads and
/// writes the same JSON files as the level editor, in the same folders.
public enum LevelTool {
    /// What a run printed and how it ended.
    public struct Outcome: Sendable {
        public var status: Int32
        public var output: String
        public var error: String
    }

    static let usage = """
    theseus-level <command> [arguments] [--levels DIR]

    Levels are named by id (found in any subfolder) or by a path to a .json file.
    The level folder is --levels, else $THESEUS_LEVELS, else the repo's Levels/.
    Coordinates: x,y with x right and y up from 0; an edge is x,y,side (n e s w).

      list [FOLDER] [--json]          every level with its stored summary
      show LEVEL [--key] [--route]    ASCII board and legend (--key explains glyphs,
                                      --route replays the optimal route)
      solve LEVEL... | --all | --folder F  [--save] [--json] [--config FILE]
                                      solve and report (--save stores the summary)
      play LEVEL MOVES [--minotaur x,y]
                                      replay moves (n e s w, . waits) turn by turn
      new ID [--size WxH] [--folder F] [--entrance x,y,s] [--exit x,y,s]
             [--minotaur x,y] [--name TEXT] [--show]
                                      a new empty level, saved and solved
      edit LEVEL OPERATION... [--dry-run] [--show]
                                      change a level, re-solve and save
                                      (`help edit` lists the operations)
      move LEVEL FOLDER               move a level (and its .voxels) to a folder ("" = top)
      generate BASE [--config FILE] [--set key=value]... [--seed N] [--runs K]
               [--keep N] [--save-to FOLDER] [--prefix P] [--timeout SECONDS]
               [--show] [--json]
                                      evolve the base level's walls; list the best,
                                      optionally saving them as new levels
      config [--config FILE] [--set key=value]...
                                      print the generator configuration (defaults
                                      plus overrides): the keys generate accepts
      maps CAMPAIGN [--biome ID]... [--force] [--preview DIR]
                                      build the campaign's Crete map (--biome crete) and
                                      biome maps that are missing or stale (--force:
                                      all), saved in map/ and <biome>/map/; --preview
                                      writes a top-down PNG of each
      help [edit]
    """

    /// Runs one command line and prints its output (the executable's entry).
    public static func main(_ arguments: [String]) -> Int32 {
        let outcome = run(
            arguments,
            currentDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true),
            environment: ProcessInfo.processInfo.environment,
        )
        if !outcome.output.isEmpty {
            FileHandle.standardOutput.write(Data((outcome.output + "\n").utf8))
        }
        if !outcome.error.isEmpty {
            FileHandle.standardError.write(Data((outcome.error + "\n").utf8))
        }
        return outcome.status
    }

    /// Runs one command line, returning what it would print.
    public static func run(_ arguments: [String], currentDirectory: URL, environment: [String: String]) -> Outcome {
        var command = arguments.first ?? "help"
        var rest = Array(arguments.dropFirst())
        // --levels may come anywhere.
        var levelsOption: String?
        if let index = rest.firstIndex(of: "--levels"), index + 1 < rest.count {
            levelsOption = rest[index + 1]
            rest.removeSubrange(index ... index + 1)
        }
        if command == "--levels", rest.count >= 2 {
            levelsOption = rest[0]
            command = rest[1]
            rest = Array(rest.dropFirst(2))
        }
        let store = LevelStore(
            root: LevelStore.root(option: levelsOption, environment: environment, currentDirectory: currentDirectory),
            currentDirectory: currentDirectory,
        )
        do throws(ToolError) {
            let output = command == "maps" ? try Maps.run(rest, currentDirectory: currentDirectory) : try dispatch(command, rest, store: store)
            return Outcome(status: 0, output: output, error: "")
        } catch {
            return Outcome(status: error.exitCode, output: "", error: "error: " + error.message)
        }
    }

    private static func dispatch(_ command: String, _ rest: [String], store: LevelStore) throws(ToolError) -> String {
        switch command {
        case "help", "-h", "--help": rest.first == "edit" ? Editing.usage : usage
        case "list": try list(rest, store)
        case "show": try show(rest, store)
        case "solve": try solve(rest, store)
        case "play": try play(rest, store)
        case "new": try new(rest, store)
        case "edit": try edit(rest, store)
        case "move": try move(rest, store)
        case "generate": try generate(rest, store)
        case "config": try config(rest, store)
        default: throw .usage("Unknown command “\(command)”. Run `theseus-level help`.")
        }
    }

    // MARK: Commands

    private static func list(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, flags: ["json"])
        let levels = try store.all(in: arguments.positionals.first)
        if arguments.flag("json") {
            struct Row: Encodable {
                var id: String
                var name: String
                var folder: String
                var width: Int
                var height: Int
                var elements: [String]
                var summary: SolverSummary?
                var generated: Bool
            }
            return try encode(levels.map {
                Row(id: $0.level.id, name: $0.level.name, folder: $0.folder, width: $0.level.width, height: $0.level.height, elements: Report.elements(of: $0.level), summary: $0.level.solverSummary, generated: $0.level.generation != nil)
            })
        }
        guard !levels.isEmpty else {
            return "No levels in \(store.root.path)"
        }

        var lines = ["\(levels.count) level\(levels.count == 1 ? "" : "s") in \(store.root.path)"]
        var folder: String?
        for located in levels {
            if located.folder != folder {
                folder = located.folder
                lines.append(located.folder.isEmpty ? "(top level)" : located.folder + "/")
            }
            let level = located.level
            let size = "\(level.width)x\(level.height)"
            let stats = level.solverSummary.map { "\($0.moveCount) moves, interest \($0.interest), \($0.decisionTurns) decisions" } ?? "no stored solve"
            let elements = Report.elements(of: level).joined(separator: ", ")
            lines.append("  \(level.id)\(level.name.isEmpty ? "" : " “\(level.name)”")  \(size)  \(stats)\(elements.isEmpty ? "" : "  [\(elements)]")\(level.generation == nil ? "" : "  (generated)")")
        }
        return lines.joined(separator: "\n")
    }

    private static func show(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, flags: ["key", "route"])
        let located = try store.locate(arguments.positional(0, "level"))
        var lines = ["\(located.level.id)\(located.level.name.isEmpty ? "" : " “\(located.level.name)”")\(located.folder.isEmpty ? "" : " [\(located.folder)]")  \(located.level.width)×\(located.level.height)"]
        lines += BoardText.render(located.level)
        let issues = located.level.issues
        if !issues.isEmpty {
            lines.append("INVALID: " + issues.map(\.description).joined(separator: "; "))
        }
        if arguments.flag("route") {
            let report = Report(located.level, folder: located.folder, weights: .standard)
            if let route = report.route {
                lines.append("optimal route (\(route.count + 1) moves): \(route)")
                lines += try Playback.transcript(located.level, moves: route)
            } else {
                lines.append("no route: the level isn't solvable from its start")
            }
        }
        if arguments.flag("key") {
            lines.append(BoardText.key)
        }
        return lines.joined(separator: "\n")
    }

    private static func solve(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["folder", "config"], flags: ["all", "save", "json"])
        let weights = try configuration(arguments, store).weights
        var targets: [LevelStore.Located] = []
        if arguments.flag("all") || arguments.value("folder") != nil {
            targets = try store.all(in: arguments.value("folder"))
        }
        for reference in arguments.positionals {
            try targets.append(store.locate(reference))
        }
        guard !targets.isEmpty else {
            throw .usage("Name a level, or use --all or --folder F")
        }

        var reports: [Report] = []
        var saved = 0
        for target in targets {
            let report = Report(target.level, folder: target.folder, weights: weights)
            reports.append(report)
            if arguments.flag("save"), report.issues.isEmpty, target.level.solverSummary != report.summary {
                var level = target.level
                level.solverSummary = report.summary
                try store.write(level, to: target.url)
                saved += 1
            }
        }
        if arguments.flag("json") {
            return try encode(reports.count == 1 ? AnyEncodable(reports[0]) : AnyEncodable(reports))
        }
        var text = reports.map(\.text).joined(separator: "\n\n")
        if arguments.flag("save") {
            text += "\n\nsaved \(saved) updated summar\(saved == 1 ? "y" : "ies")"
        }
        return text
    }

    private static func play(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["minotaur"])
        var level = try store.locate(arguments.positional(0, "level")).level
        if let minotaur = arguments.value("minotaur") {
            level.minotaurStart = try Parse.tile(minotaur)
        }
        let moves = arguments.positionals.dropFirst().joined()
        return try Playback.transcript(level, moves: moves).joined(separator: "\n")
    }

    private static func new(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["size", "folder", "entrance", "exit", "minotaur", "name"], flags: ["show"])
        let id = try arguments.positional(0, "id")
        let size = try arguments.value("size").map(Parse.size) ?? (width: 8, height: 8)
        guard (Level.minSide ... Level.maxSide).contains(size.width), (Level.minSide ... Level.maxSide).contains(size.height) else {
            throw .usage("Sides must be \(Level.minSide)–\(Level.maxSide)")
        }

        var level = Level(
            id: id,
            name: arguments.value("name") ?? "",
            width: size.width,
            height: size.height,
            entrance: Door(tile: Tile(x: 0, y: 0), side: .west),
            exit: Door(tile: Tile(x: size.width - 1, y: size.height - 1), side: .east),
            minotaurStart: Tile(x: size.width / 2, y: size.height / 2),
        )
        if let entrance = arguments.value("entrance") {
            let door = try Parse.side(entrance)
            level.entrance = Door(tile: door.tile, side: door.side)
        }
        if let exit = arguments.value("exit") {
            let door = try Parse.side(exit)
            level.exit = Door(tile: door.tile, side: door.side)
        }
        if let minotaur = arguments.value("minotaur") {
            level.minotaurStart = try Parse.tile(minotaur)
        }
        guard level.isValid else {
            throw .failure("That level isn't valid: " + level.issues.map(\.description).joined(separator: "; "))
        }

        let folder = arguments.value("folder") ?? ""
        let url = try store.newURL(id: id, folder: folder)
        let report = Report(level, folder: folder, weights: .standard)
        level.solverSummary = report.summary
        try store.write(level, to: url)
        var lines = ["created \(url.path)", report.text]
        if arguments.flag("show") {
            lines += BoardText.render(level)
        }
        return lines.joined(separator: "\n")
    }

    private static func edit(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, flags: ["dry-run", "show"])
        let located = try store.locate(arguments.positional(0, "level"))
        var level = located.level
        let count = try Editing.apply(Array(arguments.positionals.dropFirst()), to: &level)
        guard count > 0 else {
            throw .usage("No operations given. Run `theseus-level help edit`.")
        }

        let report = Report(level, folder: located.folder, weights: .standard)
        var lines: [String] = []
        if !report.issues.isEmpty {
            lines.append("not saved: the edited level is invalid")
        } else if arguments.flag("dry-run") {
            lines.append("dry run: \(count) operation\(count == 1 ? "" : "s") applied, not saved")
        } else {
            level.solverSummary = report.summary
            try store.write(level, to: located.url)
            lines.append("saved \(count) operation\(count == 1 ? "" : "s") to \(located.url.path)")
        }
        lines.append(report.text)
        if arguments.flag("show") {
            lines += BoardText.render(level)
        }
        guard report.issues.isEmpty else {
            throw .failure(lines.joined(separator: "\n"))
        }

        return lines.joined(separator: "\n")
    }

    private static func move(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw)
        let located = try store.locate(arguments.positional(0, "level"))
        let folder = arguments.positionals.count > 1 ? arguments.positionals[1] : ""
        let target = try store.move(located, to: folder == "." || folder == "/" ? "" : folder)
        return "moved \(located.level.id) to \(target.path)"
    }

    private static func generate(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["config", "set", "seed", "runs", "keep", "save-to", "prefix", "timeout", "name"], flags: ["show", "json"])
        let located = try store.locate(arguments.positional(0, "base level"))
        guard located.level.isValid else {
            throw .failure("The base level isn't valid: " + located.level.issues.map(\.description).joined(separator: "; "))
        }

        var configuration = try configuration(arguments, store)
        if let seed = arguments.value("seed") {
            guard let value = UInt64(seed) else {
                throw .usage("--seed needs a whole number")
            }

            configuration.seed = value
        }
        let runs = try arguments.int("runs") ?? 1
        let keep = try arguments.int("keep") ?? configuration.resultCount
        guard runs >= 1, keep >= 1 else {
            throw .usage("--runs and --keep must be at least 1")
        }

        let timeout = try arguments.int("timeout")
        let deadline = timeout.map { ContinuousClock.now + .seconds($0) }
        var run = GenerationRun(base: located.level, configuration: configuration, runs: runs, keep: keep, deadline: deadline)
        let results = run.run()

        var ids: [String]?
        var savedPaths: [String] = []
        if let folder = arguments.value("save-to") {
            var taken = store.ids()
            let prefix = arguments.value("prefix") ?? located.level.id + "-g"
            var assigned: [String] = []
            for result in results {
                let id = store.nextID(prefix: prefix, taken: taken)
                taken.insert(id)
                assigned.append(id)
                var level = result.level
                level.id = id
                level.name = arguments.value("name") ?? ""
                level.notes = "Generated from \(located.level.id) by theseus-level (seed \(result.seed))."
                level.solverSummary = result.statistics.summary
                let url = try store.newURL(id: id, folder: folder)
                try store.write(level, to: url)
                savedPaths.append(url.path)
            }
            ids = assigned
        }

        if arguments.flag("json") {
            struct Row: Encodable {
                var id: String?
                var fitness: Int
                var seed: UInt64
                var summary: SolverSummary
                var elements: [String]
            }
            return try encode(results.enumerated().map { index, result in
                Row(id: ids?[index], fitness: result.fitness, seed: result.seed, summary: result.statistics.summary, elements: Report.elements(of: result.level))
            })
        }
        var lines = run.log
        lines.append(results.isEmpty ? "no solvable candidates; try more generations, more runs or looser limits" : "best \(results.count) distinct result\(results.count == 1 ? "" : "s"):")
        if !results.isEmpty {
            lines += GenerationRun.table(results, ids: ids)
        }
        if !savedPaths.isEmpty {
            lines.append("saved \(savedPaths.count) level\(savedPaths.count == 1 ? "" : "s") in \(arguments.value("save-to").map { $0.isEmpty ? "the top level" : $0 } ?? "")")
        }
        if arguments.flag("show") {
            for (index, result) in results.enumerated() {
                lines.append("")
                lines.append("#\(index + 1)\(ids.map { " " + $0[index] } ?? "")  fitness \(result.fitness)")
                lines += BoardText.render(result.level)
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func config(_ raw: [String], _ store: LevelStore) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["config", "set"])
        return try ConfigurationBuilder.json(configuration(arguments, store))
    }

    // MARK: Helpers

    private static func configuration(_ arguments: Arguments, _ store: LevelStore) throws(ToolError) -> GeneratorConfiguration {
        let file = arguments.value("config").map { URL(fileURLWithPath: $0, relativeTo: store.currentDirectory) }
        return try ConfigurationBuilder.make(file: file, sets: arguments.values("set"))
    }

    private static func encode(_ value: some Encodable) throws(ToolError) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            return try String(decoding: encoder.encode(value), as: UTF8.self)
        } catch {
            throw .failure("Couldn't encode JSON: \(error)")
        }
    }
}

/// Lets `solve --json` print one report or several.
private struct AnyEncodable: Encodable {
    let value: any Encodable

    init(_ value: any Encodable) {
        self.value = value
    }

    func encode(to encoder: any Encoder) throws {
        try value.encode(to: encoder)
    }
}
