//
//  Playback.swift
//  Copyright © 2026 Theseus.
//

import GameRules
import LevelModel
import LevelSolver

/// `play`: replays moves through the rules engine, one line per turn.
enum Playback {
    static func actions(_ moves: String) throws(ToolError) -> [Action] {
        var actions: [Action] = []
        for character in moves.localizedLowercase {
            switch character {
            case "n", "u": actions.append(.north)
            case "e", "r": actions.append(.east)
            case "s", "d": actions.append(.south)
            case "w", "l": actions.append(.west)
            case ".", "z": actions.append(.wait)
            case " ", ",", "-": continue
            default: throw .usage("“\(character)” isn't a move; use n e s w, and . to wait")
            }
        }
        return actions
    }

    static func transcript(_ level: Level, moves: String) throws(ToolError) -> [String] {
        guard level.isValid else {
            throw .failure("The level isn't valid: " + level.issues.map(\.description).joined(separator: "; "))
        }

        let actions = try actions(moves)
        let compiled = CompiledLevel(level)
        var state = compiled.initialState
        func tile(_ index: UInt8) -> String {
            compiled.tile(at: Int(index)).short
        }

        var lines = ["start: Theseus \(tile(state.theseus)), Minotaur \(tile(state.minotaur))"]
        var turn = 0
        var ended = false
        for (index, action) in actions.enumerated() {
            let move = Report.letter(action)
            switch compiled.step(state, action) {
            case .blocked:
                lines.append("   \(move)  blocked: no turn passes")

            case .noOp:
                lines.append("   \(move)  nothing would change: no turn passes")

            case .gameOver:
                lines.append("   \(move)  the game is already over")
                ended = true

            case let .turn(next, record):
                turn += 1
                var line = "\(pad(turn)) \(move)  T " + record.theseusTiles.map(tile).joined(separator: ">")
                line += "  M " + record.minotaurTiles.map(tile).joined(separator: ">")
                if !record.events.isEmpty {
                    line += "  [" + record.events.map { "\($0)" }.joined(separator: "; ") + "]"
                }
                if record.status != .ongoing {
                    line += "  => \(record.status)"
                }
                lines.append(line)
                state = next
                if record.status != .ongoing {
                    ended = true
                }
            }
            if ended {
                if index + 1 < actions.count {
                    lines.append("(\(actions.count - index - 1) more move\(actions.count - index - 1 == 1 ? "" : "s") ignored)")
                }
                break
            }
        }
        if !ended {
            let table = LevelSolver.solve(compiled)
            if let turns = table.turnsToExit(from: state) {
                let hint = table.bestAction(from: state).map { String(Report.letter($0)) } ?? "?"
                lines.append("ongoing after \(turn) turns: still winnable, \(turns) turns to the exit (best next: \(hint))")
            } else {
                lines.append("ongoing after \(turn) turns: NOT winnable from here")
            }
        }
        return lines
    }

    private static func pad(_ number: Int) -> String {
        number < 10 ? "  \(number)" : number < 100 ? " \(number)" : "\(number)"
    }
}
