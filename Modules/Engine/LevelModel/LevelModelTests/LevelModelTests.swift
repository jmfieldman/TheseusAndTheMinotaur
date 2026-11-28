//
//  LevelModelTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import LevelModelTestHelpers
import Testing

struct EdgeGridTests {
    @Test func edgesNormalizeToNorthOrEast() {
        let south = Edge(tile: Tile(x: 2, y: 3), side: .south)
        #expect(south.tile == Tile(x: 2, y: 2))
        #expect(south.side == .north)
        let west = Edge(tile: Tile(x: 2, y: 3), side: .west)
        #expect(west.tile == Tile(x: 1, y: 3))
        #expect(west.side == .east)
        #expect(Edge(tile: Tile(x: 1, y: 3), side: .east) == west)
    }

    @Test func wallsAreVisibleFromBothSides() {
        var grid = EdgeGrid(width: 4, height: 4)
        grid.setWall(Edge(tile: Tile(x: 1, y: 1), side: .east), true)
        #expect(grid.hasWall(at: Tile(x: 1, y: 1), side: .east))
        #expect(grid.hasWall(at: Tile(x: 2, y: 1), side: .west))
        #expect(!grid.hasWall(at: Tile(x: 1, y: 1), side: .north))
        grid.setWall(Edge(tile: Tile(x: 2, y: 1), side: .west), false)
        #expect(!grid.hasWall(at: Tile(x: 1, y: 1), side: .east))
    }

    @Test func boundaryIsAlwaysWalledAndCantBeChanged() {
        var grid = EdgeGrid(width: 4, height: 4)
        #expect(grid.hasWall(at: Tile(x: 0, y: 0), side: .west))
        #expect(grid.hasWall(at: Tile(x: 0, y: 0), side: .south))
        #expect(grid.hasWall(at: Tile(x: 3, y: 3), side: .north))
        #expect(grid.hasWall(at: Tile(x: 3, y: 3), side: .east))
        grid.setWall(Edge(tile: Tile(x: 3, y: 3), side: .east), false)
        #expect(grid.hasWall(at: Tile(x: 3, y: 3), side: .east))
        #expect(grid.lock(Edge(tile: Tile(x: 3, y: 3), side: .north)) == .wall)
        #expect(grid.wallCount == 0)
    }

    @Test func interiorEdgeCount() {
        let grid = EdgeGrid(width: 16, height: 16)
        #expect(grid.interiorEdges.count == 2 * 16 * 15)
        #expect(Set(grid.interiorEdges).count == grid.interiorEdges.count)
        #expect(EdgeGrid(width: 5, height: 3).interiorEdges.count == 4 * 3 + 5 * 2)
    }

    @Test func locksForceTheWallState() {
        var grid = EdgeGrid(width: 4, height: 4)
        let edge = Edge(tile: Tile(x: 0, y: 0), side: .north)
        grid.setLock(edge, .wall)
        #expect(grid.hasWall(edge))
        #expect(grid.lock(edge) == .wall)
        grid.setLock(edge, .open)
        #expect(!grid.hasWall(edge))
        #expect(grid.lock(edge) == .open)
        grid.setLock(edge, .soft)
        #expect(!grid.hasWall(edge))
        #expect(grid.lock(edge) == .soft)
        // Locks on the two edges of a tile are independent.
        let east = Edge(tile: Tile(x: 0, y: 0), side: .east)
        grid.setLock(east, .wall)
        #expect(grid.lock(edge) == .soft)
        #expect(grid.lock(east) == .wall)
    }

    @Test func resizeKeepsEdgesThatFit() {
        var grid = EdgeGrid(width: 6, height: 6)
        grid.setWall(Edge(tile: Tile(x: 1, y: 1), side: .east), true)
        grid.setLock(Edge(tile: Tile(x: 4, y: 4), side: .north), .wall)
        let smaller = grid.resized(width: 4, height: 4)
        #expect(smaller.hasWall(at: Tile(x: 1, y: 1), side: .east))
        #expect(smaller.wallCount == 1)
        let larger = grid.resized(width: 8, height: 8)
        #expect(larger.lock(Edge(tile: Tile(x: 4, y: 4), side: .north)) == .wall)
        #expect(larger.wallCount == 2)
    }
}

struct LevelTests {
    private func sample() -> Level {
        var level = Level.ascii([
            "+-+-+-+-+",
            "|T  |   |",
            "+ +-+ + +",
            "|     |M|",
            "+-+ + + +",
            "|       |",
            "+ + + + +",
            "|      E|",
            "+-+-+-+-+",
        ])
        level.name = "Sample"
        level.edges.setLock(Edge(tile: Tile(x: 0, y: 0), side: .north), .open)
        level.edges.setLock(Edge(tile: Tile(x: 2, y: 2), side: .east), .wall)
        level.solverSummary = SolverSummary(turnsToExit: 7, interest: 12, minotaurActiveTurns: 5, minotaurBlockedSteps: 2, waits: 1)
        return level
    }

    @Test func jsonRoundTrip() throws {
        let level = sample()
        let data = try LevelCoding.encode(level)
        let decoded = try LevelCoding.decode(data)
        #expect(decoded == level)
        #expect(try LevelCoding.encode(decoded) == data)
    }

