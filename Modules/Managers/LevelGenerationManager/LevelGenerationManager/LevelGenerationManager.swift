//
//  LevelGenerationManager.swift
//  Copyright © 2026 Theseus.
//

import LevelGenerator
import LevelModel
import SwiftAsyncEx

/// What to generate.
public struct GenerationRequest: Sendable, Equatable {
    public let base: Level
    public let configuration: GeneratorConfiguration

    public init(base: Level, configuration: GeneratorConfiguration) {
        self.base = base
        self.configuration = configuration
    }
}

/// Live progress of a run.
public struct GenerationProgress: Sendable, Equatable {
    public let generation: Int
    public let totalGenerations: Int
    public let evaluations: Int
    public let best: GeneratedLevel?

    public init(generation: Int, totalGenerations: Int, evaluations: Int, best: GeneratedLevel?) {
        self.generation = generation
        self.totalGenerations = totalGenerations
        self.evaluations = evaluations
        self.best = best
    }

    public var fraction: Double {
        totalGenerations == 0 ? 1 : Double(generation) / Double(totalGenerations)
    }
}

/// Where the generator is.
public enum GenerationState: Sendable, Equatable {
    case idle
    case running(GenerationProgress)
    case finished(levels: [GeneratedLevel], evaluations: Int, wasCancelled: Bool)

    public var isRunning: Bool {
        if case .running = self {
            return true
        }
        return false
    }
}

/// Runs the level generator off the main thread and publishes its progress.
@MainActor
public protocol LevelGenerationManager: AnyObject, Sendable {
    var state: Property<GenerationState> { get }
    /// Runs one generation request to completion (or cancellation). A call
    /// made while a run is in flight is dropped.
    var generate: SerialTask<GenerationRequest, Void> { get }
    /// Asks the running generator to stop after its current generation.
    func cancel()
    /// Clears finished results back to `.idle`.
    func clear()
}
