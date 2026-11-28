//
//  MapScene.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import RealityKit
import SwiftUI
import VoxelBoard

/// A biome map to show: its size and levels, and where its chunks come
/// from (a saved map folder, or a map built in memory).
public struct MapSource: Sendable {
    public var id: String
    /// Tiles.
    public var width: Int
    public var height: Int
    public var atmosphere: Atmosphere
    public var levels: [MapLevel]
    public var chunkCount: Int
    public var chunk: @Sendable (Int) -> VoxelBoard?

    public init(header: VoxelMapHeader, folder: URL) {
        self.id = header.id
        self.width = header.width
        self.height = header.height
        self.atmosphere = header.atmosphere
        self.levels = header.levels
        self.chunkCount = header.chunkCount
        self.chunk = { try? VoxelMapFile.readChunk($0, in: folder) }
    }

    public init(map: VoxelMap) {
        self.id = map.id
        self.width = map.width
        self.height = map.height
        self.atmosphere = map.atmosphere
        self.levels = map.levels
        self.chunkCount = map.chunks.count
        let chunks = map.chunks
        self.chunk = { chunks.indices.contains($0) ? chunks[$0] : nil }
    }
}

/// How a vertically scrolling map sits on screen. The map's width fills the
/// view; scrolling moves the camera south. Pure math, shared by the scene
/// (camera) and the SwiftUI overlay (where levels are on screen).
public struct MapFraming: Equatable, Sendable {
    /// View size, points.
    public var viewWidth: Double
    public var viewHeight: Double
    /// Map size, tiles.
    public var mapWidth: Double
    public var mapHeight: Double
    /// Room above the map's first row, points (under the header).
    public var topInset: Double

    public static let pitch = VoxelFraming.pitchDegrees * .pi / 180

    public init(viewWidth: Double, viewHeight: Double, mapWidth: Double, mapHeight: Double, topInset: Double = 0) {
        self.viewWidth = max(viewWidth, 1)
        self.viewHeight = max(viewHeight, 1)
        self.mapWidth = max(mapWidth, 1)
        self.mapHeight = mapHeight
        self.topInset = topInset
    }

    /// Points per tile across.
    public var pointsPerTile: Double {
        viewWidth / mapWidth
    }

    /// Points per tile down the screen, for a point on the floor.
    public var rowPoints: Double {
        pointsPerTile * sin(Self.pitch)
    }

    /// The scrolling content's height, points.
    public var contentHeight: Double {
        max(viewHeight, topInset + mapHeight * rowPoints)
    }

    /// Where a floor point (tiles) is in the scrolling content, points.
    public func contentPoint(x: Double, z: Double) -> CGPoint {
        CGPoint(x: x * pointsPerTile, y: topInset + z * rowPoints)
    }

    /// The map z (tiles) at the middle of the screen for a scroll offset.
    public func centerZ(offset: Double) -> Double {
        (offset + viewHeight / 2 - topInset) / rowPoints
    }

    /// The scroll offset that puts map z (tiles) in the middle of the screen.
    public func offset(centering z: Double) -> Double {
        min(max(0, topInset + z * rowPoints - viewHeight / 2), max(0, contentHeight - viewHeight))
    }

    /// The camera's half width, world units (tiles): the map fills the width.
    var halfWidth: Double {
        mapWidth / 2
    }

    /// The map z range (tiles) on screen, padded for tall props.
    func visibleRows(offset: Double) -> ClosedRange<Double> {
        let center = centerZ(offset: offset)
        let half = viewHeight / 2 / rowPoints
        return (center - half - 2) ... (center + half + 4)
    }
}

/// The RealityKit side of a map: chunks meshed off the main thread as they
/// scroll into view, their ambient motion, and the camera.
@MainActor
public final class MapSceneController {
    public let root = Entity()
    private let camera = Entity()
    private let backdrop: ModelEntity
    private var mapRoot = Entity()
    private var source: MapSource?
    private var framing: MapFraming?
    private var offset: Double = 0
    private var requested = Set<Int>()
    private var ambient: [any AmbientAnimator] = []
    private var time: Double = 0
    private var generation = 0

    public init() {
        camera.components.set(OrthographicCameraComponent())
        root.addChild(camera)
        self.backdrop = ModelEntity(mesh: .generatePlane(width: 2000, depth: 2000), materials: [UnlitMaterial(color: .black)])
        backdrop.position = SIMD3(0, -3, 0)
        root.addChild(backdrop)
    }

