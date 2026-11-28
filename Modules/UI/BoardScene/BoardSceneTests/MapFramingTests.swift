//
//  MapFramingTests.swift
//  Copyright © 2026 Theseus.
//

@testable import BoardScene
import Foundation
import Testing

struct MapFramingTests {
    private let framing = MapFraming(viewWidth: 400, viewHeight: 800, mapWidth: 10, mapHeight: 60, topInset: 100)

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
}
