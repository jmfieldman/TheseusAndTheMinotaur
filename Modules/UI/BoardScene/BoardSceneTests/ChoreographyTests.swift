//
//  ChoreographyTests.swift
//  Copyright © 2026 Theseus.
//

import BoardScene
import GameRules
import LevelModel
import LevelModelTestHelpers
import simd
import Testing

/// An open board: Theseus enters at (0, 0) through the west door, exits at
/// (4, 0) through the east door, the Minotaur starts at (4, 2), and a spike
/// trap sits at (1, 0).
private let stage = BoardStage(level: Level.ascii([
    "+-+-+-+-+-+",
    "|        M|",
    "+ + + + + +",
    "|         |",
    "+ + + + + +",
    "|T S     E|",
    "+-+-+-+-+-+",
], entranceSide: .west, exitSide: .east))

private func index(_ x: Int, _ y: Int) -> Int {
    stage.compiled.tileIndex(Tile(x: x, y: y))
}

private func turn(_ state: GameState, _ action: Action, in stage: BoardStage = stage) throws -> (GameState, TurnRecord) {
    guard case let .turn(next, record) = stage.compiled.step(state, action) else {
        throw ChoreographyTestError.notATurn
    }

    return (next, record)
}

private enum ChoreographyTestError: Error {
    case notATurn
}

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 0.0005) -> Bool {
    simd_length(a - b) < tolerance
}

struct BoardGeometryTests {
    @Test func gridSpaceIsTheSDLOne() {
        let geometry = BoardGeometry(width: 4, height: 3)
        #expect(geometry.center(x: 0, y: 0) == SIMD3(0.5, 0, 0.5))
        #expect(geometry.center(x: 3, y: 2) == SIMD3(3.5, 0, 2.5))
        #expect(BoardGeometry.offset(.north) == SIMD3(0, 0, 1))
        #expect(BoardGeometry.offset(.east) == SIMD3(1, 0, 0))
        #expect(geometry.outside(Door(tile: Tile(x: 0, y: 0), side: .west)) == SIMD3(-0.5, 0, 0.5))
    }

    @Test func worldSpaceMirrorsNorthAwayFromTheCamera() {
        #expect(BoardGeometry.world(SIMD3(1, 2, 3)) == SIMD3(1, 2, -3))
        // A rotation that tips +y toward +z (north) tips it toward −z in world space.
        let tip = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let world = BoardGeometry.world(tip).act(SIMD3(0, 1, 0))
        #expect(close(world, SIMD3(0, 0, -1)))
    }
}

struct DeformTests {
    @Test func identityLeavesPointsAlone() {
        let p = SIMD3<Float>(0.2, 0.3, -0.1)
        #expect(close(Deform.identity.apply(p, height: 0.45), p))
    }

    @Test func squashKeepsVolumeAndFlareWidensTheBase() {
        let deform = Deform(squash: 0.9, flare: 0.12)
        let top = deform.apply(SIMD3(0.2, 0.45, 0), height: 0.45)
        let bottom = deform.apply(SIMD3(0.2, 0, 0), height: 0.45)
        let across: Float = 0.2 / Float(0.9).squareRoot()
        #expect(abs(top.y - 0.405) < 0.0001)
        #expect(abs(top.x - across) < 0.0001)
        #expect(abs(bottom.x - across * 1.12) < 0.0001)
    }

    @Test func leanShearsTheTopByAnOffset() {
        let deform = Deform(lean: SIMD2(0.06, 0))
        #expect(close(deform.apply(SIMD3(0, 0.45, 0), height: 0.45), SIMD3(0.06, 0.45, 0)))
        #expect(close(deform.apply(SIMD3(0, 0, 0), height: 0.45), .zero))
    }

    @Test func wobblesSettle() {
        #expect(abs(Deform.theseusWobble(0).squash - 1) < 0.0001)
        #expect(abs(Deform.theseusWobble(1).squash - 1) < 0.0001)
        #expect(Deform.minotaurWobble(0.08).squash != 1)
    }
}

