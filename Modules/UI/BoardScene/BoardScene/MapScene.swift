//
//  MapScene.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import GameRules
import LevelModel
import RealityKit
import SwiftUI
import VoxelBoard

/// A map to show: the climb's zone segments stacked top to bottom (or a
/// single map), their levels, and where their chunks come from (saved map
/// folders, or maps built in memory).
public struct MapSource: Sendable {
    /// One saved map, placed `top` rows down the whole map.
    public struct Segment: Sendable {
        public var id: String
        /// Tiles from the whole map's top.
        public var top: Int
        public var height: Int
        public var atmosphere: Atmosphere
        /// Rows at the segment's bottom that blend into the segment below.
        public var band: Int
        /// Levels, rows within the segment.
        public var levels: [MapLevel]
        public var chunkCount: Int
        public var chunkTiles: Int
        public var chunk: @Sendable (Int) -> VoxelBoard?
        public var levelPieces: @Sendable (String) -> VoxelBoard?

        public init(header: VoxelMapHeader, folder: URL, top: Int = 0, band: Int = 0) {
            self.id = header.id
            self.top = top
            self.height = header.height
            self.atmosphere = header.atmosphere
            self.band = band
            self.levels = header.levels
            self.chunkCount = header.chunkCount
            self.chunkTiles = header.chunkTiles
            self.chunk = { try? VoxelMapFile.readChunk($0, in: folder) }
            self.levelPieces = { try? VoxelMapFile.readLevelPieces($0, in: folder) }
        }

        public init(map: VoxelMap, top: Int = 0, band: Int = 0) {
            self.id = map.id
            self.top = top
            self.height = map.height
            self.atmosphere = map.atmosphere
            self.band = band
            self.levels = map.levels
            self.chunkCount = map.chunks.count
            self.chunkTiles = MapBoardBuilder.chunkTiles
            let chunks = map.chunks
            self.chunk = { chunks.indices.contains($0) ? chunks[$0] : nil }
            let pieces = map.levelPieces
            self.levelPieces = { pieces[$0] }
        }
    }

    /// A chunk of the whole map: its segment, its index there, and the rows
    /// it covers.
    struct Chunk: Sendable {
        var segment: Int
        var index: Int
        var rows: Range<Int>
    }

    public var id: String
    /// Tiles.
    public var width: Int
    public var height: Int
    public var segments: [Segment]
    /// Every level, rows in the whole map.
    public var levels: [MapLevel]
    let chunks: [Chunk]
    private let levelSegment: [String: Int]

    public init(id: String, width: Int, segments: [Segment]) {
        self.id = id
        self.width = width
        self.segments = segments
        self.height = segments.map { $0.top + $0.height }.max() ?? 0
        var levels: [MapLevel] = []
        var levelSegment: [String: Int] = [:]
        var chunks: [Chunk] = []
        for (s, segment) in segments.enumerated() {
            for level in segment.levels {
                var moved = level
                moved.y += segment.top
                levels.append(moved)
                levelSegment[level.id] = s
            }
            for index in 0 ..< segment.chunkCount {
                let first = segment.top + index * segment.chunkTiles
                chunks.append(Chunk(segment: s, index: index, rows: first ..< min(segment.top + segment.height, first + segment.chunkTiles)))
            }
        }
        self.levels = levels
        self.levelSegment = levelSegment
        self.chunks = chunks
    }

    public init(header: VoxelMapHeader, folder: URL) {
        self.init(id: header.id, width: header.width, segments: [Segment(header: header, folder: folder)])
    }

    public init(map: VoxelMap) {
        self.init(id: map.id, width: map.width, segments: [Segment(map: map)])
    }

    /// The first segment's atmosphere.
    public var atmosphere: Atmosphere {
        segments.first?.atmosphere ?? BiomeCatalog.fallback.atmosphere
    }

    /// A level's moving pieces (``VoxelMap/levelPieces``).
    public func levelPieces(_ id: String) -> VoxelBoard? {
        levelSegment[id].flatMap { segments[$0].levelPieces(id) }
    }

    /// A chunk's voxels (`index` into ``chunks``).
    func chunk(_ index: Int) -> VoxelBoard? {
        let chunk = chunks[index]
        return segments[chunk.segment].chunk(chunk.index)
    }

