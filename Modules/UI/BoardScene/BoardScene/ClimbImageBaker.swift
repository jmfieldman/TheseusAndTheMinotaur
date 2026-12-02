//
//  ClimbImageBaker.swift
//  Copyright © 2026 Theseus.
//

import CoreGraphics
import Foundation
import ImageIO
import LevelModel
import Metal
import RealityKit
import UniformTypeIdentifiers
import VoxelBoard

/// Renders ``ClimbImages`` on the Mac: the climb's own scene (a
/// ``MapSceneController`` with every chunk meshed and every level's pieces
/// at rest) through RealityKit's offscreen renderer, one strip at a time, at
/// browsing zoom. Strips are the raw frame: the game's post-process (bloom,
/// vignette, fades) runs over them live, as over the meshes. Each strip is
/// rendered twice: the picture, then its motion mask (every voxel material
/// swapped for `voxelMask`).
@MainActor
public enum ClimbImageBaker {
    /// Image pixels per tile across: about a phone's (a 20-tile climb fills
    /// ~1,200 pixels) and a 1080p TV's.
    public static let pixelsPerTile = 64
    public static let stripPixels = 512
    /// Rows above the first one, for what stands above it.
    public static let overhang = 4.0

    public enum BakeError: Error {
        case noDevice
        case renderFailed(String)
        case writeFailed(String)
    }

    /// Bakes `source` into `folder` (replacing what's there). `levels`: every
    /// level by id, for their pieces.
    public static func bake(_ source: MapSource, levels: [String: Level], to folder: URL) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw BakeError.noDevice
        }

        let ppt = pixelsPerTile
        let width = source.width * ppt
        let firstRow = -overhang
        var header = ClimbImages(fingerprint: source.fingerprint, pixelsPerTile: ppt, stripPixels: stripPixels, firstRow: firstRow, count: 0, width: source.width)
        header.count = Int(((Double(source.height) + 1 - firstRow) / header.stripRows).rounded(.up))

        // Always from meshes: a source that carries images (a forced
        // rebake of current ones) would show those instead.
        var source = source
        source.images = nil
        let controller = MapSceneController()
        controller.load(source)
        controller.setLevels(levels)
        let renderer = try RealityRenderer()
        renderer.entities.append(controller.root)
        renderer.activeCamera = controller.camera
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: 1))

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: stripPixels, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        // The mask is flat colors: stored as rendered, not sRGB-encoded.
        let maskDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: stripPixels, mipmapped: false)
        maskDescriptor.usage = [.renderTarget, .shaderRead]
        maskDescriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let maskTexture = device.makeTexture(descriptor: maskDescriptor),
              let maskMaterial = VoxelRender.maskMaterial
        else {
            throw BakeError.noDevice
        }

        let manager = FileManager.default
        if manager.fileExists(atPath: folder.path) {
            try manager.removeItem(at: folder)
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)

        for index in 0 ..< header.count {
            let rows = header.rows(index)
            let framing = MapFraming(viewWidth: Double(width), viewHeight: Double(stripPixels), mapWidth: Double(source.width), mapHeight: Double(source.height), fixedPointsPerTile: Double(ppt))
            controller.setFraming(framing, offset: rows.lowerBound * framing.rowPoints)
            // Wait for the chunks and level pieces on screen to be meshed.
            var waited = 0
            while !controller.isSettled, waited < 600 {
                try await Task.sleep(for: .milliseconds(50))
                controller.setFraming(framing, offset: rows.lowerBound * framing.rowPoints)
                waited += 1
            }
            // A couple of frames so freshly added entities are drawn.
            for _ in 0 ..< 3 {
                try await render(renderer, into: texture)
            }
            try write(texture, to: folder.appendingPathComponent(ClimbImages.stripName(index)), type: .heic)

            let saved = swapMaterials(controller.root, to: maskMaterial)
            for _ in 0 ..< 2 {
                try await render(renderer, into: maskTexture)
            }
            restoreMaterials(saved)
            try write(maskTexture, to: folder.appendingPathComponent(ClimbImages.maskName(index)), type: .png)
        }

        let data = try JSONEncoder.pretty.encode(header)
        try data.write(to: folder.appendingPathComponent(ClimbImages.headerName), options: .atomic)
    }

    private static func render(_ renderer: RealityRenderer, into texture: any MTLTexture) async throws {
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            do {
                try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output, onComplete: { _ in continuation.resume() })
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// Gives every model under `entity` the mask material (anything not
    /// voxels draws black), returning what to put back.
    private static func swapMaterials(_ entity: Entity, to mask: CustomMaterial) -> [(ModelEntity, [any RealityKit.Material])] {
        var saved: [(ModelEntity, [any RealityKit.Material])] = []
        func visit(_ entity: Entity) {
            if let model = entity as? ModelEntity, let materials = model.model?.materials {
                saved.append((model, materials))
                model.model?.materials = materials.map { $0 is CustomMaterial ? mask as any RealityKit.Material : UnlitMaterial(color: .black) }
            }
            for child in entity.children {
                visit(child)
            }
        }
        visit(entity)
        return saved
    }

    private static func restoreMaterials(_ saved: [(ModelEntity, [any RealityKit.Material])]) {
        for (model, materials) in saved {
            model.model?.materials = materials
        }
    }

    /// The texture as an image file (sRGB).
    private static func write(_ texture: any MTLTexture, to url: URL, type: UTType) throws {
        let width = texture.width, height = texture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else {
            throw BakeError.writeFailed(url.lastPathComponent)
        }

        CGImageDestinationAddImage(destination, image, type == .heic ? [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary : nil)
        guard CGImageDestinationFinalize(destination) else {
            throw BakeError.writeFailed(url.lastPathComponent)
        }
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