struct ChoreographyTests {
    @Test func introEndsAtTheInitialState() {
        let intro = Choreographer.intro(in: stage)
        let start = intro.pose(at: 0)
        let end = intro.pose(at: intro.duration)
        #expect(start.theseusTile == -1)
        #expect(start.minotaur.translation.y > 1)
        #expect(end.theseus.translation == stage.position(index(0, 0)))
        #expect(end.minotaur.translation == stage.position(index(4, 2)))
        #expect(intro.events.contains {
            if case .minotaurLanded(_, true, true) = $0.kind {
                true
            } else {
                false
            }
        })
    }

    @Test func theHopFollowsTheSDLCurves() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let dance = Choreographer.turn(record, facing: 0, in: stage)
        // Peak 0.09 tiles at the middle; ease-out-cubic travel.
        let middle = dance.pose(at: Choreographer.hopDuration / 2)
        #expect(abs(middle.theseus.translation.y - 0.09) < 0.0001)
        #expect(abs(middle.theseus.translation.z - (0.5 + Ease.outCubic(0.5))) < 0.0001)
        // Squat before takeoff, stretch in the air, flare on landing.
        #expect(dance.pose(at: 0.012).theseus.deform.squash < 1)
        #expect(dance.pose(at: 0.06).theseus.deform.squash > 0.92)
        #expect(dance.pose(at: 0.14).theseus.deform.flare > 0)
        // Leans forward (north) on takeoff.
        #expect(dance.pose(at: 0.05).theseus.deform.lean.y > 0)
    }

    @Test func phasesRunInOrder() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let dance = Choreographer.turn(record, facing: 0, in: stage)
        #expect(dance.minotaurStepCount == Int(record.minotaurSteps))
        // Theseus hop 0.15, environment pause 0.10, two steps of 0.15.
        #expect(abs(dance.duration - 0.55) < 0.0001)
        #expect(dance.pose(at: 0.2).minotaur.translation == stage.position(index(4, 2)))
        let end = dance.pose(at: dance.duration)
        #expect(end.theseusTile == Int(record.theseusTo))
        #expect(end.minotaurTile == Int(record.minotaurAfterStep2))
        #expect(close(end.minotaur.translation, stage.position(Int(record.minotaurAfterStep2))))
    }

    @Test func theMinotaurRollsOverHisLeadingEdge() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let dance = Choreographer.turn(record, facing: 0, in: stage)
        let stepStart = 0.25
        // Mid-roll he is tipped and lifted, horns tucked; his top tips west.
        let mid = dance.pose(at: stepStart + 0.075)
        #expect(mid.hornScale == 0)
        let tipped = mid.minotaur.rotation.act(SIMD3(0, 1, 0))
        #expect(tipped.x < -0.3)
        #expect(mid.minotaur.shadowScale < 0.85)
        // Each step lands with dust and a shake.
        let landings = dance.events.filter {
            if case .minotaurLanded = $0.kind {
                true
            } else {
                false
            }
        }
        #expect(landings.count == 2)
        #expect(dance.pose(at: dance.duration).hornScale == 1)
    }

    @Test func spikesChangeInTheEnvironmentPhase() throws {
        let (onSpike, _) = try turn(stage.compiled.initialState, .east)
        let (_, record) = try turn(onSpike, .west)
        #expect(record.spikeAfter == Int16(index(1, 0)))
        let dance = Choreographer.turn(record, facing: 0, in: stage)
        #expect(dance.pose(at: 0.1).spikeHeights[index(1, 0)] == nil)
        #expect(dance.pose(at: 0.15 + 0.25).spikeHeights[index(1, 0)] == 1)
    }

    @Test func undoPlaysPhasesBackwardAtDoubleSpeed() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let forward = Choreographer.turn(record, facing: 0, in: stage)
        let undo = Choreographer.undo(record, facingBefore: 0, in: stage)
        #expect(undo.isReversed)
        #expect(abs(undo.duration - forward.duration / 2) < 0.0001)
        #expect(close(undo.pose(at: 0).theseus.translation, forward.pose(at: forward.duration).theseus.translation))
        #expect(close(undo.pose(at: 0).minotaur.translation, forward.pose(at: forward.duration).minotaur.translation))
        let end = undo.pose(at: undo.duration)
        #expect(close(end.theseus.translation, forward.pose(at: 0).theseus.translation))
        #expect(close(end.minotaur.translation, forward.pose(at: 0).minotaur.translation))
        // The Minotaur moves before Theseus when undoing.
        #expect(undo.pose(at: 0.1).theseus.translation == undo.pose(at: 0).theseus.translation)
    }

    @Test func aCaptureEndsInAVoxelBurst() throws {
        var state = stage.compiled.initialState
        var record: TurnRecord?
        for _ in 0 ..< 4 where stage.compiled.status(of: state) == .ongoing {
            (state, record) = try turn(state, .east)
        }
        let last = try #require(record)
        #expect(last.status == .captured)
        let dance = Choreographer.turn(last, facing: 0, in: stage)
        #expect(dance.fate == .captured)
        let end = dance.pose(at: dance.duration)
        #expect(end.death?.kind == .squish)
        #expect(end.theseus.isVisible == false)
        #expect(dance.pose(at: 0).death == nil)

        // Undo rewinds the burst first, then shows Theseus again.
        let undo = Choreographer.undo(last, facingBefore: 0, in: stage)
        #expect(undo.pose(at: 0).death != nil)
        #expect(undo.pose(at: 0).theseus.isVisible == false)
        #expect(undo.pose(at: undo.duration).theseus.isVisible)
        #expect(undo.pose(at: undo.duration).death == nil)
    }

    @Test func escapingHopsOutAndClosesTheGate() throws {
        let escape = BoardStage(level: Level.ascii([
            "+-+-+-+",
            "|   |M|",
            "+ + +-+",
            "|T   E|",
            "+-+-+-+",
        ], entranceSide: .west, exitSide: .east))
        var state = escape.compiled.initialState
        var last: TurnRecord?
        for _ in 0 ..< 2 {
            (state, last) = try turn(state, .east, in: escape)
        }
        let record = try #require(last)
        #expect(record.status == .escaped)
        let dance = Choreographer.turn(record, facing: 0, isOptimal: true, in: escape)
        let end = dance.pose(at: dance.duration)
        #expect(dance.fate == .escaped)
        #expect(dance.celebratesWithSpin)
        #expect(end.theseusTile == -1)
        #expect(end.theseus.translation == escape.geometry.outside(escape.level.exit))
        #expect(end.gateProgress == 1)
        #expect(Choreographer.still(state, in: escape).pose(at: 0).theseus.translation == end.theseus.translation)
    }

    @Test func aBumpReturnsHome() {
        let state = stage.compiled.initialState
        let bump = Choreographer.bump(state, toward: .south, facing: 0, in: stage)
        let home = stage.position(Int(state.theseus))
        #expect(bump.pose(at: bump.duration).theseus.translation == home)
        let out = bump.pose(at: 0.15).theseus
        #expect(out.translation.z < home.z)
        #expect(out.translation.z > home.z - Choreographer.bumpReach - 0.01)
        #expect(out.deform.squish > 0)
    }

    @Test func facingFollowsTheLastStep() throws {
        let (_, record) = try turn(stage.compiled.initialState, .north)
        let facing = Choreographer.minotaurFacing(after: [record][...], in: stage)
        // He moved west: his face (local −z) turns to −x.
        let face = simd_quatf(angle: facing, axis: [0, 1, 0]).act(SIMD3(0, 0, -1))
        #expect(close(face, SIMD3(-1, 0, 0)))
        #expect(Choreographer.minotaurFacing(after: [], in: stage) == 0)
    }
}