    /// The sky and light at row `z`: a segment's own, mixed toward the
    /// segment below across its transition band.
    public func atmosphere(at z: Double) -> Atmosphere {
        guard let s = segments.firstIndex(where: { z >= Double($0.top) && z < Double($0.top + $0.height) })
            ?? (z < 0 ? segments.indices.min { segments[$0].top < segments[$1].top } : segments.indices.max { segments[$0].top < segments[$1].top })
        else {
            return atmosphere
        }

        let segment = segments[s]
        let bandTop = Double(segment.top + segment.height - segment.band)
        guard segment.band > 0, z > bandTop, let below = segments.first(where: { $0.top == segment.top + segment.height }) else {
            return segment.atmosphere
        }

        let f = (z - bandTop) / Double(segment.band)
        return Atmosphere.mixed(segment.atmosphere, below.atmosphere, Float(f * f * (3 - 2 * f)))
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
        /// Scroll (browsing) so map row `z` is in the middle of the screen.
        case reveal(Double)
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

/// The level being played on a map: its cue (from the level's game logic),
/// playback speed, and how much of the screen the HUD and controls cover.
public struct MapPlay: Equatable {
    public var levelID: String
    public var cue: BoardCue?
    public var speed: Double
    /// Shares of the view's height covered by the HUD (top) and controls.
    public var top: Double
    public var bottom: Double

    public init(levelID: String, cue: BoardCue?, speed: Double = 1, top: Double, bottom: Double) {
        self.levelID = levelID
        self.cue = cue
        self.speed = speed
        self.top = top
        self.bottom = bottom
    }
}

/// The one RealityKit scene of a biome map: the map's ground in chunks
/// (meshed off the main thread as they scroll into view), a ``LevelLayer``
/// for every level at its place (its moving pieces at rest), the camera,
/// and the level being played. Playing a level adds actors to its layer and
/// holds the camera at the level screen's framing; zooming in and out,
/// panning between levels and scrolling are all moves of the same camera.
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
    /// The sky and light last applied (they follow the camera's row).
    private var shownAtmosphere: Atmosphere?
    /// The post-process (its colors follow the camera's row) and its fades.
    public var postControl: VoxelPostControl?
    public var postFades: (top: Float, bottom: Float) = (0.12, 0.06) {
        didSet {
            if let shownAtmosphere {
                postControl?.style = VoxelPostStyle(atmosphere: shownAtmosphere, fadeTop: postFades.top, fadeBottom: postFades.bottom)
            }
        }
    }

    /// Installed chunks: their entities (under one root) and animators.
    private var chunks: [Int: (root: Entity, ambient: [any AmbientAnimator])] = [:]
    /// The chunks the current view needs.
    private var wanted: Set<Int>?
    /// Called once per map when every chunk on screen is drawn.
    public var onReady: (() -> Void)?
    private var isReady = false
    private var time: Double = 0
    private var generation = 0

    // Levels.
    private var levels: [String: Level] = [:]
    private var layers: [String: LevelLayer] = [:]
    private var loadingLayers = Set<String>()
    private var play: MapPlay?
    private var playedToken: Int?
    /// Called with a cue's token when its choreography finishes.
    public var onCueFinished: ((Int) -> Void)?

    /// Camera.
    /// Held at a level (play zoom) instead of following the scroll.
    private var heldLevel: String? {
        didSet {
            if heldLevel == nil {
                heldCamera = nil
            }
        }
    }

    /// The camera while held, eased toward the level's framing so a late
    /// change (the HUD laying out) glides instead of snapping.
    private var heldCamera: MapCamera?
    /// The HUD and controls' shares of the screen from the last level
    /// played: the best guess for the next zoom.
    private var lastInsets: (top: Double, bottom: Double)?
    private var move: (from: MapCamera, to: MapCamera?, toLevel: String?, lift: Double, elapsed: Double, duration: Double, done: @MainActor () -> Void)?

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
        layers.values.forEach { $0.root.removeFromParent() }
        layers = [:]
        loadingLayers = []
        self.source = source
        requested = []
        chunks = [:]
        isReady = false
        shownAtmosphere = nil
        backdrop.position = SIMD3(Float(source.width) / 2, -3, Float(source.height) / 2)
        loadLayers()
        refresh()
    }

    /// The levels' data (for their moving pieces and rules).
    public func setLevels(_ levels: [String: Level]) {
        guard levels != self.levels else {
            return
        }

        self.levels = levels
        loadLayers()
    }

