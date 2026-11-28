//
//  VoxelRenderTests.swift
//  Copyright © 2026 Theseus.
//

@testable import BoardScene
import Foundation
import Metal
import Testing

struct VoxelRenderTests {
    @Test func theShadersCompileIntoTheModule() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let library = try VoxelShaders.library(device)
        for name in ["voxelSurface", "voxelGeometry", "bloomPrefilter", "bloomDownsample", "bloomBlur", "voxelCompositeVertex", "voxelCompositeFragment"] {
            #expect(library.makeFunction(name: name) != nil, "\(name)")
        }
        var effect = VoxelPostEffect()
        effect.prepare(for: device)
        #expect(effect.isPrepared)
    }

    @Test func ambientAnimatorsAreRegistered() async {
        let kinds = await AmbientAnimatorRegistry.kinds
        #expect(kinds == ["bob", "drift", "spin"])
    }
}
