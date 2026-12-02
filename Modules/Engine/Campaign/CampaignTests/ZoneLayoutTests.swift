//
//  ZoneLayoutTests.swift
//  Copyright © 2026 Theseus.
//

@testable import Campaign
import LevelModel
import Testing

private func board(_ id: String, _ width: Int, _ height: Int, entrance: Direction = .west, exit: Direction = .east) -> Level {
    func door(_ side: Direction, _ y: Int) -> Door {
        switch side {
        case .west: Door(tile: Tile(x: 0, y: y), side: .west)
        case .east: Door(tile: Tile(x: width - 1, y: y), side: .east)
        case .north: Door(tile: Tile(x: 0, y: height - 1), side: .north)
        case .south: Door(tile: Tile(x: width - 1, y: 0), side: .south)
        }
    }
    return Level(id: id, width: width, height: height, entrance: door(entrance, 0), exit: door(exit, height - 1), minotaurStart: Tile(x: 1, y: 0))
}

private let mixed: [Level] = (0 ..< 9).map { i in
    let sizes = [(6, 6), (5, 5), (8, 7), (6, 6), (7, 5), (4, 6), (9, 8), (6, 6), (5, 7)]
    let sides: [(Direction, Direction)] = [(.west, .east), (.north, .east), (.west, .north), (.south, .east)]
    return board("l\(i)", sizes[i].0, sizes[i].1, entrance: sides[i % 4].0, exit: sides[i % 4].1)
}

struct ZoneLayoutTests {
    @Test(arguments: [UInt64(1), 2, 3, 99, 12345])
    func levelsStayApartInsideTheClimb(seed: UInt64) {
        let points = ZoneLayout.place(mixed, width: 20, seed: seed)
        #expect(points.count == mixed.count)
        for (level, point) in zip(mixed, points) {
            #expect(point.x >= 0 && Int(point.x) + level.width <= 20)
            #expect(point.y >= 0)
        }
        for i in mixed.indices {
            for j in mixed.indices where j > i {
                let a = (mixed[i], points[i]), b = (mixed[j], points[j])
                let gap = ZoneLayout.boardGap
                let apart = Int(a.1.x) + a.0.width + gap <= Int(b.1.x) || Int(b.1.x) + b.0.width + gap <= Int(a.1.x)
                    || Int(a.1.y) + a.0.height + gap <= Int(b.1.y) || Int(b.1.y) + b.0.height + gap <= Int(a.1.y)
                #expect(apart, "\(i) and \(j) at \(a.1), \(b.1)")
            }
        }
    }

    @Test(arguments: [UInt64(1), 7, 42])
    func eachLevelIsHigherThanTheLast(seed: UInt64) {
        let points = ZoneLayout.place(mixed, width: 20, seed: seed)
        for (a, b) in zip(points, points.dropFirst()) {
            // y counts down: the next level starts higher.
            #expect(b.y < a.y)
        }
    }

    @Test func sameSeedSameLayout() {
        #expect(ZoneLayout.place(mixed, width: 20, seed: 5) == ZoneLayout.place(mixed, width: 20, seed: 5))
        #expect(ZoneLayout.place(mixed, width: 20, seed: 5) != ZoneLayout.place(mixed, width: 20, seed: 6))
    }

    @Test func usesMoreThanTwoColumns() {
        let columns = Set(ZoneLayout.place(mixed, width: 20, seed: 3).map(\.x))
        #expect(columns.count >= 4)
    }

    @Test func aLevelAsWideAsTheClimbStillGetsAPlace() {
        let levels = [board("a", 6, 6), board("b", 20, 6), board("c", 6, 6)]
        let points = ZoneLayout.place(levels, width: 20, seed: 1)
        #expect(points.count == 3)
        #expect(points[1].y < points[0].y && points[2].y < points[1].y)
    }
}
