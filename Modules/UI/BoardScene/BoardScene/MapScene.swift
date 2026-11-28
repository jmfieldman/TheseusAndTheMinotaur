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

    /// At least this many rows of map show at once (a wide screen would
    /// otherwise zoom right in): the map fills the width of a portrait
    /// screen, and is centered with sky either side on a landscape TV.
    public static let minimumRows = 18.0

    /// Points per tile.
    public var pointsPerTile: Double {
        min(viewWidth / mapWidth, viewHeight / Self.minimumRows)
    }

    /// The map's left edge on screen, points.
    var leftInset: Double {
        (viewWidth - mapWidth * pointsPerTile) / 2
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
        CGPoint(x: leftInset + x * pointsPerTile, y: topInset + z * rowPoints)
    }

    /// The map z (tiles) at the middle of the screen for a scroll offset.
    public func centerZ(offset: Double) -> Double {
        (offset + viewHeight / 2 - topInset) / rowPoints
    }

    /// The scroll offset that puts map z (tiles) in the middle of the screen.
    public func offset(centering z: Double) -> Double {
        min(max(0, topInset + z * rowPoints - viewHeight / 2), max(0, contentHeight - viewHeight))
    }

    /// The camera's half width, world units (tiles).
    var halfWidth: Double {
        viewWidth / (2 * pointsPerTile)
    }

    /// The map z range (tiles) on screen, padded for tall props.
    func visibleRows(offset: Double) -> ClosedRange<Double> {
        let center = centerZ(offset: offset)
        let half = viewHeight / 2 / rowPoints
        return (center - half - 2) ... (center + half + 4)
    }
}

/// A camera move on a map, tagged so the caller can tell when it ends.
public struct MapCommand: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// From the scrolling view down to a level at play zoom.
        case zoomIn(String)
        /// From a level at play zoom back out to the scrolling view.
        case zoomOut(String)
        /// At play zoom from one level to another (after a win).
        case travel(from: String, to: String)
        /// Straight to a level at play zoom, no animation (resuming into it).
        case snap(String)
    }

    public let token: Int
    public let kind: Kind

    public init(token: Int, kind: Kind) {
        self.token = token
        self.kind = kind
    }
}

/// What the map camera shows: the floor point at the middle of the screen
/// (tiles) and the half width in view (tiles).
struct MapCamera: Equatable {
    var x: Double
    var z: Double
    var halfWidth: Double

