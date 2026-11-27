//
//  Log.swift
//  Copyright © 2026 Theseus.
//

import os

/// One case per subsystem.
public enum LogContext: String, Sendable, CaseIterable {
    case system
    case library
    case generator
    case editor
    case game
}

public enum LogLevel: Sendable {
    case debug
    case info
    case error
}

private let loggers: [LogContext: Logger] = Dictionary(uniqueKeysWithValues: LogContext.allCases.map {
    ($0, Logger(subsystem: "org.fieldman.theseus", category: $0.rawValue))
})

/// The only logging call. `print` and `NSLog` are lint errors.
public func Log(_ context: LogContext, _ level: LogLevel, _ message: @autoclosure () -> String) {
    guard let logger = loggers[context] else {
        return
    }

    let text = message()
    switch level {
    case .debug: logger.debug("\(text, privacy: .public)")
    case .info: logger.info("\(text, privacy: .public)")
    case .error: logger.error("\(text, privacy: .public)")
    }
}