    public func setFraming(_ framing: MapFraming, offset: Double) {
        self.framing = framing
        self.offset = offset
        refresh()
    }

    // MARK: Levels

    /// Meshes each level's moving pieces off the main thread and places its
    /// layer on the map.
    private func loadLayers() {
        guard let source else {
            return
        }

        for level in source.levels where layers[level.id] == nil && !loadingLayers.contains(level.id) {
            guard let data = levels[level.id] else {
                continue
            }

            loadingLayers.insert(level.id)
            let generation = generation
            let id = level.id
            let stage = BoardStage(level: data)
            Task { [weak self] in
                let prepared = await Task.detached(priority: .userInitiated) { source.levelPieces(id).map(PreparedBoard.init) }.value
                guard let self, generation == self.generation else {
                    return
                }

                self.loadingLayers.remove(id)
                guard let prepared else {
                    return
                }

                let layer = LevelLayer()
                layer.install(prepared, stage: stage, includeStatic: false)
                // Board world puts the south edge at z = 0; on the map it's
                // at the level's row plus its height.
                layer.root.position = SIMD3(Float(level.x), 0, Float(level.y + level.height))
                layer.onFinished = { [weak self] token in self?.onCueFinished?(token) }
                self.root.addChild(layer.root)
                self.layers[id] = layer
                self.applyPlay()
            }
        }
    }

    /// The level being played (`nil`: none). New cues are played on its
    /// layer; leaving a level poses its pieces at rest again.
    public func setPlay(_ play: MapPlay?) {
        let previous = self.play
        self.play = play
        if let play, play.top > 0 || play.bottom > 0 {
            lastInsets = (play.top, play.bottom)
        }
        if let previous, previous.levelID != play?.levelID {
            layers[previous.levelID]?.removeActors()
            playedToken = nil
        }
        applyPlay()
        if let play, previous?.top != play.top || previous?.bottom != play.bottom, heldLevel == play.levelID, move == nil {
            refresh()
        }
    }

    private func applyPlay() {
        guard let play, let layer = layers[play.levelID] else {
            return
        }

        layer.speed = play.speed
        // The actors arrive with the first cue (the level's intro).
        guard let cue = play.cue else {
            return
        }

        layer.addActors()
        if cue.token != playedToken {
            playedToken = cue.token
            layer.play(cue.choreography, token: cue.token)
        }
    }

    public func update(deltaTime rawDelta: Double) {
        let deltaTime = min(rawDelta, 1.0 / 30)
        time += deltaTime
        for chunk in chunks.values {
            for animator in chunk.ambient {
                animator.update(time: time)
            }
        }
        if let play, let layer = layers[play.levelID] {
            layer.update(deltaTime: rawDelta)
        }
        if var move {
            move.elapsed += deltaTime
            self.move = move
            if move.elapsed >= move.duration {
                let end = shown
                self.move = nil
                heldLevel = move.toLevel
                heldCamera = heldLevel == nil ? nil : end
                refresh()
                move.done()
                return
            }
        } else if let heldLevel, let target = playCamera(heldLevel) {
            // Ease onto the framing (critically damped, ~0.15 s).
            let current = heldCamera ?? target
            let k = 1 - exp(-deltaTime * 14)
            heldCamera = MapCamera(
                x: current.x + (target.x - current.x) * k,
                z: current.z + (target.z - current.z) * k,
                halfWidth: current.halfWidth + (target.halfWidth - current.halfWidth) * k,
            )
        }
        refresh()
    }

    // MARK: Camera

    /// The camera following the scroll view.
    private var scrollCamera: MapCamera? {
        framing.map { MapCamera(x: $0.mapWidth / 2, z: $0.centerZ(offset: offset), halfWidth: $0.halfWidth) }
    }

    /// The level screen's camera for `level`: `BoardFraming.play`, with the
    /// HUD and controls of the level being played (else typical ones).
    private func playCamera(_ id: String) -> MapCamera? {
        guard let framing, let level = source?.levels.first(where: { $0.id == id }) else {
            return nil
        }

        // Until the HUD has laid out: what it covered last time, else its
        // usual shares (iPhone portrait: header ~16%, controls ~30%).
        let top: Double, bottom: Double
        if let play, play.top > 0 || play.bottom > 0 {
            (top, bottom) = (play.top, play.bottom)
        } else if let lastInsets {
            (top, bottom) = lastInsets
        } else {
            (top, bottom) = framing.viewWidth > framing.viewHeight ? (0.12, 0.12) : (0.16, 0.30)
        }
        let f = BoardFraming.play(width: level.width, height: level.height, aspect: framing.viewWidth / framing.viewHeight, top: top, bottom: bottom)
        return MapCamera(x: Double(level.x) + f.x, z: Double(level.y) + f.z, halfWidth: f.halfWidth)
    }

