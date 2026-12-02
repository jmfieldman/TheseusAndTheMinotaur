//
//  Maps.swift
//  Copyright © 2026 Theseus.
//

import Campaign
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VoxelBoard

/// `maps`: builds the saved map segments of a campaign's climb, one per
/// zone (`docs/design/the-climb.md#Data`).
enum Maps {
    static func run(_ raw: [String], currentDirectory: URL) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["zone", "preview"], flags: ["force"])
        let path = try arguments.positional(0, "a campaign folder (for example Campaigns/test)")
        let folder = URL(fileURLWithPath: path, relativeTo: currentDirectory).standardizedFileURL
        let campaign: Campaign
        do {
            campaign = try Campaign.load(from: folder)
        } catch {
            throw .failure((error as? CampaignError)?.message ?? "\(error)")
        }

        var lines: [String] = []
        for issue in campaign.validate() {
            lines.append("warning: \(issue.message)")
        }
        let only = Set(arguments.values("zone"))
        if let unknown = only.first(where: { campaign.zone($0) == nil }) {
            throw .usage("No zone “\(unknown)” in \(campaign.slug)")
        }

        let report: [(zone: String, status: CampaignMaps.Status)]
        do {
            report = try CampaignMaps.regenerate(campaign, zones: only, force: arguments.flag("force"))
        } catch {
            throw .failure("Couldn't save a map: \(error.localizedDescription)")
        }
        for (zone, status) in report {
            lines.append("\(zone): \(status == .built ? "built" : "current")")
        }

        if let preview = arguments.value("preview") {
            // The whole climb, segments stacked as the game shows them.
            let url = URL(fileURLWithPath: preview, relativeTo: currentDirectory).standardizedFileURL.appendingPathComponent("\(campaign.slug)-climb.png")
            let (segments, height) = campaign.climb
            do {
                var maps: [(VoxelMap, Int)] = []
                for (zone, segment) in zip(campaign.zones, segments) {
                    guard let mapFolder = campaign.mapFolder(of: zone) else {
                        continue
                    }

                    try maps.append((VoxelMapFile.read(in: mapFolder), segment.top))
                }
                try writePreview(maps, width: campaign.width, height: height, to: url)
                lines.append("preview: \(url.path)")
            } catch {
                throw .failure("Couldn't write the preview: \(error.localizedDescription)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// A top-down picture of the map: each column's top voxel, darker the
    /// lower it is. Good enough to judge layout, paths and props.
    /// `maps` pairs each map with its top row (tiles) in the picture.
    static func writePreview(_ maps: [(VoxelMap, Int)], width tilesWide: Int, height tilesHigh: Int, to url: URL) throws {
        let t = VoxelScale.tile
        let width = tilesWide * t, height = tilesHigh * t
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for (map, top) in maps {
            for chunk in map.chunks {
                draw(chunk.volume, dz: top * t, width: width, height: height, into: &pixels)
            }
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else {
            throw CocoaError(.fileWriteUnknown)
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private static func draw(_ v: VoxelVolume, dz: Int, width: Int, height: Int, into pixels: inout [UInt8]) {
        for z in 0 ..< v.sizeZ {
            for x in 0 ..< v.sizeX {
                let wx = x + v.origin.x, wz = z + v.origin.z + dz
                guard wx < width, wz >= 0, wz < height else {
                    continue
                }

                let top = v.top(wx, wz - dz)
                guard top >= 0 else {
                    continue
                }

                let color = VoxelVolume.color(of: v.cell(wx, top, wz - dz))
                let shade = min(1.15, 0.55 + Double(top) / 40)
                let o = (wz * width + wx) * 4
                pixels[o] = UInt8(min(255, Double((color >> 16) & 0xFF) * shade))
                pixels[o + 1] = UInt8(min(255, Double((color >> 8) & 0xFF) * shade))
                pixels[o + 2] = UInt8(min(255, Double(color & 0xFF) * shade))
                pixels[o + 3] = 255
            }
        }
    }
}
