//
//  LevelGenerationManagerImpl.swift
//  Copyright © 2026 Theseus.
//

import Dispatch
import LevelGenerationManager
import LevelGenerator
import Logging
import SwiftAsyncEx
import Synchronization

@MainActor
public final class LevelGenerationManagerImpl: LevelGenerationManager {
    private let mutableState = MutableProperty<GenerationState>(.idle)
    /// Shared with the worker thread, which polls it between generations.
    private let cancelFlag = CancelFlag()

    public private(set) lazy var state = Property(mirroring: mutableState)

    public private(set) lazy var generate: SerialTask<GenerationRequest, Void> = .weak(self) { owner, request in
        await owner.run(request)
    }

    public init() {}

    public func cancel() {
        cancelFlag.set(true)
    }

    public func clear() {
        if !mutableState.value.isRunning {
            mutableState.value = .idle
        }
    }

    private func run(_ request: GenerationRequest) async {
        cancelFlag.set(false)
        let total = request.configuration.generations
        mutableState.value = .running(GenerationProgress(generation: 0, totalGenerations: total, evaluations: 0, best: nil))
        Log(.generator, .info, "Generating from \(request.base.id) with seed \(request.configuration.seed)")
        let flag = cancelFlag
        let report: @Sendable (GenerationProgress) -> Void = { [weak self] update in
            Task { @MainActor in
                self?.publish(update)
            }
        }
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<GeneratorResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = LevelGenerator.run(
                    base: request.base,
                    configuration: request.configuration,
                    progress: { progress in
                        report(GenerationProgress(
                            generation: progress.generation,
                            totalGenerations: progress.totalGenerations,
                            evaluations: progress.evaluations,
                            best: progress.best,
                        ))
                    },
                    isCancelled: { flag.isSet },
                )
                continuation.resume(returning: result)
            }
        }
        mutableState.value = .finished(levels: result.levels, evaluations: result.evaluations, wasCancelled: result.wasCancelled)
        Log(.generator, .info, "Generated \(result.levels.count) levels from \(result.evaluations) candidates")
    }

    private func publish(_ progress: GenerationProgress) {
        // Late progress updates must not overwrite a finished run.
        if mutableState.value.isRunning {
            mutableState.value = .running(progress)
        }
    }
}

/// A thread-safe boolean the worker thread can poll.
private final class CancelFlag: Sendable {
    private let value = Mutex(false)

    var isSet: Bool {
        value.withLock { $0 }
    }

    func set(_ newValue: Bool) {
        value.withLock { $0 = newValue }
    }
}
