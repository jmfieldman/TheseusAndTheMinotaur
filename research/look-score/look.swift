// look.swift: image statistics for matching the climb's look to artist
// mockups (docs/design/look-scorecard.md).
//
// usage: look [--tile N] [--targets] image[@x0,y0,x1,y1] ...
// Pools every image (or crop) and prints the metrics; with --targets, checks
// them against the stone mockups' bands.
import CoreGraphics
import Foundation
import ImageIO

struct Pixels {
    var lum: [Double] = [], sat: [Double] = []
    var warm = 0, cool = 0, green = 0, bright = 0, dark = 0, count = 0
    var tileMeans: [Double] = [], tileEdges: [Double] = []
}

/// Writes a line to standard output (the repo's lint forbids `print`).
func emit(_ line: String) {
    FileHandle.standardOutput.write((line + "\n").data(using: .utf8)!)
}

var tile = 52
var check = false
var inputs: [String] = []
var args = CommandLine.arguments.dropFirst()
while let a = args.popFirst() {
    switch a {
    case "--tile": tile = Int(args.popFirst()!)!
    case "--targets": check = true
    default: inputs.append(a)
    }
}

var all = Pixels()
for input in inputs {
    let parts = input.split(separator: "@")
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: String(parts[0])) as CFURL, nil)!
    var img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    if parts.count > 1 {
        let c = parts[1].split(separator: ",").map { Int($0)! }
        img = img.cropping(to: CGRect(x: c[0], y: c[1], width: c[2] - c[0], height: c[3] - c[1]))!
    }
    let w = img.width, h = img.height
    var px = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    var L = [Double](repeating: 0, count: w * h)
    for i in 0 ..< w * h {
        let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
        L[i] = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let mx = max(r, g, b), mn = min(r, g, b), s = mx > 0 ? (mx - mn) / mx : 0
        all.sat.append(s)
        if s > 0.45, mx > 0.45 {
            if r >= g, g > b { all.warm += 1 } else if b >= r || (g > r && b > r * 1.1) { all.cool += 1 }
        }
        if g > r * 1.08, g > b * 1.15, s > 0.25 { all.green += 1 }
        if L[i] > 0.6 { all.bright += 1 }
        if L[i] < 0.12 { all.dark += 1 }
    }
    all.lum += L
    all.count += w * h
    var edge = [Bool](repeating: false, count: w * h)
    for y in 1 ..< h - 1 {
        for x in 1 ..< w - 1 {
            let gx = L[y * w + x + 1] - L[y * w + x - 1], gy = L[(y + 1) * w + x] - L[(y - 1) * w + x]
            edge[y * w + x] = (gx * gx + gy * gy).squareRoot() > 0.12
        }
    }
    for ty in stride(from: 0, to: h - tile + 1, by: tile) {
        for tx in stride(from: 0, to: w - tile + 1, by: tile) {
            var s = 0.0, e = 0.0
            for y in ty ..< ty + tile {
                for x in tx ..< tx + tile {
                    s += L[y * w + x]
                    e += edge[y * w + x] ? 1 : 0
                }
            }
            all.tileMeans.append(s / Double(tile * tile))
            all.tileEdges.append(e / Double(tile * tile))
        }
    }
}

let n = Double(all.count)
let sorted = all.lum.sorted()
func pct(_ p: Double) -> Double { sorted[Int(p * (n - 1))] }
func std(_ v: [Double]) -> Double {
    let m = v.reduce(0, +) / Double(v.count)
    return (v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count)).squareRoot()
}
let busy = Double(all.tileEdges.filter { $0 > 0.2 }.count) / Double(all.tileEdges.count) * 100

// name, value, target band (from the three stone mockups, a little widened)
let rows: [(String, Double, ClosedRange<Double>)] = [
    ("lum p50", pct(0.5), 0.17 ... 0.28),
    ("lum p90 (highlights)", pct(0.9), 0.45 ... 0.52),
    ("bright px % (>0.6)", Double(all.bright) / n * 100, 4 ... 8),
    ("dark px % (<0.12)", Double(all.dark) / n * 100, 9 ... 40),
    ("area contrast (tile lum std)", std(all.tileMeans), 0.073 ... 0.13),
    ("edge density", all.tileEdges.reduce(0, +) / Double(all.tileEdges.count), 0.14 ... 0.2),
    ("busy tiles % (>0.2 edges)", busy, 25 ... 45),
    ("mean saturation", all.sat.reduce(0, +) / n, 0.22 ... 0.31),
    ("warm accent %", Double(all.warm) / n * 100, 1.5 ... 4.5),
    ("green %", Double(all.green) / n * 100, 0 ... 3),
]
var passed = 0
for (name, value, band) in rows {
    let ok = band.contains(value)
    passed += ok ? 1 : 0
    let mark = check ? (ok ? "  ok " : value < band.lowerBound ? " LOW " : " HIGH") : ""
    let label = name.padding(toLength: 30, withPad: " ", startingAt: 0)
    emit(label + String(format: "%7.3f", value) + (check ? String(format: "   [%.3f … %.3f]", band.lowerBound, band.upperBound) + mark : ""))
}
if check {
    emit("score: \(passed)/\(rows.count)")
}