    /// Part way from `a` to `b`: position eased, width in log space, with
    /// the view widening mid-flight on long moves (van Wijk & Nuij style).
    static func between(_ a: MapCamera, _ b: MapCamera, _ t: Double, lift: Double) -> MapCamera {
        let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        let width = exp(log(a.halfWidth) + (log(b.halfWidth) - log(a.halfWidth)) * e) * (1 + lift * sin(.pi * t))
        return MapCamera(x: a.x + (b.x - a.x) * e, z: a.z + (b.z - a.z) * e, halfWidth: width)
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
    /// Installed chunks: their entities (under one root) and animators.
    private var chunks: [Int: (root: Entity, ambient: [any AmbientAnimator])] = [:]
    /// The chunks the current view needs.
    private var wanted: ClosedRange<Int>?
    /// Called once per map when every chunk on screen is drawn.
    public var onReady: (() -> Void)?
    private var isReady = false
    private var time: Double = 0
    private var generation = 0
    /// Held at a level (play zoom) instead of following the scroll.
    private var held: MapCamera?
    /// The level held at, if any.
    private var heldLevel: String?
    /// The level a move is heading to, if any.
    private var movingTo: String?
    /// The level screens' own framings.
    private var levelFramings: [String: BoardFraming] = [:]
    private var move: (from: MapCamera, to: MapCamera?, lift: Double, elapsed: Double, duration: Double, done: @MainActor () -> Void)?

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
        mapRoot.isEnabled = !isPaused
        self.source = source
        requested = []
        chunks = [:]
        isReady = false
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

    /// Stops drawing the map (a level covers it): its entities are
    /// disabled, so the GPU only draws the level.
    public var isPaused = false {
        didSet {
            mapRoot.isEnabled = !isPaused
            backdrop.isEnabled = !isPaused
        }
    }

    public func update(deltaTime rawDelta: Double) {
        guard !isPaused else {
            return
        }

        let deltaTime = min(rawDelta, 1.0 / 30)
        time += deltaTime
        for chunk in chunks.values {
            for animator in chunk.ambient {
                animator.update(time: time)
            }
        }
        if var move {
            move.elapsed += deltaTime
            self.move = move
            if move.elapsed >= move.duration {
                self.move = nil
                held = move.to
                heldLevel = move.to == nil ? nil : movingTo
                movingTo = nil
                refresh()
                move.done()
            } else {
                refresh()
            }
        }
    }

    /// The camera following the scroll view.
    private var scrollCamera: MapCamera? {
        framing.map { MapCamera(x: $0.mapWidth / 2, z: $0.centerZ(offset: offset), halfWidth: $0.halfWidth) }
    }

    /// The level screens report their real framing once laid out; a move
    /// under way (or a hold) at that level adjusts to it.
    public func setLevelFramings(_ framings: [String: BoardFraming]) {
        levelFramings = framings
        if let id = movingTo, var move, move.to != nil, let target = level(id).flatMap(playCamera) {
            move.to = target
            self.move = move
        } else if move == nil, let id = heldLevel, let target = level(id).flatMap(playCamera), target != held {
            // Already there: ease onto the exact framing.
            move = (held ?? target, target, 0, 0, 0.2, {})
            movingTo = id
        }
    }

    /// The camera the level screen uses for `level`: its reported framing,
    /// else an estimate (board fills the width with a tile beside it, its
    /// center a little above the middle of the screen, `VoxelFraming`).
    private func playCamera(_ level: MapLevel) -> MapCamera? {
        if let f = levelFramings[level.id] {
            return MapCamera(x: Double(level.x) + f.x, z: Double(level.y) + f.z, halfWidth: f.halfWidth)
        }

        guard let framing else {
            return nil
        }

        let aspect = framing.viewHeight / framing.viewWidth
        // The level screen's band: small HUD on a landscape TV.
        let band = aspect < 1 ? VoxelFraming.landscapeBand : VoxelFraming.boardBand
        let halfWidth = VoxelFraming.viewWidth(width: level.width, height: level.height, aspect: aspect, band: band) / 2
        // Screen points per tile at that zoom, and the shift that puts the
        // board's center at `boardCenter` from the top.
        let points = framing.viewWidth / (2 * halfWidth)
        let shift = (0.5 - VoxelFraming.boardCenter) * framing.viewHeight / (points * sin(MapFraming.pitch))
        return MapCamera(x: Double(level.x) + Double(level.width) / 2, z: Double(level.y) + Double(level.height) / 2 + shift, halfWidth: halfWidth)
    }

    private func level(_ id: String) -> MapLevel? {
        source?.levels.first { $0.id == id }
    }

    private var shown: MapCamera? {
        if let move {
            let t = min(1, move.elapsed / max(move.duration, 0.001))
            return move.to.flatMap { to in MapCamera.between(move.from, to, t, lift: move.lift) } ?? scrollCamera.map { MapCamera.between(move.from, $0, t, lift: 0) }
        }
        return held ?? scrollCamera
    }

    /// Whether the camera follows the scroll view (markers line up).
    public var isFollowingScroll: Bool {
        move == nil && held == nil
    }

    /// Runs a camera move; `done` is called when it ends.
    public func run(_ command: MapCommand, done: @escaping @MainActor () -> Void) {
        switch command.kind {
        case let .zoomIn(id):
            guard let from = shown, let to = level(id).flatMap(playCamera) else {
                return done()
            }

            move = (from, to, 0, 0, 0.75, done)
            movingTo = id

        case let .zoomOut(id):
            // Start from the level at play zoom (the level screen just left).
            guard let from = level(id).flatMap(playCamera) else {
                held = nil
                refresh()
                return done()
            }

            held = nil
            heldLevel = nil
            movingTo = nil
            move = (from, nil, 0, 0, 0.7, done)

        case let .snap(id):
            held = level(id).flatMap(playCamera) ?? held
            heldLevel = id
            refresh()
            return done()

        case let .travel(fromID, toID):
            guard let from = held ?? level(fromID).flatMap(playCamera), let to = level(toID).flatMap(playCamera) else {
                return done()
            }

            let distance = hypot(to.x - from.x, to.z - from.z)
            move = (from, to, min(1.2, distance / (4 * from.halfWidth)), 0, 0.6 + min(1.0, distance / 25), done)
            movingTo = toID
        }
        refresh()
    }

    private func refresh() {
        guard let framing, let source, let shot = shown else {
            return
        }

        var component = OrthographicCameraComponent()
        component.scaleDirection = .horizontal
        component.scale = Float(shot.halfWidth)
        component.near = 0.1
        component.far = 400
        camera.components.set(component)

        let pitch = Float(MapFraming.pitch)
        // The middle of the screen shows the floor at (x, z), which the
        // camera looks at from the south.
        let target = SIMD3(Float(shot.x), 0, Float(shot.z))
        let eye = target + SIMD3(0, sin(pitch), cos(pitch)) * 120
        camera.look(at: target, from: eye, relativeTo: nil)

        // Mesh the chunks on screen (and one either side).
        let rowPoints = framing.viewWidth / (2 * shot.halfWidth) * sin(MapFraming.pitch)
        let half = framing.viewHeight / 2 / rowPoints
        let rows = (shot.z - half - 2) ... (shot.z + half + 4)
        let chunkTiles = Double(MapBoardBuilder.chunkTiles)
        let first = max(0, Int((rows.lowerBound / chunkTiles).rounded(.down)) - 1)
        let last = min(source.chunkCount - 1, Int((rows.upperBound / chunkTiles).rounded(.down)) + 1)
        guard first <= last else {
            return
        }

        wanted = first ... last
        // Drop chunks well off screen; they mesh again if they come back.
        for index in Array(chunks.keys) where index < first - 2 || index > last + 2 {
            chunks.removeValue(forKey: index)?.root.removeFromParent()
            requested.remove(index)
        }
        for index in first ... last where !requested.contains(index) {
            requested.insert(index)
            let generation = generation
            let chunk = source.chunk
            Task {
                let prepared = await Task.detached(priority: .userInitiated) { chunk(index).map(PreparedBoard.init) }.value
                guard generation == self.generation, self.requested.contains(index), let prepared else {
                    return
                }

                self.install(prepared, index: index)
            }
        }
        checkReady()
    }

    /// Calls `onReady` the first time every chunk on screen is drawn.
    private func checkReady() {
        guard !isReady, let wanted else {
            return
        }

        if wanted.allSatisfy({ chunks[$0] != nil }) {
            isReady = true
            onReady?()
        }
    }

    private func install(_ prepared: PreparedBoard, index: Int) {
        let board = prepared.board
        let chunkRoot = Entity()
        mapRoot.addChild(chunkRoot)
        var ambient: [any AmbientAnimator] = []
        defer {
            chunks[index] = (chunkRoot, ambient)
            checkReady()
        }
        if let entity = VoxelRender.entity(prepared.mesh) {
            chunkRoot.addChild(entity)
        }
        var pivots: [Int: Entity] = [:]
        for (pieceIndex, piece) in board.pieces.enumerated() {
            let pivot = Entity()
            pivot.position = piece.pivot
            if let model = VoxelRender.entity(prepared.pieceMeshes[pieceIndex]) {
                model.position = -piece.pivot
                pivot.addChild(model)
            }
            chunkRoot.addChild(pivot)
            pivots[pieceIndex] = pivot
        }
        for effect in board.effects {
            if let animator = AmbientAnimatorRegistry.make(effect, pivot: effect.piece.flatMap { pivots[$0] }, layer: chunkRoot) {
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
    let command: MapCommand?
    let levelFramings: [String: BoardFraming]
    /// A level covers the map: stop drawing it.
    let isCovered: Bool
    let onCommandFinished: (Int) -> Void
    let overlay: (MapFraming) -> Overlay

    @State private var controller = MapSceneController()
    @State private var subscription: EventSubscription?
    @State private var postControl = VoxelPostControl()
    @State private var size = CGSize(width: 1, height: 1)
    @State private var offset: Double = 0
    @State private var position = ScrollPosition(edge: .top)
    @State private var didScrollToStart = false
    @State private var markersShown = false
    @State private var isDrawn = false
    @State private var ranToken: Int?

    /// - Parameters:
    ///   - command: a camera move to run (zoom into a level, back out, or
    ///     travel between levels); `onCommandFinished` gets its token.
    ///   - levelFramings: the level screens' own camera framings; zooms to a
    ///     level aim at its framing when known.
    public init(source: MapSource, topInset: Double = 0, initialRow: Double = 0, command: MapCommand? = nil, levelFramings: [String: BoardFraming] = [:], isCovered: Bool = false, onCommandFinished: @escaping (Int) -> Void = { _ in }, @ViewBuilder overlay: @escaping (MapFraming) -> Overlay) {
        self.source = source
        self.topInset = topInset
        self.initialRow = initialRow
        self.command = command
        self.levelFramings = levelFramings
        self.isCovered = isCovered
        self.onCommandFinished = onCommandFinished
        self.overlay = overlay
    }

    private func runCommand() {
        guard let command, command.token != ranToken, size.height > 1 else {
            return
        }

        ranToken = command.token
        controller.load(source)
        if case let .zoomOut(id) = command.kind, let level = source.levels.first(where: { $0.id == id }) {
            // Land the zoom with the level in the middle of the scroll view.
            let target = framing.offset(centering: Double(level.y) + Double(level.height) / 2)
            position.scrollTo(y: target)
            offset = target
            controller.setFraming(framing, offset: target)
        }
        withAnimation(.easeOut(duration: 0.15)) {
            markersShown = false
        }
        controller.run(command) {
            if controller.isFollowingScroll, isDrawn {
                withAnimation(.easeIn(duration: 0.25)) {
                    markersShown = true
                }
            }
            onCommandFinished(command.token)
        }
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
                runCommand()
            }

            ScrollView(.vertical) {
                overlay(framing)
                    .frame(width: size.width, height: framing.contentHeight, alignment: .topLeading)
                    .opacity(markersShown ? 1 : 0)
            }
            .scrollDisabled(!markersShown)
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
        .onChange(of: command) {
            runCommand()
        }
        .onChange(of: levelFramings, initial: true) {
            controller.setLevelFramings(levelFramings)
        }
        .onChange(of: isCovered, initial: true) {
            controller.isPaused = isCovered
            postControl.style = isCovered ? nil : VoxelPostStyle(atmosphere: source.atmosphere, fadeTop: 0.12, fadeBottom: 0.06)
        }
        .onAppear {
            controller.onReady = {
                isDrawn = true
                if controller.isFollowingScroll {
                    withAnimation(.easeIn(duration: 0.25)) {
                        markersShown = true
                    }
                }
            }
            controller.load(source)
            postControl.style = isCovered ? nil : VoxelPostStyle(atmosphere: source.atmosphere, fadeTop: 0.12, fadeBottom: 0.06)
        }
    }
}
