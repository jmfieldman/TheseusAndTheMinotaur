//
//  HardwareInputMonitor.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameController
import LevelModel

/// Maps hardware keyboards and game controllers to ``GameAction``s.
///
/// Only fresh presses count; holding a key or direction doesn't repeat
/// (`docs/game/turn-resolution.md#Input buffering`). The keyboard is what
/// makes the iPhone Simulator playable from the Mac; controllers are the
/// path to tvOS, where the Siri Remote appears as a micro gamepad.
///
/// | Input | Keyboard | Gamepad |
/// |---|---|---|
/// | Move | arrows, WASD | D-pad, left stick |
/// | Wait | space | A |
/// | Undo | Z, U | B |
/// | Reset | R | Y |
@MainActor
public final class HardwareInputMonitor {
    private var handler: ((GameAction) -> Void)?
    private var observers: [NSObjectProtocol] = []
    /// The direction each controller's pad is held in, so a held pad doesn't repeat.
    private var heldDirections: [ObjectIdentifier: Direction] = [:]

    public init() {}

    /// Starts delivering actions to `handler` (on the main actor).
    public func start(_ handler: @escaping (GameAction) -> Void) {
        stop()
        self.handler = handler
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.attachKeyboard() }
            },
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.attachControllers() }
            },
        ]
        attachKeyboard()
        attachControllers()
    }

    public func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        handler = nil
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = nil
    }

    private func emit(_ action: GameAction) {
        handler?(action)
    }

    // MARK: Keyboard

    private func attachKeyboard() {
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
            guard pressed, let action = Self.action(for: keyCode) else {
                return
            }

            MainActor.assumeIsolated { self?.emit(action) }
        }
    }

    /// The action bound to a key, if any.
    public nonisolated static func action(for keyCode: GCKeyCode) -> GameAction? {
        switch keyCode {
        case .upArrow, .keyW: .move(.north)
        case .downArrow, .keyS: .move(.south)
        case .leftArrow, .keyA: .move(.west)
        case .rightArrow, .keyD: .move(.east)
        case .spacebar: .wait
        case .keyZ, .keyU: .undo
        case .keyR: .reset
        default: nil
        }
    }

    // MARK: Controllers

    private func attachControllers() {
        GCController.controllers().forEach(attach)
    }

    private func attach(_ controller: GCController) {
        let id = ObjectIdentifier(controller)
        if let pad = controller.extendedGamepad {
            pad.dpad.valueChangedHandler = { [weak self] _, x, y in
                MainActor.assumeIsolated { self?.padMoved(id, x: x, y: y) }
            }
            pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
                MainActor.assumeIsolated { self?.padMoved(id, x: x, y: y) }
            }
            pad.buttonA.pressedChangedHandler = pressHandler(.wait)
            pad.buttonB.pressedChangedHandler = pressHandler(.undo)
            pad.buttonY.pressedChangedHandler = pressHandler(.reset)
        } else if let pad = controller.microGamepad {
            // The Siri Remote: swipes on the clickpad move, the click waits.
            pad.reportsAbsoluteDpadValues = false
            pad.allowsRotation = false
            pad.dpad.valueChangedHandler = { [weak self] _, x, y in
                MainActor.assumeIsolated { self?.padMoved(id, x: x, y: y) }
            }
            pad.buttonA.pressedChangedHandler = pressHandler(.wait)
        }
    }

    private func pressHandler(_ action: GameAction) -> GCControllerButtonValueChangedHandler {
        { [weak self] _, _, pressed in
            guard pressed else {
                return
            }

            MainActor.assumeIsolated { self?.emit(action) }
        }
    }

    private func padMoved(_ id: ObjectIdentifier, x: Float, y: Float) {
        let direction = Self.direction(x: x, y: y)
        defer { heldDirections[id] = direction }
        if let direction, heldDirections[id] != direction {
            emit(.move(direction))
        }
    }

    /// A pad or stick position as a direction: past `threshold` on the
    /// dominant axis, else `nil` (recentered).
    public nonisolated static func direction(x: Float, y: Float, threshold: Float = 0.5) -> Direction? {
        guard max(abs(x), abs(y)) >= threshold else {
            return nil
        }

        if abs(x) > abs(y) {
            return x > 0 ? .east : .west
        }
        return y > 0 ? .north : .south
    }
}