    private var shown: MapCamera? {
        if let move {
            let t = min(1, move.elapsed / max(move.duration, 0.001))
            let target = move.toLevel.flatMap(playCamera) ?? move.to ?? scrollCamera
            return target.map { MapCamera.between(move.from, $0, t, lift: move.lift) }
        }
        if let heldLevel {
            return heldCamera ?? playCamera(heldLevel)
        }
        return scrollCamera
    }

    /// Whether the camera follows the scroll view (markers line up).
    public var isFollowingScroll: Bool {
        move == nil && heldLevel == nil
    }

    /// Runs a camera move; `done` is called when it ends.
    public func run(_ command: MapCommand, done: @escaping @MainActor () -> Void) {
        switch command.kind {
        case let .zoomIn(id):
            guard let from = shown else {
                return done()
            }

            move = (from, nil, id, 0, 0, 0.75, done)

        case let .zoomOut(id):
            guard let from = shown ?? playCamera(id) else {
                heldLevel = nil
                refresh()
                return done()
            }

            heldLevel = nil
            move = (from, nil, nil, 0, 0, 0.7, done)

        case let .travel(fromID, toID):
            guard let from = shown ?? playCamera(fromID), let to = playCamera(toID) else {
                return done()
            }

            let distance = hypot(to.x - from.x, to.z - from.z)
            heldLevel = nil
            move = (from, nil, toID, min(1.2, distance / (4 * from.halfWidth)), 0, 0.6 + min(1.0, distance / 25), done)

        case let .snap(id):
            heldLevel = id
            heldCamera = playCamera(id)
            refresh()
            return done()

        case .reveal:
            // The view scrolls; the camera follows.
            return done()
        }
        refresh()
    }

