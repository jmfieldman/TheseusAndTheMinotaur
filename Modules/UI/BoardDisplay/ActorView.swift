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

    public init(kind: Kind, tileSize: CGFloat, lift: CGFloat = 0, isPinned: Bool = false) {
        self.kind = kind
        self.tileSize = tileSize
        self.lift = lift
        self.isPinned = isPinned
    }

    private var bodySize: CGFloat {
        tileSize * (kind == .theseus ? 0.48 : 0.66)
    }

    private var topColor: Color {
        kind == .theseus ? BoardPalette.theseusTop : BoardPalette.minotaurTop
    }

    private var sideColor: Color {
        kind == .theseus ? BoardPalette.theseusSide : BoardPalette.minotaurSide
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
                eyes(size: size)
                    .offset(y: size * 0.36)
                if kind == .minotaur {
                    horns(size: size)
                        .offset(y: -size * 0.16)
                }
            }
            .frame(width: size, height: size + band)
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
        .frame(width: tileSize, height: tileSize)
        .accessibilityLabel(kind == .theseus ? "Theseus" : "Minotaur")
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
