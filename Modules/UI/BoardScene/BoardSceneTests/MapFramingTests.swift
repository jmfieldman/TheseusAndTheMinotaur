//
//  MapFramingTests.swift
//  Copyright © 2026 Theseus.
//

@testable import BoardScene
import Foundation
import Testing

struct MapFramingTests {
    private let framing = MapFraming(viewWidth: 400, viewHeight: 800, mapWidth: 10, mapHeight: 60, topInset: 100)

    @Test func playFramingCentersTheBoardBetweenHUDAndControls() {
        let f = BoardFraming.play(width: 8, height: 8, aspect: 402.0 / 874, top: 0.13, bottom: 0.3)
        #expect(f.x == 4)
        // A tile beside the board at least.
        #expect(f.halfWidth >= 5)
        // The board sits above the middle, so the camera looks south of its center.
        #expect(f.z > 4)
    }

    @Test func theMapFillsTheWidth() {
        #expect(framing.pointsPerTile == 40)
        #expect(abs(framing.rowPoints - 40 * sin(MapFraming.pitch)) < 1E-9)
        #expect(framing.contentPoint(x: 10, z: 0) == CGPoint(x: 400, y: 100))
    }

    @Test func centeringAndOffsetsAgree() {
        let offset = framing.offset(centering: 30)
        #expect(abs(framing.centerZ(offset: offset) - 30) < 1E-9)
        // Clamped at the top and bottom.
        #expect(framing.offset(centering: 0) == 0)
        #expect(framing.offset(centering: 1000) == framing.contentHeight - 800)
    }

    @Test func cameraMovesStartAndEndExactlyAndWidenMidFlight() {
        let a = MapCamera(x: 2, z: 3, halfWidth: 4), b = MapCamera(x: 10, z: 30, halfWidth: 4)
        #expect(MapCamera.between(a, b, 0, lift: 1) == a)
        let end = MapCamera.between(a, b, 1, lift: 1)
        #expect(abs(end.x - b.x) < 1E-9 && abs(end.z - b.z) < 1E-9 && abs(end.halfWidth - b.halfWidth) < 1E-9)
        #expect(MapCamera.between(a, b, 0.5, lift: 1).halfWidth > 7.9)
    }

    @Test func aWideScreenShowsTheMapCenteredWithSkyBeside() {
        let tv = MapFraming(viewWidth: 1920, viewHeight: 1080, mapWidth: 14, mapHeight: 40)
        #expect(abs(tv.pointsPerTile - 1080 / MapFraming.minimumRows) < 1E-9)
        #expect(abs(tv.contentPoint(x: 0, z: 0).x - 540) < 1E-6)
        #expect(abs(tv.contentPoint(x: 7, z: 0).x - 960) < 1E-6)
    }
}
