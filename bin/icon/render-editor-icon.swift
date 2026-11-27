//
//  render-editor-icon.swift
//  Copyright © 2026 Theseus.
//

// Renders the Level Editor app icon from the board art (BoardPalette, ActorView).
// Usage: swiftc -O -parse-as-library -o /tmp/icon bin/icon/render-editor-icon.swift \
//        && /tmp/icon Apps/LevelEditor/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png

import AppKit
import SwiftUI

enum P {
    static let bgTop = Color(red: 0.30, green: 0.27, blue: 0.22)
    static let bgBottom = Color(red: 0.14, green: 0.13, blue: 0.11)
    static let slab = Color(red: 0.23, green: 0.21, blue: 0.18)
    static let floorLight = Color(red: 0.86, green: 0.81, blue: 0.71)
    static let floorDark = Color(red: 0.80, green: 0.74, blue: 0.63)
    static let grout = Color(red: 0.70, green: 0.64, blue: 0.54)
    static let wall = Color(red: 0.96, green: 0.93, blue: 0.86)
    static let wallOutline = Color(red: 0.55, green: 0.49, blue: 0.40)
    static let exitGlow = Color(red: 1.00, green: 0.80, blue: 0.35)
    static let theseusTop = Color(red: 0.36, green: 0.69, blue: 0.99)
    static let theseusSide = Color(red: 0.18, green: 0.45, blue: 0.78)
    static let minotaurTop = Color(red: 0.93, green: 0.22, blue: 0.20)
    static let minotaurSide = Color(red: 0.62, green: 0.09, blue: 0.09)
    static let horn = Color(red: 0.98, green: 0.96, blue: 0.92)
    static let path = Color(red: 0.25, green: 0.56, blue: 0.92)
}

struct HornShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.minY + rect.height * 0.2))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.maxX * 0.85, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

struct Actor: View {
    let minotaur: Bool
    let size: CGFloat
    var body: some View {
        let band = size * 0.24, corner = size * 0.18
        let top = minotaur ? P.minotaurTop : P.theseusTop
        let side = minotaur ? P.minotaurSide : P.theseusSide
        ZStack {
            Ellipse().fill(Color.black.opacity(0.4)).frame(width: size * 1.1, height: size * 0.45).offset(y: size * 0.45).blur(radius: size * 0.07)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: corner).fill(side).frame(width: size, height: size + band)
                RoundedRectangle(cornerRadius: corner)
                    .fill(LinearGradient(colors: [top.opacity(0.9), top], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size, height: size)
                    .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.white.opacity(0.28), lineWidth: size * 0.03))
                HStack(spacing: size * 0.2) {
                    ForEach(0 ..< 2, id: \.self) { _ in
                        Capsule()
                            .fill(.white)
                            .frame(width: size * 0.13, height: size * 0.17)
                            .overlay(Circle().fill(Color.black.opacity(0.8)).frame(width: size * 0.07).offset(x: minotaur ? -size * 0.02 : size * 0.02, y: size * 0.02))
                    }
                }.offset(y: size * 0.36)
                if minotaur {
                    HStack(spacing: size * 0.52) {
                        ForEach(0 ..< 2, id: \.self) { i in
                            HornShape()
                                .fill(P.horn)
                                .frame(width: size * 0.18, height: size * 0.26)
                                .scaleEffect(x: i == 0 ? -1 : 1)
                                .shadow(color: .black.opacity(0.3), radius: size * 0.02, y: size * 0.01)
                        }
                    }.offset(y: -size * 0.16)
                }
            }
            .frame(width: size, height: size + band)
            .offset(y: -band / 2)
        }
    }
}

