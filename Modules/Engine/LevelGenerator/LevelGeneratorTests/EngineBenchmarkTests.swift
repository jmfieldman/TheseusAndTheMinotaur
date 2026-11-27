//
//  EngineBenchmarkTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelGenerator
import LevelModel
import LevelModelTestHelpers
import LevelSolver
import Testing

/// Timing benchmarks for the engine. They only run in optimized builds
/// (`make bench`); Debug numbers would be meaningless.
@Suite(.serialized, .enabled(if: !_isDebugAssertConfiguration(), "Benchmarks need an optimized build"))
struct EngineBenchmarkTests {
    private func report(_ message: String) {
        // swiftlint:disable:next print
        print("⏱ \(message)")
    }

    private func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1E-18
    }

    @Test func solverThroughput() {
        let clock = ContinuousClock()
        for size in [6, 8, 12, 16] {
            let levels = (0 ..< 20).map { CompiledLevel(Level.random(width: size, height: size, density: 0.3, seed: UInt64($0))) }
            let workspace = SolverWorkspace()
            let iterations = size >= 12 ? 40 : 400
            let elapsed = clock.measure {
                for iteration in 0 ..< iterations {
                    LevelSolver.solve(levels[iteration % levels.count], into: workspace)
                }
            }
            let perSolve = seconds(elapsed) / Double(iterations)
            report("solve \(size)×\(size) (\(size * size * size * size) states): \(String(format: "%.3f", perSolve * 1000)) ms")
            #expect(perSolve < 0.05, "A 16×16 walls-only solve should take well under 50 ms")
        }
    }

    @Test func spikeSolverThroughput() {
        let clock = ContinuousClock()
        for size in [8, 16] {
            let levels = (0 ..< 20).map { CompiledLevel(Level.random(width: size, height: size, density: 0.3, seed: UInt64($0), spikes: size)) }
            let workspace = SolverWorkspace()
            let iterations = size >= 12 ? 40 : 400
            let elapsed = clock.measure {
                for iteration in 0 ..< iterations {
                    LevelSolver.solve(levels[iteration % levels.count], into: workspace)
                }
            }
            let perSolve = seconds(elapsed) / Double(iterations)
            report("solve \(size)×\(size) with \(size) spikes (\(5 * size * size * size * size) states): \(String(format: "%.3f", perSolve * 1000)) ms")
            #expect(perSolve < 0.25)
        }
    }

    @Test func generatorThroughput() {
        let clock = ContinuousClock()
        let base = Level.random(width: 8, height: 8, density: 0, seed: 5)
        let configuration = GeneratorConfiguration(seed: 3, populationSize: 64, generations: 50)
        var result: GeneratorResult?
        let elapsed = clock.measure {
            result = LevelGenerator.run(base: base, configuration: configuration)
        }
        let evaluations = result?.evaluations ?? 0
        report("generator 8×8: \(evaluations) candidates in \(String(format: "%.2f", seconds(elapsed))) s (\(Int(Double(evaluations) / seconds(elapsed))) / s), best fitness \(result?.levels.first?.fitness ?? -1)")
        #expect(evaluations > 0)
    }
}
