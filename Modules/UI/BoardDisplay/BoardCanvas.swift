//
//  BoardCanvas.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import SwiftUI

/// Draws everything on the board except the actors: slab, floor, doors,
/// overlays, walls and locks.
struct BoardCanvas: View {
    let snapshot: BoardSnapshot
    let highlight: BoardHit?
    let strokeEdges: [BoardEdge]
    let strokeAddsWalls: Bool

    var body: some View {
        Canvas { context, size in
            let geometry = BoardGeometry(size: size, columns: snapshot.width, rows: snapshot.height)
            drawSlab(&context, geometry)
            drawFloor(&context, geometry)
            drawMechanismFloors(&context, geometry)
            drawSpikes(&context, geometry)
            drawPlates(&context, geometry)
            drawGazes(&context, geometry)
            drawTileLocks(&context, geometry)
            drawDoors(&context, geometry)
            drawPaths(&context, geometry)
            drawWalls(&context, geometry)
            drawStroke(&context, geometry)
            drawHighlight(&context, geometry)
            drawHint(&context, geometry)
            drawOutcome(&context, geometry)
        }
    }

    var wallThickness: (BoardGeometry) -> CGFloat {
        { max(3, $0.tileSize * 0.13) }
    }

    // MARK: Slab and floor

    private func drawSlab(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let pad = geometry.tileSize * 0.18
        let slab = geometry.gridRect.insetBy(dx: -pad, dy: -pad)
        let path = Path(roundedRect: slab, cornerRadius: geometry.tileSize * 0.22)
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.35), radius: geometry.tileSize * 0.35, x: 0, y: geometry.tileSize * 0.18))
            layer.fill(path, with: .color(BoardPalette.slab))
        }
        context.stroke(path, with: .color(BoardPalette.slabEdge), lineWidth: 1)
    }

    private func drawFloor(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        context.fill(Path(geometry.gridRect), with: .color(BoardPalette.grout))
        let inset = max(0.5, geometry.tileSize * 0.015)
        let radius = geometry.tileSize * 0.06
        for y in 0 ..< snapshot.height {
            for x in 0 ..< snapshot.width {
                let tile = Tile(x: x, y: y)
                let rect = geometry.rect(tile).insetBy(dx: inset, dy: inset)
                let base = (x + y).isMultiple(of: 2) ? BoardPalette.floorDark : BoardPalette.floorLight
                let tilePath = Path(roundedRect: rect, cornerRadius: radius)
                context.fill(tilePath, with: .linearGradient(
                    Gradient(colors: [base.opacity(0.92), base]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY),
                ))
                if tile == snapshot.exit.tile {
                    context.fill(tilePath, with: .radialGradient(
                        Gradient(colors: [BoardPalette.exitGlow.opacity(0.85), BoardPalette.exitGlow.opacity(0.15)]),
                        center: CGPoint(x: rect.midX, y: rect.midY),
                        startRadius: 0,
                        endRadius: geometry.tileSize * 0.75,
                    ))
                } else if tile == snapshot.entrance.tile {
                    context.fill(tilePath, with: .color(BoardPalette.entranceTint.opacity(0.22)))
                }
            }
        }
    }

    // MARK: Plates

    /// A square stone plate rimmed in its tint; pressed plates sink (smaller,
    /// darker, no shadow). The selected plate gets a ring.
    private func drawPlates(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for (index, plate) in snapshot.plates.enumerated() {
            let tint = BoardPalette.plateTint(index)
            let pressed = snapshot.pressedPlates.contains(plate)
            let rect = geometry.rect(plate)
            let inset = tile * (pressed ? 0.2 : 0.16)
            let body = rect.insetBy(dx: inset, dy: inset)
            let path = Path(roundedRect: body, cornerRadius: tile * 0.07)
            if !pressed {
                context.fill(path.offsetBy(dx: 0, dy: tile * 0.04), with: .color(.black.opacity(0.22)))
            }
            context.fill(path, with: .linearGradient(
                Gradient(colors: [BoardPalette.plateStone.opacity(pressed ? 0.7 : 1), BoardPalette.plateStone.opacity(pressed ? 0.85 : 0.9)]),
                startPoint: CGPoint(x: body.minX, y: body.minY),
                endPoint: CGPoint(x: body.maxX, y: body.maxY),
            ))
            context.fill(path, with: .color(tint.opacity(pressed ? 0.45 : 0.25)))
            context.stroke(path, with: .color(tint), lineWidth: max(1.5, tile * 0.05))
            let inner = body.insetBy(dx: body.width * 0.3, dy: body.height * 0.3)
            context.stroke(Path(roundedRect: inner, cornerRadius: tile * 0.03), with: .color(tint.opacity(0.8)), lineWidth: max(1, tile * 0.025))
            if snapshot.selectedPlate == plate {
                let ring = rect.insetBy(dx: tile * 0.06, dy: tile * 0.06)
                context.stroke(Path(roundedRect: ring, cornerRadius: tile * 0.12), with: .color(tint), style: StrokeStyle(lineWidth: max(2, tile * 0.05), dash: [tile * 0.1, tile * 0.07]))
            }
        }
    }

    /// Linked edges in their plate's tint: a closed one (wall) as a tinted
    /// wall core, an open one as a thin dashed tinted line.
    private func drawPlateLinks(_ context: inout GraphicsContext, _ geometry: BoardGeometry, thickness: CGFloat) {
        for link in snapshot.plateLinks {
            guard let index = snapshot.plateIndex(link.plate) else {
                continue
            }

            let tint = BoardPalette.plateTint(index)
            let (start, end) = geometry.segment(link.edge.tile, link.edge.side)
            var segment = Path()
            segment.move(to: start)
            segment.addLine(to: end)
            if snapshot.edges.hasWall(link.edge) {
                context.stroke(segment, with: .color(tint), style: StrokeStyle(lineWidth: thickness * 0.55, lineCap: .round))
            } else {
                context.stroke(segment, with: .color(tint.opacity(0.85)), style: StrokeStyle(lineWidth: max(1.5, thickness * 0.3), lineCap: .round, dash: [thickness * 0.5, thickness * 0.5]))
            }
        }
    }

    // MARK: Medusa

    /// A faint band down the middle of every tile a face can see.
    private func drawGazes(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for face in snapshot.medusas {
            let tiles = snapshot.gaze(of: face)
            guard let first = tiles.first, let last = tiles.last else {
                continue
            }

            let start = geometry.rect(first)
            let end = geometry.rect(last)
            let vertical = face.gaze == .north || face.gaze == .south
            let band = vertical
                ? CGRect(x: start.midX - tile * 0.12, y: min(start.minY, end.minY), width: tile * 0.24, height: abs(end.midY - start.midY) + tile)
                : CGRect(x: min(start.minX, end.minX), y: start.midY - tile * 0.12, width: abs(end.midX - start.midX) + tile, height: tile * 0.24)
            context.fill(Path(roundedRect: band, cornerRadius: tile * 0.12), with: .color(BoardPalette.medusa.opacity(0.16)))
            context.stroke(
                Path(roundedRect: band, cornerRadius: tile * 0.12),
                with: .color(BoardPalette.medusa.opacity(0.35)),
                style: StrokeStyle(lineWidth: max(1, tile * 0.015), dash: [tile * 0.06, tile * 0.06]),
            )
        }
    }

    /// A stone medallion on the wall, facing into its tile: a serpent-green
    /// rim, golden eyes, and snakes for hair toward the wall.
    private func drawMedusas(_ context: inout GraphicsContext, _ geometry: BoardGeometry, thickness: CGFloat) {
        let tile = geometry.tileSize
        for face in snapshot.medusas {
            let (start, end) = geometry.segment(face.tile, face.side)
            let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            let inward = geometry.outward(face.side)
            let center = CGPoint(x: mid.x - inward.dx * tile * 0.1, y: mid.y - inward.dy * tile * 0.1)
            let radius = tile * 0.17
            // Snakes: short wavy strokes fanning out behind the face.
            let across = CGVector(dx: -inward.dy, dy: inward.dx)
            for index in -2 ... 2 {
                let spread = CGFloat(index) * 0.45
                let base = CGPoint(x: center.x + (inward.dx + across.dx * spread) * radius * 0.7, y: center.y + (inward.dy + across.dy * spread) * radius * 0.7)
                let tip = CGPoint(x: base.x + (inward.dx * 0.8 + across.dx * spread) * radius * 0.9, y: base.y + (inward.dy * 0.8 + across.dy * spread) * radius * 0.9)
                let bend = CGPoint(x: (base.x + tip.x) / 2 + across.dx * radius * 0.25 * (index.isMultiple(of: 2) ? 1 : -1), y: (base.y + tip.y) / 2 + across.dy * radius * 0.25 * (index.isMultiple(of: 2) ? 1 : -1))
                var snake = Path()
                snake.move(to: base)
                snake.addQuadCurve(to: tip, control: bend)
                context.stroke(snake, with: .color(BoardPalette.medusa), style: StrokeStyle(lineWidth: max(1.5, tile * 0.04), lineCap: .round))
            }
            let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: disc.offsetBy(dx: 0, dy: thickness * 0.3)), with: .color(.black.opacity(0.25)))
            context.fill(Path(ellipseIn: disc), with: .color(BoardPalette.medusaStone))
            context.stroke(Path(ellipseIn: disc), with: .color(BoardPalette.medusa), lineWidth: max(1.5, tile * 0.035))
            // Eyes, side by side across the gaze.
            for sign in [-1.0, 1.0] {
                let eye = CGPoint(x: center.x + across.dx * radius * 0.42 * sign - inward.dx * radius * 0.15, y: center.y + across.dy * radius * 0.42 * sign - inward.dy * radius * 0.15)
                let size = radius * 0.34
                context.fill(Path(ellipseIn: CGRect(x: eye.x - size / 2, y: eye.y - size / 2, width: size, height: size)), with: .color(BoardPalette.medusaEye))
                context.fill(Path(ellipseIn: CGRect(x: eye.x - size / 5, y: eye.y - size / 5, width: size / 2.5, height: size / 2.5)), with: .color(.black.opacity(0.8)))
            }
        }
    }

    // MARK: Spikes

    /// A recessed metal plate with five holes; when raised, five steel spikes
    /// stand out of it. An armed plate (Theseus on it) gets a warning ring.
    private func drawSpikes(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for spike in snapshot.spikes {
            let rect = geometry.rect(spike)
            let plate = rect.insetBy(dx: tile * 0.14, dy: tile * 0.14)
            let platePath = Path(roundedRect: plate, cornerRadius: tile * 0.08)
            context.fill(platePath, with: .linearGradient(
                Gradient(colors: [BoardPalette.spikePlateEdge, BoardPalette.spikePlate]),
                startPoint: CGPoint(x: plate.minX, y: plate.minY),
                endPoint: CGPoint(x: plate.minX, y: plate.maxY),
            ))
            context.stroke(platePath, with: .color(BoardPalette.spikePlateEdge), lineWidth: max(1, tile * 0.02))
            let isRaised = snapshot.raisedSpike == spike
            for point in Self.quincunx(in: plate) {
                if isRaised {
                    drawSpike(&context, at: point, size: tile * 0.2)
                } else {
                    let hole = CGRect(x: point.x - tile * 0.035, y: point.y - tile * 0.035, width: tile * 0.07, height: tile * 0.07)
                    context.fill(Path(ellipseIn: hole), with: .color(BoardPalette.spikeHole))
                }
            }
            if snapshot.isSpikeArmed, snapshot.theseus == spike {
                context.stroke(platePath, with: .color(BoardPalette.spikeWarning), style: StrokeStyle(lineWidth: max(2, tile * 0.05), dash: [tile * 0.08, tile * 0.06]))
            }
        }
    }

    /// One steel spike seen from above at an angle: a pyramid with a lit face.
    private func drawSpike(_ context: inout GraphicsContext, at point: CGPoint, size: CGFloat) {
        let tip = CGPoint(x: point.x, y: point.y - size * 0.75)
        var left = Path()
        left.move(to: CGPoint(x: point.x - size * 0.32, y: point.y + size * 0.12))
        left.addLine(to: tip)
        left.addLine(to: CGPoint(x: point.x, y: point.y + size * 0.2))
        left.closeSubpath()
        var right = Path()
        right.move(to: CGPoint(x: point.x + size * 0.32, y: point.y + size * 0.12))
        right.addLine(to: tip)
        right.addLine(to: CGPoint(x: point.x, y: point.y + size * 0.2))
        right.closeSubpath()
        context.fill(left, with: .color(BoardPalette.spikeMetal))
        context.fill(right, with: .color(BoardPalette.spikeMetalShade))
    }

    private static func quincunx(in rect: CGRect) -> [CGPoint] {
        let insetX = rect.width * 0.26
        let insetY = rect.height * 0.26
        return [
            CGPoint(x: rect.minX + insetX, y: rect.minY + insetY),
            CGPoint(x: rect.maxX - insetX, y: rect.minY + insetY),
            CGPoint(x: rect.midX, y: rect.midY),
            CGPoint(x: rect.minX + insetX, y: rect.maxY - insetY),
            CGPoint(x: rect.maxX - insetX, y: rect.maxY - insetY),
        ]
    }

    /// Brass corner brackets on locked tiles.
    private func drawTileLocks(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        guard snapshot.showsLocks else {
            return
        }

        let tile = geometry.tileSize
        let arm = tile * 0.2
        let inset = tile * 0.08
        for locked in snapshot.lockedTiles {
            let rect = geometry.rect(locked).insetBy(dx: inset, dy: inset)
            var brackets = Path()
            for (corner, dx, dy) in [
                (CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0),
                (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0),
                (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0),
            ] {
                brackets.move(to: CGPoint(x: corner.x + dx * arm, y: corner.y))
                brackets.addLine(to: corner)
                brackets.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * arm))
            }
            context.stroke(brackets, with: .color(BoardPalette.lockBrass), style: StrokeStyle(lineWidth: max(2, tile * 0.05), lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Doors

    private func drawDoors(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        drawDoor(&context, geometry, snapshot.exit, color: BoardPalette.exitGlow, outward: true)
        drawDoor(&context, geometry, snapshot.entrance, color: BoardPalette.entranceTint, outward: false)
    }

    private func drawDoor(_ context: inout GraphicsContext, _ geometry: BoardGeometry, _ door: Door, color: Color, outward: Bool) {
        let (start, end) = geometry.segment(door.tile, door.side)
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let normal = geometry.outward(door.side)
        let tile = geometry.tileSize
        // A pool of light just outside the doorway.
        let pool = CGRect(x: mid.x + normal.dx * tile * 0.32 - tile * 0.32, y: mid.y + normal.dy * tile * 0.32 - tile * 0.32, width: tile * 0.64, height: tile * 0.64)
        context.fill(Path(ellipseIn: pool), with: .radialGradient(
            Gradient(colors: [color.opacity(0.75), color.opacity(0)]),
            center: CGPoint(x: pool.midX, y: pool.midY),
            startRadius: 0,
            endRadius: tile * 0.34,
        ))
        // A chevron pointing in (entrance) or out (exit).
        let direction = outward ? 1.0 : -1.0
        let tip = CGPoint(x: mid.x + normal.dx * tile * (outward ? 0.42 : 0.18), y: mid.y + normal.dy * tile * (outward ? 0.42 : 0.18))
        let back = CGPoint(x: tip.x - normal.dx * tile * 0.16 * direction, y: tip.y - normal.dy * tile * 0.16 * direction)
        let side = CGVector(dx: -normal.dy, dy: normal.dx)
        var chevron = Path()
        chevron.move(to: CGPoint(x: back.x + side.dx * tile * 0.14, y: back.y + side.dy * tile * 0.14))
        chevron.addLine(to: tip)
        chevron.addLine(to: CGPoint(x: back.x - side.dx * tile * 0.14, y: back.y - side.dy * tile * 0.14))
        context.stroke(chevron, with: .color(color), style: StrokeStyle(lineWidth: max(2, tile * 0.07), lineCap: .round, lineJoin: .round))
    }

    // MARK: Paths and hints

    private func drawPaths(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        if snapshot.minotaurPath.count > 1 {
            let path = polyline(snapshot.minotaurPath, geometry, offset: CGVector(dx: tile * 0.12, dy: tile * 0.12))
            context.stroke(path, with: .color(BoardPalette.minotaurPath.opacity(0.55)), style: StrokeStyle(lineWidth: max(2, tile * 0.06), lineCap: .round, lineJoin: .round, dash: [tile * 0.12, tile * 0.1]))
        }
        if snapshot.theseusPath.count > 1 {
            let path = polyline(snapshot.theseusPath, geometry, offset: CGVector(dx: -tile * 0.06, dy: -tile * 0.06))
            context.stroke(path, with: .color(BoardPalette.theseusPath.opacity(0.7)), style: StrokeStyle(lineWidth: max(2.5, tile * 0.09), lineCap: .round, lineJoin: .round))
            for (index, step) in snapshot.theseusPath.enumerated() where index > 0 {
                let center = geometry.center(step)
                let radius = tile * 0.07
                let dot = CGRect(x: center.x - tile * 0.06 - radius, y: center.y - tile * 0.06 - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: dot), with: .color(BoardPalette.theseusPath))
            }
        }
    }

    private func polyline(_ tiles: [Tile], _ geometry: BoardGeometry, offset: CGVector) -> Path {
        var path = Path()
        for (index, tile) in tiles.enumerated() {
            let center = geometry.center(tile)
            let point = CGPoint(x: center.x + offset.dx, y: center.y + offset.dy)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }

    private func drawHint(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        guard let hint = snapshot.hint, let theseus = snapshot.theseus else {
            return
        }

        let center = geometry.center(theseus)
        let tile = geometry.tileSize
        switch hint {
        case let .move(direction):
            let normal = geometry.outward(direction)
            let start = CGPoint(x: center.x + normal.dx * tile * 0.38, y: center.y + normal.dy * tile * 0.38)
            let tip = CGPoint(x: center.x + normal.dx * tile * 0.92, y: center.y + normal.dy * tile * 0.92)
            let side = CGVector(dx: -normal.dy, dy: normal.dx)
            var arrow = Path()
            arrow.move(to: start)
            arrow.addLine(to: tip)
            arrow.move(to: CGPoint(x: tip.x - normal.dx * tile * 0.18 + side.dx * tile * 0.16, y: tip.y - normal.dy * tile * 0.18 + side.dy * tile * 0.16))
            arrow.addLine(to: tip)
            arrow.addLine(to: CGPoint(x: tip.x - normal.dx * tile * 0.18 - side.dx * tile * 0.16, y: tip.y - normal.dy * tile * 0.18 - side.dy * tile * 0.16))
            context.stroke(arrow, with: .color(BoardPalette.hint), style: StrokeStyle(lineWidth: max(3, tile * 0.09), lineCap: .round, lineJoin: .round))

        case .wait:
            let ring = CGRect(x: center.x - tile * 0.46, y: center.y - tile * 0.46, width: tile * 0.92, height: tile * 0.92)
            context.stroke(Path(ellipseIn: ring), with: .color(BoardPalette.hint), style: StrokeStyle(lineWidth: max(2.5, tile * 0.07), dash: [tile * 0.1, tile * 0.08]))
        }
    }

    // MARK: Walls

    private func drawWalls(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let thickness = wallThickness(geometry)
        var wallPath = Path()
        var lockedWalls: [BoardEdge] = []
        var lockedOpen: [BoardEdge] = []
        for edge in snapshot.edges.interiorEdges {
            if snapshot.edges.hasWall(edge) {
                let (start, end) = geometry.segment(edge.tile, edge.side)
                wallPath.move(to: start)
                wallPath.addLine(to: end)
            }
            if snapshot.showsLocks {
                switch snapshot.edges.lock(edge) {
                case .soft: break
                case .wall: lockedWalls.append(edge)
                case .open: lockedOpen.append(edge)
                }
            }
        }
        // Boundary, with gaps for the two doors.
        for y in 0 ..< snapshot.height {
            for x in 0 ..< snapshot.width {
                let tile = Tile(x: x, y: y)
                for side in Direction.allCases {
                    let neighbor = tile.moved(side)
                    let outside = neighbor.x < 0 || neighbor.y < 0 || neighbor.x >= snapshot.width || neighbor.y >= snapshot.height
                    guard outside, Door(tile: tile, side: side) != snapshot.entrance, Door(tile: tile, side: side) != snapshot.exit else {
                        continue
                    }

                    let (start, end) = geometry.segment(tile, side)
                    wallPath.move(to: start)
                    wallPath.addLine(to: end)
                }
            }
        }
        let style = StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round)
        context.stroke(wallPath.offsetBy(dx: 0, dy: thickness * 0.45), with: .color(BoardPalette.wallShadow), style: style)
        context.stroke(wallPath, with: .color(BoardPalette.wallOutline), style: StrokeStyle(lineWidth: thickness + 2, lineCap: .round, lineJoin: .round))
        context.stroke(wallPath, with: .color(BoardPalette.wall), style: style)
        drawPlateLinks(&context, geometry, thickness: thickness)
        drawMechanismWalls(&context, geometry, thickness: thickness)
        drawMedusas(&context, geometry, thickness: thickness)

        for edge in lockedWalls {
            let (start, end) = geometry.segment(edge.tile, edge.side)
            var segment = Path()
            segment.move(to: start)
            segment.addLine(to: end)
            context.stroke(segment, with: .color(BoardPalette.lockBrass), style: StrokeStyle(lineWidth: max(1.5, thickness * 0.35), lineCap: .round))
            let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            let rivet = CGRect(x: mid.x - thickness * 0.55, y: mid.y - thickness * 0.55, width: thickness * 1.1, height: thickness * 1.1)
            context.fill(Path(ellipseIn: rivet), with: .color(BoardPalette.lockBrass))
            context.stroke(Path(ellipseIn: rivet), with: .color(BoardPalette.wallOutline), lineWidth: 1)
        }
        for edge in lockedOpen {
            let (start, end) = geometry.segment(edge.tile, edge.side)
            var segment = Path()
            segment.move(to: start)
            segment.addLine(to: end)
            context.stroke(segment, with: .color(BoardPalette.lockOpen.opacity(0.9)), style: StrokeStyle(lineWidth: max(1.5, thickness * 0.3), lineCap: .round, dash: [thickness * 0.6, thickness * 0.6]))
            let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            let ring = CGRect(x: mid.x - thickness * 0.5, y: mid.y - thickness * 0.5, width: thickness, height: thickness)
            context.stroke(Path(ellipseIn: ring), with: .color(BoardPalette.lockOpen), lineWidth: max(1.5, thickness * 0.25))
        }
    }

    private func drawStroke(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        guard !strokeEdges.isEmpty else {
            return
        }

        var path = Path()
        for edge in strokeEdges {
            let (start, end) = geometry.segment(edge.tile, edge.side)
            path.move(to: start)
            path.addLine(to: end)
        }
        let thickness = wallThickness(geometry)
        let color = strokeAddsWalls ? BoardPalette.highlight : BoardPalette.minotaurPath
        context.stroke(path, with: .color(color.opacity(0.75)), style: StrokeStyle(lineWidth: thickness * 1.3, lineCap: .round))
    }

    private func drawHighlight(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        guard let highlight else {
            return
        }

        let thickness = wallThickness(geometry)
        switch highlight {
        case let .edge(tile, side, _):
            let (start, end) = geometry.segment(tile, side)
            var segment = Path()
            segment.move(to: start)
            segment.addLine(to: end)
            context.stroke(segment, with: .color(BoardPalette.highlight.opacity(0.85)), style: StrokeStyle(lineWidth: thickness * 1.6, lineCap: .round))

        case let .tile(tile):
            let rect = geometry.rect(tile).insetBy(dx: geometry.tileSize * 0.08, dy: geometry.tileSize * 0.08)
            context.stroke(Path(roundedRect: rect, cornerRadius: geometry.tileSize * 0.12), with: .color(BoardPalette.highlight), lineWidth: max(2, thickness * 0.5))

        case let .corner(junction):
            let point = geometry.corner(junction)
            let radius = geometry.tileSize * 0.16
            context.stroke(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)), with: .color(BoardPalette.highlight), lineWidth: max(2, thickness * 0.5))
        }
    }

    private func drawOutcome(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        guard let theseus = snapshot.theseus else {
            return
        }

        let color: Color
        switch snapshot.outcome {
        case .ongoing: return
        case .captured, .impaled, .fell: color = BoardPalette.minotaurPath
        case .petrified: color = BoardPalette.medusa
        case .escaped: color = BoardPalette.exitGlow
        }
        let rect = geometry.rect(theseus).insetBy(dx: -geometry.tileSize * 0.1, dy: -geometry.tileSize * 0.1)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [color.opacity(0.65), color.opacity(0)]),
            center: CGPoint(x: rect.midX, y: rect.midY),
            startRadius: 0,
            endRadius: rect.width * 0.6,
        ))
    }
}
