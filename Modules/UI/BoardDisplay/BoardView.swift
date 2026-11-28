//
//  BoardView.swift
//  Copyright © 2026 Theseus.
//

import LevelModel
import SwiftUI

/// One animated turn: the tiles each actor passes through, start to end.
/// Bump `token` to play it.
public struct BoardMotion: Equatable, Sendable {
    public var token: Int
    public var theseus: [Tile]
    public var minotaur: [Tile]

    public init(token: Int, theseus: [Tile], minotaur: [Tile]) {
        self.token = token
        self.theseus = theseus
        self.minotaur = minotaur
    }
}

/// Edit callbacks. Absent for read-only boards.
public struct BoardInteraction {
    public var onTap: (BoardHit) -> Void
    public var onHover: (BoardHit?) -> Void
    /// Called with each hit while dragging, then once with `nil` at the end.
    public var onDrag: (BoardHit?) -> Void
    /// Report clicks near an interior grid corner as `.corner` hits.
    public var hitsCorners: Bool

    public init(
        onTap: @escaping (BoardHit) -> Void,
        onHover: @escaping (BoardHit?) -> Void = { _ in },
        onDrag: @escaping (BoardHit?) -> Void = { _ in },
        hitsCorners: Bool = false,
    ) {
        self.onTap = onTap
        self.onHover = onHover
        self.onDrag = onDrag
        self.hitsCorners = hitsCorners
    }
}

/// The board, drawn from a ``BoardSnapshot``. Static when `motion` is nil;
/// otherwise each new motion token animates Theseus's hop and then the
/// Minotaur's steps.
public struct BoardView: View {
    let snapshot: BoardSnapshot
    let motion: BoardMotion?
    let highlight: BoardHit?
    let strokeEdges: [BoardEdge]
    let strokeAddsWalls: Bool
    let interaction: BoardInteraction?

    public init(
        snapshot: BoardSnapshot,
        motion: BoardMotion? = nil,
        highlight: BoardHit? = nil,
        strokeEdges: [BoardEdge] = [],
        strokeAddsWalls: Bool = true,
        interaction: BoardInteraction? = nil,
    ) {
        self.snapshot = snapshot
        self.motion = motion
        self.highlight = highlight
        self.strokeEdges = strokeEdges
        self.strokeAddsWalls = strokeAddsWalls
        self.interaction = interaction
    }

    public var body: some View {
        GeometryReader { proxy in
            let geometry = BoardGeometry(size: proxy.size, columns: snapshot.width, rows: snapshot.height)
            ZStack(alignment: .topLeading) {
                BoardCanvas(snapshot: snapshot, highlight: highlight, strokeEdges: strokeEdges, strokeAddsWalls: strokeAddsWalls)
                if let minotaur = snapshot.minotaur {
                    AnimatedActor(
                        kind: .minotaur,
                        geometry: geometry,
                        tile: minotaur,
                        waypoints: motion?.minotaur ?? [],
                        delay: (motion?.theseus.count ?? 0) > 1 ? Self.hopDuration : 0,
                        token: motion?.token ?? 0,
                        isPinned: snapshot.isMinotaurPinned,
                    )
                }
                if let theseus = snapshot.theseus {
                    AnimatedActor(
                        kind: .theseus,
                        geometry: geometry,
                        tile: theseus,
                        waypoints: motion?.theseus ?? [],
                        delay: 0,
                        token: motion?.token ?? 0,
                        isPinned: false,
                        isPetrified: snapshot.outcome == .petrified,
                    )
                    .opacity(snapshot.outcome == .captured || snapshot.outcome == .impaled ? 0.45 : 1)
                }
            }
            .contentShape(.rect)
            .modifier(BoardInteractionModifier(geometry: geometry, interaction: interaction))
        }
        .aspectRatio(CGFloat(snapshot.width + 1) / CGFloat(snapshot.height + 1), contentMode: .fit)
    }

    static let hopDuration: Double = 0.16
    static let stepDuration: Double = 0.14
}

/// Adds tap, hover and drag handling when the board is editable.
private struct BoardInteractionModifier: ViewModifier {
    let geometry: BoardGeometry
    let interaction: BoardInteraction?

    func body(content: Content) -> some View {
        if let interaction {
            content
                .onContinuousHover { phase in
                    switch phase {
                    case let .active(location): interaction.onHover(geometry.hit(location, corners: interaction.hitsCorners))
                    case .ended: interaction.onHover(nil)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            if let hit = geometry.hit(value.location) {
                                interaction.onDrag(hit)
                            }
                        }
                        .onEnded { _ in interaction.onDrag(nil) },
                )
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { value in
                        if let hit = geometry.hit(value.location, corners: interaction.hitsCorners) {
                            interaction.onTap(hit)
                        }
                    },
                )
        } else {
            content
        }
    }
}

/// The pose an actor animates through.
private struct ActorPose {
    var offset: CGSize = .zero
    var lift: CGFloat = 0
}

/// An actor placed on its tile, replaying its waypoints whenever `token`
/// changes.
private struct AnimatedActor: View {
    let kind: ActorView.Kind
    let geometry: BoardGeometry
    let tile: Tile
    let waypoints: [Tile]
    let delay: Double
    let token: Int
    let isPinned: Bool
    var isPetrified = false

    var body: some View {
        let rect = geometry.rect(tile)
        let offsets = waypointOffsets()
        Color.clear
            .frame(width: geometry.tileSize, height: geometry.tileSize)
            .keyframeAnimator(initialValue: ActorPose(), trigger: token) { _, pose in
                ActorView(kind: kind, tileSize: geometry.tileSize, lift: pose.lift, isPinned: isPinned, isPetrified: isPetrified)
                    .id(isPetrified)
                    .offset(pose.offset)
            } keyframes: { _ in
                KeyframeTrack(\.offset) {
                    MoveKeyframe(offsets[0])
                    LinearKeyframe(offsets[0], duration: max(delay, 0.001))
                    CubicKeyframe(offsets[1], duration: segmentDuration)
                    CubicKeyframe(offsets[2], duration: offsets[2] == offsets[1] ? 0.001 : segmentDuration)
                }
                KeyframeTrack(\.lift) {
                    MoveKeyframe(0)
                    LinearKeyframe(0, duration: max(delay, 0.001))
                    CubicKeyframe(hasMotion ? 1 : 0, duration: segmentDuration / 2)
                    CubicKeyframe(0, duration: segmentDuration / 2)
                    CubicKeyframe(offsets[2] == offsets[1] ? 0 : 0.6, duration: segmentDuration / 2)
                    CubicKeyframe(0, duration: segmentDuration / 2)
                }
            }
            .position(x: rect.midX, y: rect.midY)
    }

    private var hasMotion: Bool {
        waypoints.count > 1 && Set(waypoints).count > 1
    }

    private var segmentDuration: Double {
        kind == .theseus ? BoardView.hopDuration : BoardView.stepDuration
    }

    /// Three offsets from the final tile: start, middle, end (padded).
    private func waypointOffsets() -> [CGSize] {
        let end = geometry.center(tile)
        var points = waypoints.isEmpty ? [tile] : waypoints
        while points.count < 3 {
            points.append(points.last ?? tile)
        }
        return points.prefix(3).map { waypoint in
            let center = geometry.center(waypoint)
            return CGSize(width: center.x - end.x, height: center.y - end.y)
        }
    }
}
