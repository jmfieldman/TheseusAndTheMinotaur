//
//  ZoneLayout.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel

/// Places a zone's levels up the climb when `zone.json` gives no positions
/// (`docs/design/the-climb.md#Level layout`): along a winding line that
/// swings across the climb at an uneven pace, each level jittered off it,
/// with uneven gaps, and neighbors free to share rows when they sit side by
/// side, so levels don't read as rows of a table.
///
/// Deterministic for its inputs. Pure: tiles in, tiles out.
public enum ZoneLayout {
    /// Clear tiles between two boards.
    public static let boardGap = 3
    /// Tiles a door needs beyond its board: its corridor (≈1.75 tiles on a
    /// map) and the start of its path.
    public static let doorRoom = 3

    /// Positions (north-west corners, y down from the zone's top level) for
    /// `levels` in play order, the first the lowest.
    public static func place(_ levels: [Level], width: Int, seed: UInt64) -> [MapPoint] {
        guard !levels.isEmpty else {
            return []
        }

        var random = SplitMix(seed: seed)
        // The winding line: a sine whose pace and phase are the zone's own.
        let phase = random.unit() * 2 * .pi
        let pace = 0.85 + random.unit() * 0.75
        var placed: [Plot] = []
        for (i, level) in levels.enumerated() {
            let w = level.width, h = level.height
            let swing = max(0, Double(width - w) / 2 - 1.5)
            let wobble = sin(Double(i) * 0.7 + phase * 1.3) * 0.25
            let target = Double(width) / 2 + swing * sin(phase + Double(i) * pace + wobble) + (random.unit() - 0.5) * 3

            // For every column, the lowest row the level fits at.
            var options: [(x: Int, u: Int)] = []
            for x in 0 ... max(0, width - w) {
                var u = lowestStart(after: placed.last, height: h)
                while u < lowestStart(after: placed.last, height: h) + 60 {
                    let candidate = Plot(level: level, x: x, u: u)
                    if candidate.fits(width: width), !placed.contains(where: { $0.collides(with: candidate) }) {
                        options.append((x, u))
                        break
                    }
                    u += 1
                }
            }

            let fallbackU = (placed.map { $0.u + $0.level.height }.max() ?? 0) + boardGap + doorRoom
            guard let lowest = options.map(\.u).min() else {
                // Nothing fits (a level as wide as the climb): stack it.
                placed.append(Plot(level: level, x: max(0, (width - w) / 2), u: fallbackU))
                continue
            }

            var best: (score: Double, footprint: Plot)?
            for option in options {
                for extra in 0 ... 4 {
                    let footprint = Plot(level: level, x: option.x, u: option.u + extra)
                    if extra > 0, placed.contains(where: { $0.collides(with: footprint) }) {
                        continue
                    }

                    let center = Double(option.x) + Double(w) / 2
                    var score = abs(center - target)
                        + Double(footprint.u - lowest) * 0.45
                        + random.unit() * 2
                    if let previous = placed.last {
                        score += Double(manhattan(previous.exitEnd, footprint.entranceEnd)) * 0.06
                        // Not straight above the last one, and not where the
                        // one before it was: no columns.
                        if abs(previous.x - footprint.x) < 3 {
                            score += 5
                        }
                    }
                    if placed.count >= 2, abs(placed[placed.count - 2].x - footprint.x) < 2 {
                        score += 1.5
                    }
                    if best == nil || score < best!.score {
                        best = (score, footprint)
                    }
                }
            }
            placed.append(best!.footprint)
        }

        // Up from the bottom → down from the top level's top row.
        let top = placed.map { $0.u + $0.level.height }.max() ?? 0
        return placed.map { MapPoint(x: Double($0.x), y: Double(top - $0.u - $0.level.height)) }
    }

    /// The lowest row (up from the zone's bottom) a level may start at: above
    /// the previous level's start, with its top above the previous top, so
    /// the climb always reads upward.
    private static func lowestStart(after previous: Plot?, height: Int) -> Int {
        guard let previous else {
            return 0
        }

        let previousTop = previous.u + previous.level.height
        return max(previous.u + 4, previousTop + 3 - height)
    }

    private static func manhattan(_ a: SIMD2<Int>, _ b: SIMD2<Int>) -> Int {
        abs(a.x - b.x) + abs(a.y - b.y)
    }

    /// A placed level: its board and the room each door needs. Rows count up
    /// from the zone's bottom (as level tiles do).
    private struct Plot {
        var level: Level
        var x: Int
        var u: Int

        struct Box {
            var x0, y0, x1, y1: Int

            func grown(_ d: Int) -> Box {
                Box(x0: x0 - d, y0: y0 - d, x1: x1 + d, y1: y1 + d)
            }

            func overlaps(_ other: Box) -> Bool {
                x0 < other.x1 && other.x0 < x1 && y0 < other.y1 && other.y0 < y1
            }
        }

        var board: Box {
            Box(x0: x, y0: u, x1: x + level.width, y1: u + level.height)
        }

        func stub(_ door: Door) -> Box {
            let c = x + door.tile.x, r = u + door.tile.y
            let room = ZoneLayout.doorRoom
            return switch door.side {
            case .north: Box(x0: c, y0: u + level.height, x1: c + 1, y1: u + level.height + room)
            case .south: Box(x0: c, y0: u - room, x1: c + 1, y1: u)
            case .west: Box(x0: x - room, y0: r, x1: x, y1: r + 1)
            case .east: Box(x0: x + level.width, y0: r, x1: x + level.width + room, y1: r + 1)
            }
        }

        var stubs: [Box] {
            [stub(level.entrance), stub(level.exit)]
        }

        /// Where a door's path starts (the far end of its stub).
        func end(_ door: Door) -> SIMD2<Int> {
            let s = stub(door)
            return SIMD2((s.x0 + s.x1) / 2, (s.y0 + s.y1) / 2)
        }

        var entranceEnd: SIMD2<Int> {
            end(level.entrance)
        }

        var exitEnd: SIMD2<Int> {
            end(level.exit)
        }

        func fits(width: Int) -> Bool {
            ([board] + stubs).allSatisfy { $0.x0 >= 0 && $0.x1 <= width && $0.y0 >= 0 }
        }

        func collides(with other: Plot) -> Bool {
            if board.grown(ZoneLayout.boardGap).overlaps(other.board) {
                return true
            }
            return stubs.contains { $0.grown(1).overlaps(other.board) } || other.stubs.contains { $0.grown(1).overlaps(board) }
        }
    }
}

/// A small seeded generator (SplitMix64), the same on every platform.
struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// In 0 ..< 1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