struct Icon: View {
    let S: CGFloat = 1024
    var body: some View {
        let n = 3
        let tile: CGFloat = 236
        let grid = CGFloat(n) * tile
        let origin = CGPoint(x: (S - grid) / 2 - 34, y: (S - grid) / 2 + 14)
        let thick = tile * 0.13
        // Tile (x, y) with y = 0 at the TOP for drawing.
        func rect(_ x: Int, _ y: Int) -> CGRect {
            CGRect(x: origin.x + CGFloat(x) * tile, y: origin.y + CGFloat(y) * tile, width: tile, height: tile)
        }
        func center(_ x: Int, _ y: Int) -> CGPoint {
            CGPoint(x: rect(x, y).midX, y: rect(x, y).midY)
        }
        let exit = (2, 0) // top-right tile, door on the east side
        return ZStack {
            LinearGradient(colors: [P.bgTop, P.bgBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [P.exitGlow.opacity(0.22), .clear], center: .init(x: 0.85, y: 0.25), startRadius: 0, endRadius: 520)
            Canvas { ctx, _ in
                // Slab
                let pad = tile * 0.18
                let slab = CGRect(x: origin.x, y: origin.y, width: grid, height: grid).insetBy(dx: -pad, dy: -pad)
                ctx.drawLayer { l in
                    l.addFilter(.shadow(color: .black.opacity(0.5), radius: tile * 0.3, x: 0, y: tile * 0.15))
                    l.fill(Path(roundedRect: slab, cornerRadius: tile * 0.22), with: .color(P.slab))
                }
                // Floor
                ctx.fill(Path(CGRect(x: origin.x, y: origin.y, width: grid, height: grid)), with: .color(P.grout))
                for y in 0 ..< n {
                    for x in 0 ..< n {
                        let r = rect(x, y).insetBy(dx: tile * 0.015, dy: tile * 0.015)
                        let base = (x + y).isMultiple(of: 2) ? P.floorDark : P.floorLight
                        let tp = Path(roundedRect: r, cornerRadius: tile * 0.06)
                        ctx.fill(tp, with: .linearGradient(Gradient(colors: [base.opacity(0.92), base]), startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.maxY)))
                        if (x, y) == exit {
                            ctx.fill(tp, with: .radialGradient(Gradient(colors: [P.exitGlow.opacity(0.9), P.exitGlow.opacity(0.15)]), center: CGPoint(x: r.midX, y: r.midY), startRadius: 0, endRadius: tile * 0.75))
                        }
                    }
                }
                // Theseus's route: (0,2) -> (0,1) -> (1,1)?? keep simple: up then right along the top
                var route = Path()
                route.move(to: center(0, 2))
                route.addLine(to: center(0, 1))
                route.addLine(to: center(1, 1))
                route.addLine(to: center(1, 0))
                route.addLine(to: center(2, 0))
                ctx.stroke(route, with: .color(P.path.opacity(0.75)), style: StrokeStyle(lineWidth: tile * 0.07, lineCap: .round, lineJoin: .round, dash: [tile * 0.12, tile * 0.1]))
                // Exit pool and chevron outside the east door of (2,0)
                let doorMid = CGPoint(x: origin.x + grid, y: rect(2, 0).midY)
                let pool = CGRect(x: doorMid.x + tile * 0.32 - tile * 0.36, y: doorMid.y - tile * 0.36, width: tile * 0.72, height: tile * 0.72)
                ctx.fill(Path(ellipseIn: pool), with: .radialGradient(Gradient(colors: [P.exitGlow.opacity(0.85), P.exitGlow.opacity(0)]), center: CGPoint(x: pool.midX, y: pool.midY), startRadius: 0, endRadius: tile * 0.38))
                var chev = Path()
                let tip = CGPoint(x: doorMid.x + tile * 0.42, y: doorMid.y)
                chev.move(to: CGPoint(x: tip.x - tile * 0.16, y: tip.y - tile * 0.14))
                chev.addLine(to: tip)
                chev.addLine(to: CGPoint(x: tip.x - tile * 0.16, y: tip.y + tile * 0.14))
                ctx.stroke(chev, with: .color(P.exitGlow), style: StrokeStyle(lineWidth: tile * 0.07, lineCap: .round, lineJoin: .round))
                // Walls: boundary minus the exit door, plus interior walls.
                var walls = Path()
                func seg(_ a: CGPoint, _ b: CGPoint) {
                    walls.move(to: a)
                    walls.addLine(to: b)
                }
                let L = origin.x, T = origin.y, R = origin.x + grid, B = origin.y + grid
                seg(CGPoint(x: L, y: T), CGPoint(x: R, y: T))
                seg(CGPoint(x: L, y: T), CGPoint(x: L, y: B))
                seg(CGPoint(x: L, y: B), CGPoint(x: R, y: B))
                seg(CGPoint(x: R, y: T + tile), CGPoint(x: R, y: B))
                // Interior: wall between (1,1)-(2,1) vertical, extending down to bottom of row 2? and a stub under (0,0)-(1,0)
                seg(CGPoint(x: L + 2 * tile, y: T + tile), CGPoint(x: L + 2 * tile, y: T + 2 * tile)) // blocks the Minotaur's approach
                seg(CGPoint(x: L + tile, y: T + 2 * tile), CGPoint(x: L + 2 * tile, y: T + 2 * tile))
                seg(CGPoint(x: L + tile, y: T), CGPoint(x: L + tile, y: T + tile))
                let style = StrokeStyle(lineWidth: thick, lineCap: .round, lineJoin: .round)
                ctx.stroke(walls.offsetBy(dx: 0, dy: thick * 0.45), with: .color(.black.opacity(0.3)), style: style)
                ctx.stroke(walls, with: .color(P.wallOutline), style: StrokeStyle(lineWidth: thick + 6, lineCap: .round, lineJoin: .round))
                ctx.stroke(walls, with: .color(P.wall), style: style)
            }
            Actor(minotaur: true, size: tile * 0.66).position(center(2, 1))
            Actor(minotaur: false, size: tile * 0.5).position(center(0, 2))
        }
        .frame(width: S, height: S)
    }
}

@MainActor func render() {
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = 1
    guard let cg = renderer.cgImage else {
        fatalError("render failed")
    }

    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("PNG encoding failed")
    }

    do {
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    } catch {
        fatalError("Couldn't write the icon: \(error)")
    }
}

@main struct Main { @MainActor static func main() {
    render()
} }