    private func refresh() {
        guard let framing, let source, var shot = shown else {
            return
        }

        // The played level's camera shake.
        if move == nil, let play, heldLevel == play.levelID, let layer = layers[play.levelID] {
            shot.x += Double(layer.shakeOffset.x)
            shot.z -= Double(layer.shakeOffset.y)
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

        applyAtmosphere(source.atmosphere(at: shot.z))

        // Mesh the chunks on screen (and about one either side).
        let rowPoints = framing.viewWidth / (2 * shot.halfWidth) * sin(MapFraming.pitch)
        let half = framing.viewHeight / 2 / rowPoints
        let chunkTiles = Double(MapBoardBuilder.chunkTiles)
        let rows = (shot.z - half - 2 - chunkTiles) ... (shot.z + half + 4 + chunkTiles)
        func overlaps(_ index: Int, _ range: ClosedRange<Double>) -> Bool {
            let r = source.chunks[index].rows
            return Double(r.upperBound) > range.lowerBound && Double(r.lowerBound) < range.upperBound
        }
        let needed = Set(source.chunks.indices.filter { overlaps($0, rows) })
        guard !needed.isEmpty else {
            return
        }

        wanted = needed
        // Drop chunks well off screen; they mesh again if they come back.
        let keep = (rows.lowerBound - 2 * chunkTiles) ... (rows.upperBound + 2 * chunkTiles)
        for index in Array(chunks.keys) where !overlaps(index, keep) {
            chunks.removeValue(forKey: index)?.root.removeFromParent()
            requested.remove(index)
        }
        for index in needed.sorted() where !requested.contains(index) {
            requested.insert(index)
            let generation = generation
            let top = source.segments[source.chunks[index].segment].top
            Task {
                let prepared = await Task.detached(priority: .userInitiated) { source.chunk(index).map(PreparedBoard.init) }.value
                guard generation == self.generation, self.requested.contains(index), let prepared else {
                    return
                }

                self.install(prepared, index: index, top: top)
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

    /// The sky behind the map and the post-process colors for the row in
    /// the middle of the screen.
    private func applyAtmosphere(_ atmosphere: Atmosphere) {
        guard atmosphere != shownAtmosphere else {
            return
        }

        shownAtmosphere = atmosphere
        var material = UnlitMaterial(applyPostProcessToneMap: false)
        material.color = .init(tint: UIColor(display: atmosphere.background))
        backdrop.model?.materials = [material]
        postControl?.style = VoxelPostStyle(atmosphere: atmosphere, fadeTop: postFades.top, fadeBottom: postFades.bottom)
    }

    /// `top`: the chunk's segment's first row on the whole map.
    private func install(_ prepared: PreparedBoard, index: Int, top: Int) {
        let board = prepared.board
        let chunkRoot = Entity()
        chunkRoot.position = SIMD3(0, 0, Float(top * VoxelScale.tile))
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

/// A biome map in one RealityView: the voxel world behind, a native
/// vertical scroll view in front carrying `overlay` (laid out in content
/// points with ``MapFraming/contentPoint(x:z:)``) while browsing. While a
/// level is played (`play`), the scroll view and markers step aside, the
/// camera holds at the level and the screen's level HUD sits on top.
public struct MapSceneView<Overlay: View>: View {
    let source: MapSource
    let topInset: Double
    /// The map row (tiles) to show in the middle when the view appears.
    let initialRow: Double
    let command: MapCommand?
    let levels: [String: Level]
    let play: MapPlay?
    let onCommandFinished: (Int) -> Void
    let onCueFinished: (Int) -> Void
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
    ///   - levels: the map's levels by id (their moving pieces and rules).
    ///   - play: the level being played, if any.
    public init(
        source: MapSource,
        topInset: Double = 0,
        initialRow: Double = 0,
        command: MapCommand? = nil,
        levels: [String: Level] = [:],
        play: MapPlay? = nil,
        onCommandFinished: @escaping (Int) -> Void = { _ in },
        onCueFinished: @escaping (Int) -> Void = { _ in },
        @ViewBuilder overlay: @escaping (MapFraming) -> Overlay,
    ) {
        self.source = source
        self.topInset = topInset
        self.initialRow = initialRow
        self.command = command
        self.levels = levels
        self.play = play
        self.onCommandFinished = onCommandFinished
        self.onCueFinished = onCueFinished
        self.overlay = overlay
    }

    private var framing: MapFraming {
        MapFraming(viewWidth: size.width, viewHeight: size.height, mapWidth: Double(source.width), mapHeight: Double(source.height), topInset: topInset)
    }

    private func applyPost() {
        controller.postControl = postControl
        if let play {
            // The level screen's fades: under most of the HUD and a little
            // over half of the controls.
            controller.postFades = (Float(play.top) * 0.85, Float(play.bottom) * 0.6)
        } else {
            controller.postFades = (0.12, 0.06)
        }
    }

    private func updateMarkers() {
        let show = isDrawn && play == nil && controller.isFollowingScroll
        guard show != markersShown else {
            return
        }

        withAnimation(show ? .easeIn(duration: 0.25) : .easeOut(duration: 0.15)) {
            markersShown = show
        }
    }

    private func runCommand() {
        guard let command, command.token != ranToken, size.height > 1 else {
            return
        }

        ranToken = command.token
        controller.load(source)
        if case let .reveal(row) = command.kind {
            withAnimation(.easeInOut(duration: 0.6)) {
                position.scrollTo(y: framing.offset(centering: row))
            }
            onCommandFinished(command.token)
            return
        }
        if case let .zoomOut(id) = command.kind, let level = source.levels.first(where: { $0.id == id }) {
            // Land the zoom with the level in the middle of the scroll view.
            let target = framing.offset(centering: Double(level.y) + Double(level.height) / 2)
            position.scrollTo(y: target)
            offset = target
            controller.setFraming(framing, offset: target)
        }
        markersShown = false
        controller.run(command) {
            updateMarkers()
            onCommandFinished(command.token)
        }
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
            .scrollPosition($position)
            .scrollIndicators(.hidden)
            .scrollDisabled(!markersShown)
            .allowsHitTesting(play == nil)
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
        .onChange(of: levels, initial: true) {
            controller.setLevels(levels)
        }
        .onChange(of: play, initial: true) {
            controller.onCueFinished = onCueFinished
            controller.setPlay(play)
            applyPost()
            updateMarkers()
        }
        .onAppear {
            controller.onReady = {
                isDrawn = true
                updateMarkers()
            }
            controller.onCueFinished = onCueFinished
            controller.load(source)
            applyPost()
        }
    }
}
