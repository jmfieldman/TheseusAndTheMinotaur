//
//  LevelGenerationManagerImplTests.swift
//  Copyright © 2026 Theseus.
//

import LevelGenerationManager
import LevelGenerationManagerImpl
import LevelGenerator
import LevelModel
import LevelModelTestHelpers
import Testing

/// A hang (deadlock or infinite loop) fails after a minute instead of stalling the run.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct LevelGenerationManagerImplTests {
    private func request(generations: Int = 8) -> GenerationRequest {
        GenerationRequest(
            base: Level.random(width: 6, height: 6, density: 0, seed: 21),
            configuration: GeneratorConfiguration(seed: 5, populationSize: 12, generations: generations, minTurns: 3, minMinotaurActiveRatio: 0.3),
        )
    }

    @Test func runsToCompletion() async throws {
        let manager = LevelGenerationManagerImpl()
        #expect(manager.state.value == .idle)
        try await manager.generate.run(request())
        guard case let .finished(levels, evaluations, wasCancelled) = manager.state.value else {
            Issue.record("Expected finished, got \(manager.state.value)")
            return
        }

        #expect(!levels.isEmpty)
        #expect(evaluations > 0)
        #expect(!wasCancelled)
        manager.clear()
        #expect(manager.state.value == .idle)
    }

    @Test func matchesTheEngineDirectly() async throws {
        let manager = LevelGenerationManagerImpl()
        let request = request()
        try await manager.generate.run(request)
        let direct = LevelGenerator.run(base: request.base, configuration: request.configuration)
        guard case let .finished(levels, _, _) = manager.state.value else {
            Issue.record("Expected finished")
            return
        }

        #expect(levels == direct.levels)
    }

    @Test func cancelStopsTheRun() async throws {
        let manager = LevelGenerationManagerImpl()
        manager.generate.fire(request(generations: 100_000))
        // Wait for the run to start, then cancel it.
        for _ in 0 ..< 200 where !manager.state.value.isRunning {
            try await Task.sleep(for: .milliseconds(5))
        }
        manager.cancel()
        for _ in 0 ..< 400 where manager.state.value.isRunning {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case let .finished(_, _, wasCancelled) = manager.state.value else {
            Issue.record("Expected finished after cancel, got \(manager.state.value)")
            return
        }

        #expect(wasCancelled)
    }
}
