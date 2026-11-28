//
//  LevelToolTests.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import LevelModel
import LevelTool
import Testing

/// Drives the tool exactly as the command line does, in a scratch folder.
@Suite(.timeLimit(.minutes(1)))
struct LevelToolTests {
    let root: URL

    init() throws {
        self.root = FileManager.default.temporaryDirectory.appendingPathComponent("level-tool-\(ProcessInfo.processInfo.globallyUniqueString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    @discardableResult
    private func run(_ arguments: String...) -> LevelTool.Outcome {
        LevelTool.run(arguments, currentDirectory: root, environment: ["THESEUS_LEVELS": root.path])
    }

    private func level(_ path: String) throws -> Level {
        try LevelCoding.decode(Data(contentsOf: root.appendingPathComponent(path)))
    }

    @Test func helpAndUnknownCommands() {
        #expect(run("help").output.contains("generate BASE"))
        #expect(run("help", "edit").output.contains("wall x,y,s on|off"))
        let unknown = run("frobnicate")
        #expect(unknown.status == 2)
        #expect(unknown.error.contains("Unknown command"))
    }

    @Test func newCreatesAValidLevelInAFolder() throws {
        let outcome = run("new", "base", "--size", "6x5", "--folder", "forest/act-1", "--minotaur", "3,3")
        #expect(outcome.status == 0, "\(outcome.error)")
        let created = try level("forest/act-1/base.json")
        #expect(created.width == 6 && created.height == 5)
        #expect(created.minotaurStart == Tile(x: 3, y: 3))
        #expect(run("new", "base").status == 1) // the id is taken anywhere in the tree
        #expect(run("list").output.contains("forest/act-1/"))
    }

    @Test func editAppliesOperationsAndRefusesInvalidResults() throws {
        run("new", "base", "--size", "6x6")
        let outcome = run("edit", "base", "wall", "1,1,n", "on", "spike", "2,2", "on", "lock", "3,3,e", "wall", "pin", "on")
        #expect(outcome.status == 0, "\(outcome.error)")
        var edited = try level("base.json")
        #expect(edited.edges.hasWall(at: Tile(x: 1, y: 1), side: .north))
        #expect(edited.features[Tile(x: 2, y: 2)].contains(.spikes))
        #expect(edited.edges.lock(Edge(tile: Tile(x: 3, y: 3), side: .east)) == .wall)
        #expect(edited.isMinotaurStartPinned)

        // A face with no wall behind it is invalid: nothing is saved.
        let invalid = run("edit", "base", "medusa", "4,4,s", "on")
        #expect(invalid.status == 1)
        #expect(invalid.error.contains("INVALID"))
        edited = try level("base.json")
        #expect(edited.features.medusas.isEmpty)

        // Dry runs change nothing.
        #expect(run("edit", "base", "wall", "2,2,e", "on", "--dry-run").status == 0)
        #expect(try !level("base.json").edges.hasWall(at: Tile(x: 2, y: 2), side: .east))

        #expect(run("edit", "base", "wall", "0,0,w", "on").error.contains("border"))
        #expect(run("edit", "base", "teleport", "1,1").status == 2)
    }

    @Test func solveReportsAndSavesTheSummary() throws {
        // The Minotaur is walled into a corner, so Theseus walks out.
        run("new", "open", "--size", "5x5", "--minotaur", "0,4")
        run("edit", "open", "wall", "0,4,e", "on", "wall", "0,4,s", "on")
        let outcome = run("solve", "open", "--json")
        #expect(outcome.status == 0, "\(outcome.error)")
        #expect(outcome.output.contains("\"solvable\" : true"))
        #expect(outcome.output.contains("\"route\""))
        // `edit` stored the summary already; removing it and saving restores it.
        var stored = try level("open.json")
        let summary = try #require(stored.solverSummary)
        stored.solverSummary = nil
        try LevelCoding.encode(stored).write(to: root.appendingPathComponent("open.json"))
        #expect(run("solve", "--all", "--save").output.contains("saved 1"))
        #expect(try level("open.json").solverSummary == summary)
    }

    @Test func playReplaysTurns() {
        run("new", "open", "--size", "5x5", "--minotaur", "3,3")
        let outcome = run("play", "open", "n.")
        #expect(outcome.status == 0, "\(outcome.error)")
        #expect(outcome.output.contains("1 n  T 0,0>0,1"))
        #expect(outcome.output.contains("ongoing after 2 turns"))
        #expect(run("play", "open", "nq").status == 2)
    }

    @Test func showDrawsTheBoard() {
        run("new", "open", "--size", "4x4", "--minotaur", "2,2")
        run("edit", "open", "wall", "0,0,e", "on", "spike", "1,1", "on")
        let output = run("show", "open", "--key").output
        #expect(output.contains("  0  T|"))
        #expect(output.contains("S"))
        #expect(output.contains("key:"))
    }

    @Test func generateSavesDistinctSolvedLevels() throws {
        run("new", "base", "--size", "6x6", "--minotaur", "3,3")
        let outcome = run(
            "generate", "base", "--set", "generations=8", "--set", "populationSize=12", "--set", "minTurns=2",
            "--runs", "2", "--keep", "3", "--seed", "5", "--save-to", "drafts", "--prefix", "trial",
        )
        #expect(outcome.status == 0, "\(outcome.error)")
        #expect(outcome.output.contains("run 2/2 seed 6"))
        let saved = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("drafts").path).filter { $0.hasSuffix(".json") }.sorted()
        #expect(!saved.isEmpty && saved.count <= 3)
        #expect(saved.first == "trial-01.json")
        let first = try level("drafts/trial-01.json")
        #expect(first.solverSummary != nil)
        #expect(first.generation != nil)
    }

    @Test func configurationOverridesAreChecked() {
        let merged = run("config", "--set", "featureLimits.spikes.max=3", "--set", "generations=12")
        #expect(merged.status == 0)
        #expect(merged.output.contains("\"generations\" : 12"))
        #expect(run("config", "--set", "featureLimits.spiky.max=3").status == 2)
        #expect(run("config", "--set", "generations").status == 2)
    }

    @Test func moveCarriesTheVoxelBoard() throws {
        run("new", "base", "--size", "5x5")
        try Data("board".utf8).write(to: root.appendingPathComponent("base.voxels"))
        #expect(run("move", "base", "caves").status == 0)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("caves/base.json").path))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("caves/base.voxels").path))
        #expect(run("move", "base", ".").status == 0)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("base.json").path))
    }
}
