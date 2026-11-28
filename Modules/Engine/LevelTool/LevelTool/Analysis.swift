//
//  Analysis.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelModel
import LevelSolver

/// Everything the solver says about one level, for `solve` (text or JSON).
struct Report: Encodable {
    struct StartOption: Encodable {
        var tile: String
        var turns: Int
        var interest: Int
    }

    var id: String
    var name: String
    var folder: String
    var width: Int
    var height: Int
    /// Validation problems; a level with any isn't solved.
    var issues: [String]
    /// What the level is built from, like `spikes×2`.
    var elements: [String]
    var solvable: Bool
    /// The solver gave up: too many states.
    var overflowed: Bool
    var states: Int
    var winnableStates: Int
    var solveMilliseconds: Double
    var summary: SolverSummary?
    /// The optimal route from the start: `n e s w` moves, `.` waits.
    var route: String?
    /// The best Minotaur starts with Theseus at the entrance (unpinned levels).
    var minotaurStarts: [StartOption]
    var isMinotaurStartPinned: Bool
    var generation: GenerationInfo?

    /// Solves `level`. Invalid levels report their issues and aren't solved.
    init(_ level: Level, folder: String, weights: InterestWeights) {
        self.id = level.id
        self.name = level.name
        self.folder = folder
        self.width = level.width
        self.height = level.height
        self.issues = level.issues.map(\.description)
        self.elements = Self.elements(of: level)
        self.isMinotaurStartPinned = level.isMinotaurStartPinned
        self.generation = level.generation
        self.solvable = false
        self.overflowed = false
        self.states = 0
        self.winnableStates = 0
        self.solveMilliseconds = 0
        self.minotaurStarts = []
        guard issues.isEmpty else {
            return
        }

        let clock = ContinuousClock()
        var table: SolveTable?
        let elapsed = clock.measure {
            table = LevelSolver.solve(level, weights: weights)
        }
        guard let table else {
            return
        }

        self.solveMilliseconds = (Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) * 1E-15).rounded(toPlaces: 2)
        self.overflowed = table.overflowed
        self.states = table.stateCount
        self.winnableStates = table.winnableStateCount
        if let solution = table.startSolution {
            self.solvable = true
            self.summary = solution.summary
            self.route = Self.route(solution.actions)
        }
        if !level.isMinotaurStartPinned {
            self.minotaurStarts = table.minotaurStartOptions().prefix(5).map {
                StartOption(tile: $0.tile.short, turns: $0.turns, interest: $0.interest)
            }
        }
    }

    static func route(_ actions: [Action]) -> String {
        String(actions.map(letter))
    }

    static func letter(_ action: Action) -> Character {
        switch action {
        case .north: "n"
        case .east: "e"
        case .south: "s"
        case .west: "w"
        case .wait: "."
        }
    }

    /// The level's ingredients, like `["spikes×2", "plates×1"]`.
    static func elements(of level: Level) -> [String] {
        let features = level.features
        let mechanisms = features.mechanisms
        var counts: [(String, Int)] = TileFeatures.named.map { feature, name in
            (name, features.tiles(with: feature).count)
        }
        counts.append(("plate links", features.links.count))
        counts.append(("medusas", features.medusas.count))
        counts.append(("gates", mechanisms.gates.count))
        counts.append(("toggle links", mechanisms.toggleLinks.count))
        counts.append(("grooves", mechanisms.grooves.count))
        counts.append(("turnstiles", mechanisms.turnstiles.count))
        counts.append(("auto-turnstiles", mechanisms.rotors.count))
        counts.append(("moving floors", mechanisms.movingFloors.count))
        return counts.filter { $0.1 > 0 }.map { "\($0.0)×\($0.1)" }
    }

    /// A few lines for people (and agents) to read.
    var text: String {
        var lines: [String] = []
        let title = name.isEmpty ? id : "\(id) “\(name)”"
        lines.append("\(title)\(folder.isEmpty ? "" : " [\(folder)]")  \(width)×\(height)\(elements.isEmpty ? "" : "  " + elements.joined(separator: ", "))")
        if !issues.isEmpty {
            lines.append("  INVALID: " + issues.joined(separator: "; "))
            return lines.joined(separator: "\n")
        }
        if overflowed {
            lines.append("  UNSOLVED: more than \(SolverWorkspace.maxStates) states; the solver gave up")
            return lines.joined(separator: "\n")
        }
        guard let summary else {
            lines.append("  UNSOLVABLE from the start (\(winnableStates) of \(states) states can win)")
            if !minotaurStarts.isEmpty {
                lines.append("  solvable Minotaur starts: " + minotaurStarts.map { "\($0.tile) (\($0.turns) turns, interest \($0.interest))" }.joined(separator: ", "))
            }
            return lines.joined(separator: "\n")
        }

        let turns = max(summary.turnsToExit, 1)
        lines.append("  solvable: \(summary.moveCount) moves, interest \(summary.interest)")
        lines.append("  decisions \(summary.decisionTurns)/\(turns) (\(percent(summary.decisionTurns, turns))), traps \(summary.trapOptions), waits \(summary.waits)")
        lines.append("  minotaur active \(summary.minotaurActiveTurns)/\(turns) (\(percent(summary.minotaurActiveTurns, turns))), blocked steps \(summary.minotaurBlockedSteps), spike blocks \(summary.minotaurSpikeBlocks), plate steps \(summary.minotaurPlateSteps), gaze turns \(summary.gazeTurns)")
        lines.append("  reachable \(summary.reachableStates) states, \(summary.doomedStates) doomed (\(percent(summary.doomedStates, max(summary.reachableStates, 1))))")
        let unused = [("spikes", summary.unusedSpikes), ("plates", summary.unusedPlates), ("medusas", summary.unusedMedusas), ("mechanisms", summary.unusedMechanisms)].filter { $0.1 > 0 }
        if !unused.isEmpty {
            lines.append("  unused by the route: " + unused.map { "\($0.0) \($0.1)" }.joined(separator: ", "))
        }
        if let route {
            lines.append("  route: \(route)")
        }
        if !minotaurStarts.isEmpty {
            lines.append("  best Minotaur starts: " + minotaurStarts.map { "\($0.tile) \($0.turns)t/\($0.interest)" }.joined(separator: ", ") + (isMinotaurStartPinned ? "" : " (start not pinned)"))
        }
        if let generation {
            lines.append("  generated: seed \(generation.seed), \(generation.generations) generations, fitness \(generation.fitness)")
        }
        lines.append("  solved \(states) states in \(solveMilliseconds) ms")
        return lines.joined(separator: "\n")
    }

    private func percent(_ part: Int, _ whole: Int) -> String {
        "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
    }
}

extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (self * scale).rounded() / scale
    }
}