    public func load(_ source: MapSource) {
        guard source.id != self.source?.id else {
            return
        }

        generation += 1
        mapRoot.removeFromParent()
        mapRoot = Entity()
        // Voxels to tiles: x east, z south, the floor at y = 0.
        let scale = 1 / Float(VoxelScale.tile)
        mapRoot.scale = SIMD3(repeating: scale)
        mapRoot.position = SIMD3(0, -Float(VoxelScale.floorY) * scale, 0)
        root.addChild(mapRoot)
        self.source = source
        requested = []
        ambient = []
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: UIColor(display: source.atmosphere.background))
        backdrop.model?.materials = [material]
        backdrop.position = SIMD3(Float(source.width) / 2, -3, Float(source.height) / 2)
        refresh()
    }

    public func setFraming(_ framing: MapFraming, offset: Double) {
        self.framing = framing
        self.offset = offset
        refresh()
    }

    public func update(deltaTime: Double) {
        time += deltaTime
        for animator in ambient {
            animator.update(time: time)
        }
    }

    private func refresh() {
        guard let framing, let source else {
            return
        }

        var component = OrthographicCameraComponent()
        component.scaleDirection = .horizontal
        component.scale = Float(framing.halfWidth)
        component.near = 0.1
        component.far = 400
        camera.components.set(component)

        let pitch = Float(MapFraming.pitch)
        // The middle of the screen shows the floor at centerZ, which the
        // camera looks at from the south.
        let target = SIMD3(Float(framing.mapWidth) / 2, 0, Float(framing.centerZ(offset: offset)))
        let eye = target + SIMD3(0, sin(pitch), cos(pitch)) * 120
        camera.look(at: target, from: eye, relativeTo: nil)

        // Mesh the chunks on screen (and one either side).
        let rows = framing.visibleRows(offset: offset)
        let chunkTiles = Double(MapBoardBuilder.chunkTiles)
        let first = max(0, Int((rows.lowerBound / chunkTiles).rounded(.down)) - 1)
        let last = min(source.chunkCount - 1, Int((rows.upperBound / chunkTiles).rounded(.down)) + 1)
        guard first <= last else {
            return
        }

        for index in first ... last where !requested.contains(index) {
            requested.insert(index)
            let generation = generation
            let chunk = source.chunk
            Task {
                let prepared = await Task.detached(priority: .userInitiated) { chunk(index).map(PreparedBoard.init) }.value
                guard generation == self.generation, let prepared else {
                    return
                }

                self.install(prepared)
            }
        }
    }

    private func install(_ prepared: PreparedBoard) {
        let board = prepared.board
        if let entity = VoxelRender.entity(prepared.mesh) {
            mapRoot.addChild(entity)
        }
        var pivots: [Int: Entity] = [:]
        for (index, piece) in board.pieces.enumerated() {
            let pivot = Entity()
            pivot.position = piece.pivot
            if let model = VoxelRender.entity(prepared.pieceMeshes[index]) {
                model.position = -piece.pivot
                pivot.addChild(model)
            }
            mapRoot.addChild(pivot)
            pivots[index] = pivot
        }
        for effect in board.effects {
            if let animator = AmbientAnimatorRegistry.make(effect, pivot: effect.piece.flatMap { pivots[$0] }, layer: mapRoot) {
                ambient.append(animator)
            }
        }
    }
}

/// A scrolling biome map: the voxel world behind, a native vertical scroll
/// view in front carrying `overlay` (laid out in content points with
/// ``MapFraming/contentPoint(x:z:)``).
public struct MapSceneView<Overlay: View>: View {
    let source: MapSource
    let topInset: Double
    /// The map row (tiles) to show in the middle when the view appears.
    let initialRow: Double
    let overlay: (MapFraming) -> Overlay

    @State private var controller = MapSceneController()
    @State private var subscription: EventSubscription?
    @State private var postControl = VoxelPostControl()
    @State private var size = CGSize(width: 1, height: 1)
    @State private var offset: Double = 0
    @State private var position = ScrollPosition(edge: .top)
    @State private var didScrollToStart = false

    public init(source: MapSource, topInset: Double = 0, initialRow: Double = 0, @ViewBuilder overlay: @escaping (MapFraming) -> Overlay) {
        self.source = source
        self.topInset = topInset
        self.initialRow = initialRow
        self.overlay = overlay
    }

    private var framing: MapFraming {
        MapFraming(viewWidth: size.width, viewHeight: size.height, mapWidth: Double(source.width), mapHeight: Double(source.height), topInset: topInset)
    }

    public var body: some View {
        ZStack {
            RealityView { content in
                content.camera = .virtual
                content.renderingEffects.customPostProcessing = .effect(VoxelPostEffect(control: postControl))
                content.add(controller.root)
                let controller = controller
                subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                    let delta = event.deltaTime
                    MainActor.assumeIsolated {
                        controller.update(deltaTime: delta)
                    }
                }
            }
            .allowsHitTesting(false)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                size = newSize
                controller.setFraming(framing, offset: offset)
                if !didScrollToStart, newSize.height > 1 {
                    didScrollToStart = true
                    let start = framing.offset(centering: initialRow)
                    position.scrollTo(y: start)
                    offset = start
                    controller.setFraming(framing, offset: start)
                }
            }

            ScrollView(.vertical) {
                overlay(framing)
                    .frame(width: size.width, height: framing.contentHeight, alignment: .topLeading)
            }
            .scrollPosition($position)
            .scrollIndicators(.hidden)
            // Raw offset: the scroll view fills the screen, so content y
            // minus this is the point's y on screen.
            .onScrollGeometryChange(for: Double.self) { geometry in
                geometry.contentOffset.y
            } action: { _, newOffset in
                offset = newOffset
                controller.setFraming(framing, offset: newOffset)
            }
        }
        .ignoresSafeArea()
        .background(Color(uiColor: UIColor(display: source.atmosphere.background)).ignoresSafeArea())
        .onAppear {
            controller.load(source)
            postControl.style = VoxelPostStyle(atmosphere: source.atmosphere, fadeTop: 0.12, fadeBottom: 0.06)
        }
    }
}
