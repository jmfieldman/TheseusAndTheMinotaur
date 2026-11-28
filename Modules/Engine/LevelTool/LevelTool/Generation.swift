//
//  Generation.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelGenerator
import LevelModel
import LevelSolver

/// Builds a `GeneratorConfiguration` from the defaults, an optional JSON
/// file that overrides some keys, and `--set key.path=value` overrides.
/// Unknown keys are errors, so a typo never silently does nothing.
enum ConfigurationBuilder {
    static func make(file: URL?, sets: [String]) throws(ToolError) -> GeneratorConfiguration {
        var object = defaults()
        if let file {
            let data: Data
            do {
                data = try Data(contentsOf: file)
            } catch {
                throw .failure("Couldn't read \(file.path): \(error.localizedDescription)")
            }
            guard let overrides = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw .failure("\(file.path) isn't a JSON object")
            }

            try merge(overrides, into: &object, path: "")
        }
        for assignment in sets {
            guard let equals = assignment.firstIndex(of: "=") else {
                throw .usage("--set takes key=value, like featureLimits.spikes.max=3")
            }

            let path = assignment[..<equals].split(separator: ".").map(String.init)
            let text = String(assignment[assignment.index(after: equals)...])
            let value: Any = (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)) ?? text
            try set(value, at: path, in: &object)
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: object)
            return try JSONDecoder().decode(GeneratorConfiguration.self, from: data)
        } catch {
            throw .usage("That configuration doesn't fit: \(error)")
        }
    }

    /// The configuration as pretty, key-sorted JSON.
    static func json(_ configuration: GeneratorConfiguration) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? String(decoding: encoder.encode(configuration), as: UTF8.self)) ?? "{}"
    }

    private static func defaults() -> [String: Any] {
        let data = (try? JSONEncoder().encode(GeneratorConfiguration())) ?? Data("{}".utf8)
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    private static func merge(_ overrides: [String: Any], into object: inout [String: Any], path: String) throws(ToolError) {
        for (key, value) in overrides {
            let keyPath = path.isEmpty ? key : path + "." + key
            guard let existing = object[key] else {
                throw .usage("Unknown configuration key “\(keyPath)”. Run `theseus-level config` for the keys.")
            }

            if var nested = existing as? [String: Any], let nestedOverrides = value as? [String: Any] {
                try merge(nestedOverrides, into: &nested, path: keyPath)
                object[key] = nested
            } else {
                object[key] = value
            }
        }
    }

    private static func set(_ value: Any, at path: [String], in object: inout [String: Any]) throws(ToolError) {
        guard let key = path.first, let existing = object[key] else {
            throw .usage("Unknown configuration key “\(path.joined(separator: "."))”. Run `theseus-level config` for the keys.")
        }

        if path.count == 1 {
            object[key] = value
            return
        }
        guard var nested = existing as? [String: Any] else {
            throw .usage("“\(key)” has no sub-keys")
        }

        try set(value, at: Array(path.dropFirst()), in: &nested)
        object[key] = nested
    }
}

/// `generate`: runs the generator one or more times from a base level and
/// collects the distinct best results.
struct GenerationRun {
    struct Result {
        var level: Level
        var fitness: Int
        var statistics: RouteStatistics
        var seed: UInt64
    }

    var base: Level
    var configuration: GeneratorConfiguration
    var runs: Int
    var keep: Int
    var deadline: ContinuousClock.Instant?

    /// One line per run, for progress.
    private(set) var log: [String] = []
    private(set) var stoppedEarly = false

    mutating func run() -> [Result] {
        var results: [Result] = []
        var seen = Set<Level>()
        let clock = ContinuousClock()
        for index in 0 ..< runs {
            if let deadline, clock.now >= deadline {
                stoppedEarly = true
                log.append("stopped before run \(index + 1): out of time")
                break
            }

            var configuration = configuration
            configuration.seed = self.configuration.seed &+ UInt64(index)
            var isCancelled: (@Sendable () -> Bool)?
            if let deadline {
                isCancelled = { ContinuousClock.now >= deadline }
            }
            let start = clock.now
            let result = LevelGenerator.run(base: base, configuration: configuration, isCancelled: isCancelled)
            var added = 0
            for generated in result.levels {
                var key = generated.level
                key.generation = nil
                key.solverSummary = nil
                guard seen.insert(key).inserted else {
                    continue
                }

                results.append(Result(level: generated.level, fitness: generated.fitness, statistics: generated.statistics, seed: configuration.seed))
                added += 1
            }
            let seconds = (Double((clock.now - start).components.seconds) + Double((clock.now - start).components.attoseconds) * 1E-18).rounded(toPlaces: 1)
            let best = result.levels.map(\.fitness).max().map(String.init) ?? "none"
            log.append("run \(index + 1)/\(runs) seed \(configuration.seed): \(result.levels.count) results (\(added) new), best fitness \(best), \(result.generationsRun) generations, \(seconds) s\(result.wasCancelled ? ", cut short by --timeout" : "")")
            if result.wasCancelled {
                stoppedEarly = true
                break
            }
        }
        results.sort { $0.fitness != $1.fitness ? $0.fitness > $1.fitness : $0.seed < $1.seed }
        return Array(results.prefix(max(keep, 1)))
    }

    static func table(_ results: [Result], ids: [String]? = nil) -> [String] {
        var lines = ["  #  fitness  moves  interest  decisions  traps  minotaur  doomed  seed      elements" + (ids == nil ? "" : "  id")]
        for (index, result) in results.enumerated() {
            let stats = result.statistics
            let turns = max(stats.turns, 1)
            let columns = [
                pad(String(index + 1), 3),
                pad(String(result.fitness), 8),
                pad(String(stats.turns + 1), 6),
                pad(String(stats.interest), 9),
                pad("\(stats.decisionTurns) \(percent(stats.decisionTurns, turns))", 10),
                pad(String(stats.trapOptions), 6),
                pad(percent(stats.minotaurActiveTurns, turns), 8),
                pad(percent(stats.reachability.doomed, max(stats.reachability.states, 1)), 6),
                pad(String(result.seed), 8, left: true),
            ]
            let elements = Report.elements(of: result.level).joined(separator: ",")
            lines.append(columns.joined(separator: "  ") + "  " + (elements.isEmpty ? "-" : elements) + (ids.map { "  " + $0[index] } ?? ""))
        }
        return lines
    }

    private static func percent(_ part: Int, _ whole: Int) -> String {
        "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
    }

    private static func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
        let padding = String(repeating: " ", count: max(0, width - text.count))
        return left ? text + padding : padding + text
    }
}
