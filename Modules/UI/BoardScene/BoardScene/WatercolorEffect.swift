//
//  WatercolorEffect.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import Metal
import RealityKit
import simd

/// Tunable watercolor settings (the art-direction knobs).
public struct WatercolorStyle: Equatable, Sendable {
    /// Edge wobble in reference pixels (1 px at ~1000 px wide).
    public var wobble: Float = 1.6
    /// How far colors wash toward the paper. Keep it low: a strong wash
    /// flattens the value contrast that gives walls their depth.
    public var wash: Float = 0.15
    /// How much saturated colors resist the wash.
    public var keepSaturated: Float = 0.85
    public var turbulence: Float = 0.42
    /// Colored pigment blotches (ochre and blue-grey stains).
    public var stains: Float = 0.22
    public var granulation: Float = 0.15
    public var edgeDarkening: Float = 0.6
    public var inkStrength: Float = 0.9
    /// Luminance gradient (Sobel) where an ink line starts.
    public var inkThreshold: Float = 0.35
    public var vignette: Float = 0.18
    /// Re-seed the wobble four times a second for a hand-animated feel.
    public var boils = false
    public var paper = SIMD3<Float>(0.96, 0.93, 0.86)
    public var ink = SIMD3<Float>(0.16, 0.12, 0.10)

    public init() {}

    public static let standard = WatercolorStyle()
}

/// The live watercolor setting, shared between the view (main thread) and
/// the effect (render thread). RealityKit's effect can only be installed
/// once per view, so switching the look goes through here; `nil` passes
/// the frame through untouched.
public final class WatercolorControl: @unchecked Sendable {
    private let lock = NSLock()
    private var current: WatercolorStyle?

    public init(_ style: WatercolorStyle? = .standard) {
        self.current = style
    }

    public var style: WatercolorStyle? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

/// The parameter block the kernel reads (`WatercolorParameters` in
/// `Watercolor.metal`; same layout).
private struct WatercolorParameters {
    var size: SIMD2<Float>
    var pixelScale: Float
    var wobble: Float
    var wash: Float
    var keepSaturated: Float
    var turbulence: Float
    var stains: Float
    var granulation: Float
    var edgeDarkening: Float
    var inkStrength: Float
    var inkThreshold: Float
    var vignette: Float
    var time: Float
    var paper: SIMD3<Float>
    var ink: SIMD3<Float>
}

/// The watercolor pass as a RealityKit post-process effect: one compute
/// kernel over the finished frame's color. Depth isn't used: RealityView
/// hands post-processing a depth texture that reads as zero.
public struct WatercolorEffect: PostProcessEffect {
    public let control: WatercolorControl
    private var pipeline: (any MTLComputePipelineState)?

    public init(control: WatercolorControl = WatercolorControl()) {
        self.control = control
    }

    /// Whether the kernel loaded (diagnostics and tests).
    var isPrepared: Bool {
        pipeline != nil
    }

    public mutating func prepare(for device: any MTLDevice) {
        guard pipeline == nil,
              let library = try? device.makeDefaultLibrary(bundle: Bundle.module),
              let function = library.makeFunction(name: "watercolor")
        else {
            return
        }

        pipeline = try? device.makeComputePipelineState(function: function)
    }

    public mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        guard let style = control.style, let pipeline, let encoder = context.commandBuffer.makeComputeCommandEncoder() else {
            if let blit = context.commandBuffer.makeBlitCommandEncoder() {
                blit.copy(from: context.sourceColorTexture, to: context.targetColorTexture)
                blit.endEncoding()
            }
            return
        }

        let width = context.targetColorTexture.width
        let height = context.targetColorTexture.height
        var parameters = WatercolorParameters(
            size: SIMD2(Float(width), Float(height)),
            pixelScale: max(Float(max(width, height)) / 1000, 0.5),
            wobble: style.wobble,
            wash: style.wash,
            keepSaturated: style.keepSaturated,
            turbulence: style.turbulence,
            stains: style.stains,
            granulation: style.granulation,
            edgeDarkening: style.edgeDarkening,
            inkStrength: style.inkStrength,
            inkThreshold: style.inkThreshold,
            vignette: style.vignette,
            time: style.boils ? Float(context.time) : 0,
            paper: style.paper,
            ink: style.ink,
        )
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(context.sourceColorTexture, index: 0)
        encoder.setTexture(context.targetColorTexture, index: 1)
        encoder.setBytes(&parameters, length: MemoryLayout<WatercolorParameters>.stride, index: 0)
        let group = MTLSize(width: 16, height: 16, depth: 1)
        let groups = MTLSize(width: (width + 15) / 16, height: (height + 15) / 16, depth: 1)
        encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: group)
        encoder.endEncoding()
    }
}
