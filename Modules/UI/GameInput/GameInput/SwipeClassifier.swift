//
//  SwipeClassifier.swift
//  Copyright © 2026 Theseus.
//

import CoreGraphics
import LevelModel

/// Turns a drag on the board into a move. Screen y grows downward and the
/// board's north is up the screen, so an upward swipe is `.north`.
public enum SwipeClassifier {
    /// The direction of a swipe with `translation`, or `nil` if it's shorter
    /// than `minimumDistance` or too diagonal to call (the dominant axis must
    /// be at least `dominance` times the other).
    public static func direction(of translation: CGSize, minimumDistance: CGFloat = 24, dominance: CGFloat = 1.4) -> Direction? {
        let dx = translation.width
        let dy = translation.height
        let ax = abs(dx)
        let ay = abs(dy)
        guard max(ax, ay) >= minimumDistance else {
            return nil
        }

        if ax >= ay * dominance {
            return dx > 0 ? .east : .west
        }
        if ay >= ax * dominance {
            return dy > 0 ? .south : .north
        }
        return nil
    }
}