    @Test func jsonUsesReadableEdgeLists() throws {
        let json = try #require(String(data: LevelCoding.encode(sample()), encoding: .utf8))
        #expect(json.contains("\"side\" : \"east\""))
        #expect(json.contains("\"lock\" : \"open\""))
        #expect(json.contains("\"lock\" : \"wall\""))
        #expect(json.contains("\"walls\""))
    }

    @Test func asciiRoundTrip() {
        let level = sample()
        #expect(Level.ascii(level.asciiArt).edges == level.edges.withoutLocks)
        #expect(level.entrance == Door(tile: Tile(x: 0, y: 3), side: .north))
        #expect(level.exit == Door(tile: Tile(x: 3, y: 0), side: .east))
        #expect(level.minotaurStart == Tile(x: 3, y: 2))
    }

    @Test func summaryMoveCountIncludesTheStepOut() {
        #expect(SolverSummary(turnsToExit: 9, interest: 0, minotaurActiveTurns: 0, minotaurBlockedSteps: 0, waits: 0).moveCount == 10)
    }

    @Test func validLevelHasNoIssues() {
        #expect(sample().issues.isEmpty)
    }

    @Test func sizeLimits() {
        var level = sample()
        level.edges = EdgeGrid(width: 3, height: 4)
        #expect(level.issues.contains(.sizeOutOfRange(width: 3, height: 4)))
        level.edges = EdgeGrid(width: 17, height: 4)
        #expect(level.issues.contains(.sizeOutOfRange(width: 17, height: 4)))
    }

    @Test func doorsMustFaceTheBoundary() {
        var level = sample()
        level.entrance = Door(tile: Tile(x: 0, y: 3), side: .east)
        #expect(level.issues.contains(.entranceNotOnBoundary))
        level.entrance = Door(tile: Tile(x: 1, y: 1), side: .north)
        #expect(level.issues.contains(.entranceNotOnBoundary))
        level.entrance = Door(tile: Tile(x: 0, y: 9), side: .west)
        #expect(level.issues.contains(.entranceOutOfBounds))
        level = sample()
        level.exit = Door(tile: Tile(x: 3, y: 0), side: .north)
        #expect(level.issues.contains(.exitNotOnBoundary))
        // Bottom and same-side doors are allowed.
        level.exit = Door(tile: Tile(x: 3, y: 0), side: .south)
        level.entrance = Door(tile: Tile(x: 0, y: 0), side: .south)
        level.minotaurStart = Tile(x: 2, y: 2)
        #expect(level.issues.isEmpty)
    }

    @Test func doorsAndMinotaurMustBeDistinct() {
        var level = sample()
        level.exit = Door(tile: level.entrance.tile, side: .west)
        #expect(level.issues.contains(.entranceIsExit))
        level = sample()
        level.minotaurStart = level.entrance.tile
        #expect(level.issues.contains(.minotaurOnEntrance))
        level.minotaurStart = level.exit.tile
        #expect(level.issues.contains(.minotaurOnExit))
        level.minotaurStart = Tile(x: -1, y: 0)
        #expect(level.issues.contains(.minotaurOutOfBounds))
    }

    @Test func boundarySidesOfCorners() {
        let level = sample()
        #expect(Set(level.boundarySides(of: Tile(x: 0, y: 0))) == [.south, .west])
        #expect(Set(level.boundarySides(of: Tile(x: 3, y: 3))) == [.north, .east])
        #expect(level.boundarySides(of: Tile(x: 1, y: 1)).isEmpty)
    }

    @Test func randomFixturesAreValidAndDeterministic() {
        for seed in UInt64(0) ..< 50 {
            let level = Level.random(width: 6, height: 5, density: 0.3, seed: seed)
            #expect(level.isValid)
            #expect(level == Level.random(width: 6, height: 5, density: 0.3, seed: seed))
        }
    }
}

private extension EdgeGrid {
    var withoutLocks: EdgeGrid {
        var copy = EdgeGrid(width: width, height: height)
        for edge in walls {
            copy.setWall(edge, true)
        }
        return copy
    }
}

struct LevelDirectoryTests {
    @Test func scansSubfoldersInOrder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("level-directory-\(ProcessInfo.processInfo.globallyUniqueString)", isDirectory: true)
        let manager = FileManager.default
        for folder in ["forest", "caves/deep", "empty", ".hidden"] {
            try manager.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        for path in ["b.json", "a.json", "forest/c.json", "caves/deep/d.json", ".hidden/e.json", "notes.txt"] {
            try Data("{}".utf8).write(to: root.appendingPathComponent(path))
        }
        let listing = LevelDirectory(root: root).scan()
        #expect(listing.files.map(\.name) == ["a", "b", "d", "c"])
        #expect(listing.files.map(\.folder) == ["", "", "caves/deep", "forest"])
        #expect(listing.folders == ["caves", "caves/deep", "empty", "forest"])
        #expect(LevelDirectory(root: root).levelURL(id: "x", folder: "caves/deep").path.hasSuffix("caves/deep/x.json"))
    }
}
