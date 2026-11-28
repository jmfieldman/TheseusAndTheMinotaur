//
//  ActorView.swift
//  Copyright © 2026 Theseus.
//

import SwiftUI

/// Theseus or the Minotaur, drawn as a chunky cube seen from above: a light
/// top face, a darker front band, a soft contact shadow, eyes, and (for the
/// Minotaur) white horns.
public struct ActorView: View {
    public enum Kind: Sendable {
        case theseus
        case minotaur
    }

    let kind: Kind
    let tileSize: CGFloat
    /// 0 at rest, 1 at the top of a hop.
    let lift: CGFloat
    let isPinned: Bool
    /// Turned to stone by Medusa: grey, cracked, and crumbling.
    let isPetrified: Bool
    @State private var crumbled = false

    /// Nonisolated so `keyframeAnimator` content closures can build it.
    public nonisolated init(kind: Kind, tileSize: CGFloat, lift: CGFloat = 0, isPinned: Bool = false, isPetrified: Bool = false) {
        self.kind = kind
        self.tileSize = tileSize
        self.lift = lift
        self.isPinned = isPinned
        self.isPetrified = isPetrified
    }

    private var bodySize: CGFloat {
        tileSize * (kind == .theseus ? 0.48 : 0.66)
    }

    private var topColor: Color {
        isPetrified ? BoardPalette.stoneTop : kind == .theseus ? BoardPalette.theseusTop : BoardPalette.minotaurTop
    }

    private var sideColor: Color {
        isPetrified ? BoardPalette.stoneSide : kind == .theseus ? BoardPalette.theseusSide : BoardPalette.minotaurSide
    }

    public var body: some View {
        let size = bodySize
        let band = size * 0.24
        let corner = size * 0.18
        let hop = lift * tileSize * 0.28
        ZStack {
            // Contact shadow: shrinks and fades as the actor lifts.
            Ellipse()
                .fill(BoardPalette.actorShadow.opacity(0.9 - lift * 0.5))
                .frame(width: size * (1.05 - lift * 0.2), height: size * 0.42)
                .offset(y: size * 0.42)
                .blur(radius: size * 0.06)

            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: corner)
                    .fill(sideColor)
                    .frame(width: size, height: size + band)
                RoundedRectangle(cornerRadius: corner)
                    .fill(LinearGradient(colors: [topColor.opacity(0.92), topColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size, height: size)
                    .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.white.opacity(0.25), lineWidth: max(1, size * 0.03)))
                if isPetrified {
                    cracks(size: size)
                } else {
                    eyes(size: size)
                        .offset(y: size * 0.36)
                }
                if kind == .minotaur {
                    horns(size: size)
                        .offset(y: -size * 0.16)
                }
            }
            .frame(width: size, height: size + band)
            // Crumbling: the stone body sinks and squashes into rubble.
            .scaleEffect(x: crumbled ? 1.08 : 1, y: crumbled ? 0.45 : 1, anchor: .bottom)
            .opacity(crumbled ? 0.85 : 1)
            .offset(y: -band / 2 - hop)
            .overlay(alignment: .topTrailing) {
                if isPinned {
                    Circle()
                        .fill(BoardPalette.lockBrass)
                        .frame(width: size * 0.26, height: size * 0.26)
                        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                        .offset(x: size * 0.08, y: -band / 2 - hop - size * 0.08)
                }
            }
        }
        .overlay {
            if isPetrified {
                rubble(size: size)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .onAppear {
            guard isPetrified else {
                return
            }

            withAnimation(.easeIn(duration: 0.7).delay(0.25)) {
                crumbled = true
            }
        }
        .accessibilityLabel(isPetrified ? "Theseus, turned to stone" : kind == .theseus ? "Theseus" : "Minotaur")
    }

    /// Dark fracture lines across the stone body.
    private func cracks(size: CGFloat) -> some View {
        Path { path in
            path.move(to: CGPoint(x: size * 0.2, y: size * 0.1))
            path.addLine(to: CGPoint(x: size * 0.42, y: size * 0.38))
            path.addLine(to: CGPoint(x: size * 0.34, y: size * 0.62))
            path.addLine(to: CGPoint(x: size * 0.55, y: size * 0.92))
            path.move(to: CGPoint(x: size * 0.42, y: size * 0.38))
            path.addLine(to: CGPoint(x: size * 0.72, y: size * 0.3))
            path.addLine(to: CGPoint(x: size * 0.86, y: size * 0.52))
            path.move(to: CGPoint(x: size * 0.66, y: size * 0.7))
            path.addLine(to: CGPoint(x: size * 0.8, y: size * 0.86))
        }
        .stroke(Color.black.opacity(0.45), style: StrokeStyle(lineWidth: max(1, size * 0.035), lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
    }

    /// Stone chips that tumble out as he crumbles.
    private func rubble(size: CGFloat) -> some View {
        let chips: [(x: CGFloat, y: CGFloat, scale: CGFloat)] = [
            (-0.55, 0.5, 0.16), (-0.3, 0.62, 0.12), (0.05, 0.66, 0.18), (0.35, 0.6, 0.13), (0.58, 0.48, 0.15), (-0.12, 0.42, 0.1),
        ]
        return ZStack {
            ForEach(chips.indices, id: \.self) { index in
                let chip = chips[index]
                RoundedRectangle(cornerRadius: size * 0.02)
                    .fill(index.isMultiple(of: 2) ? BoardPalette.stoneTop : BoardPalette.stoneSide)
                    .frame(width: size * chip.scale, height: size * chip.scale)
                    .rotationEffect(.degrees(crumbled ? Double(index * 47 % 90) : 0))
                    .offset(x: crumbled ? size * chip.x : size * chip.x * 0.2, y: crumbled ? size * chip.y : size * 0.1)
                    .opacity(crumbled ? 1 : 0)
            }
        }
    }

    private func eyes(size: CGFloat) -> some View {
        HStack(spacing: size * 0.2) {
            ForEach(0 ..< 2, id: \.self) { _ in
                Capsule()
                    .fill(.white)
                    .frame(width: size * 0.13, height: size * 0.17)
                    .overlay(Circle().fill(Color.black.opacity(0.8)).frame(width: size * 0.07).offset(y: size * 0.02))
            }
        }
    }

    private func horns(size: CGFloat) -> some View {
        HStack(spacing: size * 0.52) {
            ForEach(0 ..< 2, id: \.self) { index in
                HornShape()
                    .fill(BoardPalette.horn)
                    .frame(width: size * 0.18, height: size * 0.26)
                    .scaleEffect(x: index == 0 ? -1 : 1)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            }
        }
    }
}

private struct HornShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.minY + rect.height * 0.2))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.maxX * 0.85, y: rect.midY))
        path.closeSubpath()
        return path
    }
}
