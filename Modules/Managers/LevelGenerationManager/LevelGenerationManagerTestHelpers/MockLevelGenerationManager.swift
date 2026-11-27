//
//  MockLevelGenerationManager.swift
//  Copyright © 2026 Theseus.
//

import LevelGenerationManager
import SwiftAsyncEx

/// Records requests; tests drive `mutableState` directly.
@MainActor
public final class MockLevelGenerationManager: LevelGenerationManager {
    public let mutableState = MutableProperty<GenerationState>(.idle)
    public private(set) var requests: [GenerationRequest] = []
    public private(set) var cancelCount = 0

    public private(set) lazy var state = Property(mirroring: mutableState)
    public private(set) lazy var generate: SerialTask<GenerationRequest, Void> = .weak(self) { owner, request in
        owner.requests.append(request)
    }

    public init() {}

    public func cancel() {
        cancelCount += 1
    }

    public func clear() {
        mutableState.value = .idle
    }
}
