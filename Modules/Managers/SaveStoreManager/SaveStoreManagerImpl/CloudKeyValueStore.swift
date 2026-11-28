//
//  CloudKeyValueStore.swift
//  Copyright © 2026 Theseus.
//

import Foundation

/// The part of iCloud key-value storage the save store uses, so tests can
/// stand in for it.
public protocol CloudKeyValueStore: AnyObject, Sendable {
    func data(forKey key: String) -> Data?
    /// `nil` removes the key.
    func set(_ data: Data?, forKey key: String)
    /// Asks the system to sync soon.
    func synchronize()
    /// The notification posted when another device changed keys, if any.
    var externalChangeNotification: Notification.Name? { get }
}

/// `NSUbiquitousKeyValueStore.default`. Without the iCloud entitlement or an
/// account it still works, locally only.
public final class UbiquitousKeyValueStore: CloudKeyValueStore, @unchecked Sendable {
    private let store = NSUbiquitousKeyValueStore.default

    public init() {}

    public func data(forKey key: String) -> Data? {
        store.data(forKey: key)
    }

    public func set(_ data: Data?, forKey key: String) {
        if let data {
            store.set(data, forKey: key)
        } else {
            store.removeObject(forKey: key)
        }
    }

    public func synchronize() {
        store.synchronize()
    }

    public var externalChangeNotification: Notification.Name? {
        NSUbiquitousKeyValueStore.didChangeExternallyNotification
    }
}

/// An in-memory store: tests, previews, and a stand-in for the other device.
public final class InMemoryKeyValueStore: CloudKeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func data(forKey key: String) -> Data? {
        lock.withLock { values[key] }
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.withLock { values[key] = data }
    }

    public func synchronize() {}

    public var externalChangeNotification: Notification.Name? {
        nil
    }
}
