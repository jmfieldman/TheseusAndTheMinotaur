//
//  VoxelPostEffect.swift
//  Copyright © 2026 Theseus.
//

import Foundation
import Metal
import RealityKit
import simd
import VoxelBoard

/// Post-process settings: bloom on glowing voxels and the biome vignette.
public struct VoxelPostStyle: Equatable, Sendable {
    /// Bloom strength (the study's glow slider; 0.75).
    public var glow: Float = 0.75
    /// Brightness where bloom starts. Glowing voxels are drawn 2.6× bright.
    public var threshold: Float = 1.0
    /// Linear RGB.
    public var vignette = SIMD3<Float>(0, 0, 0)
    public var vignetteAlpha: Float = 0.9
    /// Linear RGB the world fades into at the top and bottom.
    public var sky = SIMD3<Float>(0, 0, 0)
    /// Fade bands as shares of the view's height (0 = no fade).
    public var fadeTop: Float = 0
    public var fadeBottom: Float = 0

    public init() {}

    public init(atmosphere: Atmosphere, fadeTop: Float = 0, fadeBottom: Float = 0) {
        self.glow = atmosphere.glow
        self.vignette = VoxelColor.linear(atmosphere.vignette)
        self.vignetteAlpha = atmosphere.vignetteAlpha
        self.sky = VoxelColor.linear(atmosphere.background)
        self.fadeTop = fadeTop
        self.fadeBottom = fadeBottom
    }
}

/// The live post-process setting, shared between the view (main thread)
/// and the effect (render thread). RealityKit's effect can only be
/// installed once per view, so changes go through here; `nil` passes the
/// frame through untouched.
public final class VoxelPostControl: @unchecked Sendable {
    private let lock = NSLock()
    private var current: VoxelPostStyle?

    public init(_ style: VoxelPostStyle? = VoxelPostStyle()) {
        self.current = style
    }

    public var style: VoxelPostStyle? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    /// The last rendered frame's color at the board's center (linear RGB),
    /// or nil before the first frame. Lets the game see what is really on
    /// screen (RealityKit can draw frames before a new board's materials
    /// are ready).
    public var probe: SIMD3<Float>? {
        lock.withLock { probeBuffer.map { $0.contents().assumingMemoryBound(to: SIMD4<Float>.self).pointee } }.flatMap { $0.w > 0 ? SIMD3($0.x, $0.y, $0.z) : nil }
    }

    private var probeBuffer: (any MTLBuffer)?

    func probeBuffer(_ device: any MTLDevice) -> (any MTLBuffer)? {
        lock.withLock {
            if probeBuffer == nil {
                probeBuffer = device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared)
            }
            return probeBuffer
        }
    }
}

/// The parameter block the kernels read (`PostParameters` in `VoxelPost.metal`).
private struct PostParameters {
    var size: SIMD2<Float>
    var threshold: Float
    var strength: Float
    var vignette: SIMD3<Float>
    var vignetteAlpha: Float
    var sky: SIMD3<Float>
    var fadeTop: Float
    var fadeBottom: Float
}

/// Bloom and vignette as a RealityKit post-process effect: a prefilter to
/// half size, two blurred levels (half and quarter), then a composite.
public struct VoxelPostEffect: PostProcessEffect {
    public let control: VoxelPostControl
    private var pipelines: [String: any MTLComputePipelineState] = [:]
    private var library: (any MTLLibrary)?
    /// The composite's render pipelines, by target pixel format.
    private var compositePipelines: [MTLPixelFormat: any MTLRenderPipelineState] = [:]
    private let scratchTextures = ScratchTextures()

    public init(control: VoxelPostControl = VoxelPostControl()) {
        self.control = control
    }

    /// Whether every kernel loaded (diagnostics and tests).
    var isPrepared: Bool {
        pipelines.count == 3 && library != nil
    }

    public mutating func prepare(for device: any MTLDevice) {
        guard pipelines.isEmpty, let library = try? VoxelShaders.library(device) else {
            return
        }

        self.library = library
        for name in ["bloomPrefilter", "bloomDownsample", "bloomBlur"] {
            if let function = library.makeFunction(name: name), let pipeline = try? device.makeComputePipelineState(function: function) {
                pipelines[name] = pipeline
            }
        }
    }