struct DeathSimulationTests {
    private func plan(_ kind: DeathKind) -> DeathPlan {
        DeathPlan(kind: kind, origin: stage.position(index(2, 1)), size: ActorSize.theseus, moveDirection: [1, 0], awayDirection: [1, 0], seed: 42)
    }

    @Test func isDeterministicAndSettles() {
        let a = DeathSimulation(plan: plan(.generic), level: stage.compiled)
        let b = DeathSimulation(plan: plan(.generic), level: stage.compiled)
        #expect(a.frames.count == b.frames.count)
        #expect(a.voxels(at: 0.7) == b.voxels(at: 0.7))
        #expect(a.frames[0].count == 64)
        #expect(a.settleTime <= DeathSimulation.maxDuration)
        // Starts as the cube, then scatters.
        let center = SIMD2<Float>(2.5, 1.5)
        #expect(a.voxels(at: 0).allSatisfy { simd_length(SIMD2($0.position.x, $0.position.z) - center) < 0.4 })
        #expect(a.voxels(at: 1).contains { simd_length(SIMD2($0.position.x, $0.position.z) - center) > 0.5 })
    }

    @Test func voxelsStayOnTheFloor() {
        let simulation = DeathSimulation(plan: plan(.squish), level: stage.compiled)
        for voxel in simulation.voxels(at: 2) where voxel.position.x > 0 && voxel.position.x < 5 && voxel.position.z > 0 && voxel.position.z < 3 {
            #expect(voxel.position.y >= simulation.voxelSize / 2 - 0.001)
        }
    }
}
