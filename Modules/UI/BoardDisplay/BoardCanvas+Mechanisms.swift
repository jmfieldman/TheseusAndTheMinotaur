//
//  BoardCanvas+Mechanisms.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import SwiftUI

/// Drawing for the newer mechanics: one simple look each, readable at a
/// glance (`docs/engineering/mechanics-build-log.md`).
extension BoardCanvas {
    private var mechanisms: MechanismDisplay {
        snapshot.mechanisms
    }

    // MARK: Floor layer

    func drawMechanismFloors(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        guard !mechanisms.isEmpty else {
            return
        }

        drawGrooves(&context, geometry)
        drawRotorPlates(&context, geometry)
        drawChasms(&context, geometry)
        drawFloorPaths(&context, geometry)
        drawMovingFloors(&context, geometry)
        drawCrumbling(&context, geometry)
        drawIce(&context, geometry)
        drawConveyors(&context, geometry)
        drawTeleporters(&context, geometry)
        drawTogglePlates(&context, geometry)
        drawBoxes(&context, geometry)
        drawSelection(&context, geometry)
    }

    private func drawChasms(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for chasm in mechanisms.chasms {
            let rect = geometry.rect(chasm).insetBy(dx: tile * 0.03, dy: tile * 0.03)
            let path = Path(roundedRect: rect, cornerRadius: tile * 0.05)
            context.fill(path, with: .linearGradient(
                Gradient(colors: [BoardPalette.chasm, BoardPalette.chasm.opacity(0.85)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY),
            ))
            context.stroke(path, with: .color(BoardPalette.chasmRim), lineWidth: max(1.5, tile * 0.04))
        }
    }

    private func drawCrumbling(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for floor in mechanisms.crumbling {
            let rect = geometry.rect(floor).insetBy(dx: tile * 0.06, dy: tile * 0.06)
            context.fill(Path(roundedRect: rect, cornerRadius: tile * 0.05), with: .color(BoardPalette.crumble.opacity(0.85)))
            var cracks = Path()
            cracks.move(to: CGPoint(x: rect.minX + rect.width * 0.15, y: rect.minY + rect.height * 0.3))
            cracks.addLine(to: CGPoint(x: rect.midX, y: rect.midY))
            cracks.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.1, y: rect.minY + rect.height * 0.2))
            cracks.move(to: CGPoint(x: rect.midX, y: rect.midY))
            cracks.addLine(to: CGPoint(x: rect.midX - rect.width * 0.1, y: rect.maxY - rect.height * 0.12))
            cracks.move(to: CGPoint(x: rect.midX, y: rect.midY))
            cracks.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.2, y: rect.maxY - rect.height * 0.25))
            context.stroke(cracks, with: .color(BoardPalette.crumbleCrack), style: StrokeStyle(lineWidth: max(1, tile * 0.03), lineCap: .round, lineJoin: .round))
        }
    }

    private func drawIce(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for ice in mechanisms.ice {
            let rect = geometry.rect(ice).insetBy(dx: tile * 0.03, dy: tile * 0.03)
            context.fill(Path(roundedRect: rect, cornerRadius: tile * 0.06), with: .color(BoardPalette.ice.opacity(0.9)))
            var shine = Path()
            shine.move(to: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY - rect.height * 0.25))
            shine.addLine(to: CGPoint(x: rect.minX + rect.width * 0.45, y: rect.minY + rect.height * 0.25))
            shine.move(to: CGPoint(x: rect.minX + rect.width * 0.5, y: rect.maxY - rect.height * 0.2))
            shine.addLine(to: CGPoint(x: rect.minX + rect.width * 0.65, y: rect.minY + rect.height * 0.5))
            context.stroke(shine, with: .color(BoardPalette.iceShine), style: StrokeStyle(lineWidth: max(1.5, tile * 0.05), lineCap: .round))
        }
    }

    private func drawConveyors(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for belt in mechanisms.conveyors {
            let rect = geometry.rect(belt.tile).insetBy(dx: tile * 0.08, dy: tile * 0.08)
            context.fill(Path(roundedRect: rect, cornerRadius: tile * 0.06), with: .color(BoardPalette.belt))
            let normal = geometry.outward(belt.direction)
            let side = CGVector(dx: -normal.dy, dy: normal.dx)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            for step in [-0.22, 0.08] {
                let tip = CGPoint(x: center.x + normal.dx * tile * (step + 0.16), y: center.y + normal.dy * tile * (step + 0.16))
                let back = CGPoint(x: center.x + normal.dx * tile * step, y: center.y + normal.dy * tile * step)
                var chevron = Path()
                chevron.move(to: CGPoint(x: back.x + side.dx * tile * 0.16, y: back.y + side.dy * tile * 0.16))
                chevron.addLine(to: tip)
                chevron.addLine(to: CGPoint(x: back.x - side.dx * tile * 0.16, y: back.y - side.dy * tile * 0.16))
                context.stroke(chevron, with: .color(BoardPalette.beltArrow), style: StrokeStyle(lineWidth: max(2, tile * 0.06), lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func drawTeleporters(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for (index, pair) in mechanisms.teleporters.enumerated() {
            for end in [pair.a, pair.b] {
                let center = geometry.center(end)
                for (ring, opacity) in [(0.36, 0.9), (0.24, 0.6), (0.12, 0.35)] {
                    let radius = tile * ring
                    let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                    context.stroke(circle, with: .color(BoardPalette.portal.opacity(opacity)), lineWidth: max(1.5, tile * 0.04))
                }
                let label = Text("\(index + 1)").font(.system(size: max(8, tile * 0.22), weight: .bold)).foregroundStyle(BoardPalette.portal)
                context.draw(label, at: CGPoint(x: center.x + tile * 0.3, y: center.y - tile * 0.3))
            }
        }
    }

    /// Round plates (weight plates are square): A shows a down arrow, B an
    /// up arrow, rimmed in the group tint; the plate pressed last is lit.
    private func drawTogglePlates(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for plate in mechanisms.togglePlates {
            let tint = BoardPalette.toggleTint(mechanisms.toggleTintIndex(plate.group))
            let isLast = mechanisms.lastPressed[plate.group] == plate.role
            let center = geometry.center(plate.tile)
            let radius = tile * 0.3
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(disc.offsetBy(dx: 0, dy: tile * 0.03), with: .color(.black.opacity(0.2)))
            context.fill(disc, with: .color(BoardPalette.plateStone))
            context.fill(disc, with: .color(tint.opacity(isLast ? 0.55 : 0.2)))
            context.stroke(disc, with: .color(tint), lineWidth: max(1.5, tile * 0.05))
            let up = plate.role == .b
            var arrow = Path()
            let length = tile * 0.16
            let tip = CGPoint(x: center.x, y: center.y + (up ? -length : length))
            arrow.move(to: CGPoint(x: center.x, y: center.y + (up ? length : -length)))
            arrow.addLine(to: tip)
            arrow.move(to: CGPoint(x: center.x - length * 0.7, y: tip.y + (up ? length * 0.7 : -length * 0.7)))
            arrow.addLine(to: tip)
            arrow.addLine(to: CGPoint(x: center.x + length * 0.7, y: tip.y + (up ? length * 0.7 : -length * 0.7)))
            context.stroke(arrow, with: .color(tint), style: StrokeStyle(lineWidth: max(1.5, tile * 0.05), lineCap: .round, lineJoin: .round))
        }
    }

    private func drawGrooves(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for groove in mechanisms.grooves {
            guard let first = groove.tiles.first, let last = groove.tiles.last else {
                continue
            }

            let start = geometry.rect(first)
            let end = geometry.rect(last)
            let trench = start.union(end).insetBy(dx: tile * 0.2, dy: tile * 0.2)
            context.fill(Path(roundedRect: trench, cornerRadius: tile * 0.1), with: .color(BoardPalette.groove.opacity(0.7)))
        }
    }

    private func drawBoxes(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for groove in mechanisms.grooves {
            let rect = geometry.rect(groove.boxTile).insetBy(dx: tile * 0.12, dy: tile * 0.12)
            let path = Path(roundedRect: rect, cornerRadius: tile * 0.04)
            context.fill(path.offsetBy(dx: 0, dy: tile * 0.05), with: .color(.black.opacity(0.3)))
            context.fill(path, with: .color(BoardPalette.crate))
            context.stroke(path, with: .color(BoardPalette.crateEdge), lineWidth: max(1.5, tile * 0.04))
            var planks = Path()
            planks.move(to: CGPoint(x: rect.minX, y: rect.minY))
            planks.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            planks.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            planks.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            context.stroke(planks, with: .color(BoardPalette.crateEdge.opacity(0.8)), lineWidth: max(1, tile * 0.03))
        }
    }

    private func drawRotorPlates(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for rotor in mechanisms.rotors {
            let center = geometry.corner(rotor.pivot)
            let radius = tile * 0.95
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(disc, with: .color(BoardPalette.rotor.opacity(0.28)))
            context.stroke(disc, with: .color(BoardPalette.rotor), style: StrokeStyle(lineWidth: max(1.5, tile * 0.04), dash: [tile * 0.12, tile * 0.08]))
            // A curved arrow showing which way it turns.
            var arc = Path()
            let start = Angle.degrees(rotor.clockwise ? 200 : 340)
            let end = Angle.degrees(rotor.clockwise ? 300 : 240)
            arc.addArc(center: center, radius: tile * 0.3, startAngle: start, endAngle: end, clockwise: !rotor.clockwise)
            context.stroke(arc, with: .color(BoardPalette.rotor), style: StrokeStyle(lineWidth: max(2, tile * 0.06), lineCap: .round))
            let tip = CGPoint(x: center.x + cos(end.radians) * tile * 0.3, y: center.y + sin(end.radians) * tile * 0.3)
            context.fill(Path(ellipseIn: CGRect(x: tip.x - tile * 0.06, y: tip.y - tile * 0.06, width: tile * 0.12, height: tile * 0.12)), with: .color(BoardPalette.rotor))
        }
    }

    private func drawFloorPaths(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for floor in mechanisms.floorPaths where floor.path.count > 1 {
            var path = Path()
            for (index, step) in floor.path.enumerated() {
                let center = geometry.center(step)
                if index == 0 {
                    path.move(to: center)
                } else {
                    path.addLine(to: center)
                }
            }
            if floor.loops {
                path.closeSubpath()
            }
            context.stroke(path, with: .color(BoardPalette.floorPlatform.opacity(0.7)), style: StrokeStyle(lineWidth: max(1.5, tile * 0.04), lineCap: .round, lineJoin: .round, dash: [tile * 0.08, tile * 0.08]))
        }
    }

    private func drawMovingFloors(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for floor in mechanisms.floors {
            let rect = geometry.rect(floor).insetBy(dx: tile * 0.05, dy: tile * 0.05)
            let path = Path(roundedRect: rect, cornerRadius: tile * 0.08)
            context.fill(path.offsetBy(dx: 0, dy: tile * 0.06), with: .color(.black.opacity(0.45)))
            context.fill(path, with: .color(BoardPalette.floorPlatform))
            context.stroke(path, with: .color(BoardPalette.crateEdge), lineWidth: max(1.5, tile * 0.04))
        }
    }

    private func drawSelection(_ context: inout GraphicsContext, _ geometry: BoardGeometry) {
        let tile = geometry.tileSize
        for selected in mechanisms.selectedTiles {
            let ring = geometry.rect(selected).insetBy(dx: tile * 0.05, dy: tile * 0.05)
            context.stroke(Path(roundedRect: ring, cornerRadius: tile * 0.12), with: .color(BoardPalette.selection), style: StrokeStyle(lineWidth: max(2, tile * 0.05), dash: [tile * 0.1, tile * 0.07]))
        }
    }

    // MARK: Wall layer

    func drawMechanismWalls(_ context: inout GraphicsContext, _ geometry: BoardGeometry, thickness: CGFloat) {
        guard !mechanisms.isEmpty else {
            return
        }

        // Toggle links: tinted like their plates, with square end caps.
        for link in mechanisms.toggleLinks {
            let tint = BoardPalette.toggleTint(mechanisms.toggleTintIndex(link.group))
            let edge = link.edge.edge
            let (start, end) = geometry.segment(edge.tile, edge.side)
            var segment = Path()
            segment.move(to: start)
            segment.addLine(to: end)
            if snapshot.edges.hasWall(edge) {
                context.stroke(segment, with: .color(tint), style: StrokeStyle(lineWidth: thickness * 0.55, lineCap: .square))
            } else {
                context.stroke(segment, with: .color(tint.opacity(0.85)), style: StrokeStyle(lineWidth: max(1.5, thickness * 0.3), lineCap: .square, dash: [thickness * 0.3, thickness * 0.3]))
            }
        }
        // Locking gates: bronze posts; locked ones get a bronze bar.
        for gate in mechanisms.gates {
            let (start, end) = geometry.segment(gate.tile, gate.side)
            let locked = mechanisms.lockedGates.contains(gate)
            for point in [start, end] {
                let post = CGRect(x: point.x - thickness * 0.6, y: point.y - thickness * 0.6, width: thickness * 1.2, height: thickness * 1.2)
                context.fill(Path(roundedRect: post, cornerRadius: thickness * 0.2), with: .color(BoardPalette.gate))
            }
            var bar = Path()
            bar.move(to: start)
            bar.addLine(to: end)
            context.stroke(bar, with: .color(BoardPalette.gate.opacity(locked ? 1 : 0.6)), style: StrokeStyle(lineWidth: locked ? thickness * 0.6 : max(1, thickness * 0.2), lineCap: .round, dash: locked ? [] : [thickness * 0.25, thickness * 0.35]))
        }
        // Manual turnstiles: brass arms and a pivot post.
        for turnstile in mechanisms.turnstiles {
            let center = geometry.corner(turnstile.pivot)
            for direction in turnstile.armDirections {
                let edge = turnstile.pivot.arm(direction)
                let (start, end) = geometry.segment(edge.tile, edge.side)
                var arm = Path()
                arm.move(to: start)
                arm.addLine(to: end)
                context.stroke(arm, with: .color(BoardPalette.brass), style: StrokeStyle(lineWidth: thickness * 0.5, lineCap: .round))
            }
            let radius = thickness * 0.9
            let post = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(post, with: .color(BoardPalette.brass))
            context.stroke(post, with: .color(BoardPalette.wallOutline), lineWidth: 1)
        }
    }
}