    /// The composite render pipeline for a target format.
    private mutating func compositePipeline(_ device: any MTLDevice, format: MTLPixelFormat) -> (any MTLRenderPipelineState)? {
        if let pipeline = compositePipelines[format] {
            return pipeline
        }

        guard let library else {
            return nil
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "voxelCompositeVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "voxelCompositeFragment")
        descriptor.colorAttachments[0].pixelFormat = format
        let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
        compositePipelines[format] = pipeline
        return pipeline
    }

    private func scratch(_ device: any MTLDevice, width: Int, height: Int) -> (half: [any MTLTexture], quarter: [any MTLTexture])? {
        let size = SIMD2(width, height)
        if let textures = scratchTextures.textures, textures.size == size {
            return (textures.half, textures.quarter)
        }

        func make(_ w: Int, _ h: Int) -> (any MTLTexture)? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(1, w), height: max(1, h), mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        let hw = (width + 1) / 2, hh = (height + 1) / 2, qw = (hw + 1) / 2, qh = (hh + 1) / 2
        guard let h0 = make(hw, hh), let h1 = make(hw, hh), let q0 = make(qw, qh), let q1 = make(qw, qh) else {
            return nil
        }

        scratchTextures.textures = (size, [h0, h1], [q0, q1])
        return ([h0, h1], [q0, q1])
    }

    public mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        let width = context.targetColorTexture.width
        let height = context.targetColorTexture.height
        guard let style = control.style, isPrepared,
              let prefilter = pipelines["bloomPrefilter"], let downsample = pipelines["bloomDownsample"],
              let blur = pipelines["bloomBlur"],
              let composite = compositePipeline(context.device, format: context.targetColorTexture.pixelFormat),
              let scratch = scratch(context.device, width: width, height: height),
              let encoder = context.commandBuffer.makeComputeCommandEncoder()
        else {
            if let blit = context.commandBuffer.makeBlitCommandEncoder() {
                blit.copy(from: context.sourceColorTexture, to: context.targetColorTexture)
                blit.endEncoding()
            }
            return
        }

        // An 8-bit frame clips glowing voxels (drawn 2.6× bright) at 1. Lit
        // surfaces stay below about 0.8, so bloom starts at 0.85 there and is
        // boosted back to what the clipped range would have given.
        let isHDR = [MTLPixelFormat.rgba16Float, .rgba32Float, .rg11b10Float, .rgb9e5Float].contains(context.sourceColorTexture.pixelFormat)
        let ldrThreshold: Float = 0.85
        var parameters = PostParameters(
            size: SIMD2(Float(width), Float(height)),
            threshold: isHDR ? style.threshold : ldrThreshold,
            strength: isHDR ? style.glow : style.glow * (2.6 - style.threshold) / 2.6 / (1 - ldrThreshold),
            vignette: style.vignette,
            vignetteAlpha: style.vignetteAlpha,
            sky: style.sky,
            fadeTop: style.fadeTop,
            fadeBottom: style.fadeBottom,
        )
        func dispatch(_ pipeline: any MTLComputePipelineState, over texture: any MTLTexture) {
            encoder.setComputePipelineState(pipeline)
            let group = MTLSize(width: 16, height: 16, depth: 1)
            encoder.dispatchThreadgroups(MTLSize(width: (texture.width + 15) / 16, height: (texture.height + 15) / 16, depth: 1), threadsPerThreadgroup: group)
        }
        func blurPair(_ pair: [any MTLTexture]) {
            for direction in [SIMD2<Int32>(1, 0), SIMD2<Int32>(0, 1)] {
                let (from, to) = direction.x == 1 ? (pair[0], pair[1]) : (pair[1], pair[0])
                var d = direction
                encoder.setTexture(from, index: 0)
                encoder.setTexture(to, index: 1)
                encoder.setBytes(&d, length: MemoryLayout<SIMD2<Int32>>.stride, index: 0)
                dispatch(blur, over: to)
            }
        }

        encoder.setTexture(context.sourceColorTexture, index: 0)
        encoder.setTexture(scratch.half[0], index: 1)
        encoder.setBytes(&parameters, length: MemoryLayout<PostParameters>.stride, index: 0)
        dispatch(prefilter, over: scratch.half[0])
        blurPair(scratch.half)

        encoder.setTexture(scratch.half[0], index: 0)
        encoder.setTexture(scratch.quarter[0], index: 1)
        dispatch(downsample, over: scratch.quarter[0])
        blurPair(scratch.quarter)
        blurPair(scratch.quarter)

        encoder.endEncoding()

        // The composite draws into the target with a render pass.
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = context.targetColorTexture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let render = context.commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }

        render.setRenderPipelineState(composite)
        render.setFragmentTexture(context.sourceColorTexture, index: 0)
        render.setFragmentTexture(scratch.half[0], index: 2)
        render.setFragmentTexture(scratch.quarter[0], index: 3)
        render.setFragmentBytes(&parameters, length: MemoryLayout<PostParameters>.stride, index: 0)
        if let probe = control.probeBuffer(context.device) {
            render.setFragmentBuffer(probe, offset: 0, index: 1)
        }
        render.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        render.endEncoding()
    }
}

/// Bloom's intermediate textures, kept between frames. Only the render
/// thread touches them.
private final class ScratchTextures: @unchecked Sendable {
    var textures: (size: SIMD2<Int>, half: [any MTLTexture], quarter: [any MTLTexture])?
}

/// The module's compiled Metal library (`VoxelBoard.metal`, `VoxelPost.metal`).
enum VoxelShaders {
    static func library(_ device: any MTLDevice) throws -> any MTLLibrary {
        try device.makeDefaultLibrary(bundle: Bundle.module)
    }
}
