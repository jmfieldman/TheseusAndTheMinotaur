//
//  ClimbImages.swift
//  Copyright © 2026 Theseus.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VoxelBoard

/// The climb pre-rendered at browsing zoom (`docs/design/the-climb.md#Images
/// at browsing zoom`): horizontal strips, top to bottom, each a picture of
/// what the map's camera sees over a run of rows. While browsing, the scene
/// draws these instead of meshing the ground; meshes load only around the
/// level being zoomed into. Baked on the Mac (`make climb-images`). Beside
/// each strip is its motion mask: where water, foliage, flames and lava are,
/// so the strip's shader can move them (`climbStrip`, VoxelBoard.metal).
public struct ClimbImages: Sendable, Codable, Equatable {
    /// Bumped when the way strips are rendered or placed changes.
    public static let currentVersion = 2
    public static let headerName = "climb.json"
    public static let folderName = "climb"

    public var version: Int
    /// ``MapSource/fingerprint`` of the map they show.
    public var fingerprint: String
    /// Image pixels per tile across.
    public var pixelsPerTile: Int
    /// Each strip's height, pixels.
    public var stripPixels: Int
    /// The map row (tiles) at the top of the first strip; negative, to hold
    /// what stands above the first row.
    public var firstRow: Double
    public var count: Int
    /// Map width, tiles.
    public var width: Int

    public init(fingerprint: String, pixelsPerTile: Int, stripPixels: Int, firstRow: Double, count: Int, width: Int) {
        self.version = Self.currentVersion
        self.fingerprint = fingerprint
        self.pixelsPerTile = pixelsPerTile
        self.stripPixels = stripPixels
        self.firstRow = firstRow
        self.count = count
        self.width = width
    }

    /// Map rows each strip covers (a strip's height on the floor).
    public var stripRows: Double {
        Double(stripPixels) / (Double(pixelsPerTile) * sin(MapFraming.pitch))
    }

    /// The rows strip `index` covers.
    public func rows(_ index: Int) -> Range<Double> {
        let top = firstRow + Double(index) * stripRows
        return top ..< top + stripRows
    }

    public static func stripName(_ index: Int) -> String {
        String(format: "strip-%03d.heic", index)
    }

    public static func maskName(_ index: Int) -> String {
        String(format: "motion-%03d.png", index)
    }

    /// The saved images in `folder` if they show `source` as it is now.
    public static func current(in folder: URL, for source: MapSource) -> ClimbImageSet? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(headerName)),
              let header = try? JSONDecoder().decode(ClimbImages.self, from: data),
              header.version == currentVersion, header.fingerprint == source.fingerprint
        else {
            return nil
        }

        return ClimbImageSet(header: header, folder: folder)
    }
}

/// Saved climb images and where they are.
public struct ClimbImageSet: Sendable {
    public let header: ClimbImages
    public let folder: URL

    public init(header: ClimbImages, folder: URL) {
        self.header = header
        self.folder = folder
    }

    /// A strip's image, decoded (call off the main thread).
    public func image(_ index: Int) -> CGImage? {
        load(ClimbImages.stripName(index))
    }

    /// A strip's motion mask, decoded (call off the main thread).
    public func mask(_ index: Int) -> CGImage? {
        load(ClimbImages.maskName(index))
    }

    private func load(_ name: String) -> CGImage? {
        let url = folder.appendingPathComponent(name)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
