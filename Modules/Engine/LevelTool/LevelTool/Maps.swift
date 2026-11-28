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

/// `maps`: builds the saved biome maps of a campaign
/// (`docs/design/game-structure.md#Maps (decided 2026-11-28)`).
enum Maps {
    static func run(_ raw: [String], currentDirectory: URL) throws(ToolError) -> String {
        let arguments = try Arguments(raw, options: ["biome", "preview"], flags: ["force"])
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
        let only = Set(arguments.values("biome"))
        if let unknown = only.first(where: { campaign.biome($0) == nil && $0 != CampaignMaps.creteID }) {
            throw .usage("No biome “\(unknown)” in \(campaign.slug)")
        }

        let report: [(biome: String, status: CampaignMaps.Status)]
        do {
            report = try CampaignMaps.regenerate(campaign, biomes: only, force: arguments.flag("force"))
        } catch {
            throw .failure("Couldn't save a map: \(error.localizedDescription)")
        }
        for (biome, status) in report {
            lines.append("\(biome): \(status == .built ? "built" : "current")")
        }

        if let preview = arguments.value("preview") {
            let directory = URL(fileURLWithPath: preview, relativeTo: currentDirectory).standardizedFileURL
            for (id, _) in report {
                let mapFolder: URL? = id == CampaignMaps.creteID ? campaign.creteFolder : campaign.biome(id).flatMap { campaign.folder(of: $0) }.map(VoxelMapFile.folder(in:))
                guard let mapFolder else {
                    continue
                }

                do {
                    let map = try VoxelMapFile.read(in: mapFolder)
                    let url = directory.appendingPathComponent("\(campaign.slug)-\(id).png")
                    try writePreview(map, to: url)
                    lines.append("preview: \(url.path)")
                } catch {
                    throw .failure("Couldn't write the preview of \(id): \(error.localizedDescription)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// A top-down picture of the map: each column's top voxel, darker the
    /// lower it is. Good enough to judge layout, paths and props.
    static func writePreview(_ map: VoxelMap, to url: URL) throws {
        let t = VoxelScale.tile
        let width = map.width * t, height = map.height * t
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for chunk in map.chunks {
            let v = chunk.volume
            for z in 0 ..< v.sizeZ {
                for x in 0 ..< v.sizeX {
                    let wx = x + v.origin.x, wz = z + v.origin.z
                    guard wx < width, wz < height else {
                        continue
                    }

                    let top = v.top(wx, wz)
                    guard top >= 0 else {
                        continue
                    }

                    let color = VoxelVolume.color(of: v.cell(wx, top, wz))
                    let shade = min(1.15, 0.55 + Double(top) / 40)
                    let o = (wz * width + wx) * 4
                    pixels[o] = UInt8(min(255, Double((color >> 16) & 0xFF) * shade))
                    pixels[o + 1] = UInt8(min(255, Double((color >> 8) & 0xFF) * shade))
                    pixels[o + 2] = UInt8(min(255, Double(color & 0xFF) * shade))
                    pixels[o + 3] = 255
                }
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
}
