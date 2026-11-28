//
//  VoxelBoard.metal
//  Copyright © 2026 Theseus.
//
//  The voxel material (RealityKit CustomMaterial, unlit). Lighting is baked
//  into each vertex by VoxelMesher: RGB is display-encoded color, alpha the
//  glow (1 none, ~0.5 soft, 0 bright). uv1 carries the animation channel (x)
//  and a per-voxel phase (y). Positions are in voxels, so offsets here are
//  in voxels too.
//
//  Channels (VoxelChannel in VoxelVolume.swift):
//    1 flicker  glowing voxels pulse like a flame
//    2 ripple   liquid surfaces swell and shimmer
//    3 sway     foliage leans in a slow wind
//    4 churn    lava brightness rolls
//  Displacements depend on position only, so shared corners of neighboring
//  faces move together and the mesh never cracks.
//

#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

static float3 decodeDisplay(float3 c) {
    return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045);
}

static float wave(float3 p, float t) {
    return sin(t * 1.4 + p.x * 0.31 + p.z * 0.23) * 0.6 + sin(t * 2.1 - p.x * 0.17 + p.z * 0.41) * 0.4;
}

[[visible]]
void voxelGeometry(realitykit::geometry_parameters params) {
    float2 extra = params.geometry().uv1();
    int channel = int(extra.x + 0.5);
    if (channel == 0 || channel == 1 || channel == 4) {
        return;
    }

    float t = params.uniforms().time();
    float3 p = params.geometry().model_position();
    float3 offset = float3(0);
    if (channel == 2) {
        offset.y = wave(p, t) * 0.35;
    } else if (channel == 3) {
        // Wind: a slow gust field plus a faster rustle, both smooth in space.
        float gust = sin(t * 0.9 + p.x * 0.05 + p.z * 0.04);
        float rustle = sin(t * 3.1 + p.x * 0.6 + p.y * 0.5 + p.z * 0.45);
        offset.x = gust * 0.45 + rustle * 0.12;
        offset.z = cos(t * 0.7 + p.z * 0.05) * 0.25 + rustle * 0.08;
    }
    params.geometry().set_model_position_offset(offset);
}

[[visible]]
void voxelSurface(realitykit::surface_parameters params) {
    float4 c = params.geometry().color();
    float2 extra = params.geometry().uv1();
    int channel = int(extra.x + 0.5);
    float phase = extra.y;
    float t = params.uniforms().time();
    float3 rgb = decodeDisplay(c.rgb);
    float gain = c.a < 0.25 ? 2.6 : (c.a < 0.75 ? 1.05 : 1.0);

    if (channel == 1) {
        // Flame flicker: a few incommensurate sines, steady on average.
        float f = sin(t * 9.0 + phase * 30.0) * 0.5 + sin(t * 13.7 + phase * 11.0) * 0.3 + sin(t * 4.3) * 0.2;
        gain *= 1.0 + 0.12 * f;
    } else if (channel == 2) {
        float3 p = params.geometry().model_position();
        rgb *= 1.0 + 0.07 * wave(p * 1.7, t * 1.3);
    } else if (channel == 4) {
        float3 p = params.geometry().model_position();
        float roll = sin(t * 0.8 + p.x * 0.21 - p.z * 0.17) * 0.5 + sin(t * 1.9 + p.z * 0.33) * 0.5;
        rgb *= 0.88 + 0.22 * (roll * 0.5 + 0.5);
    }
    params.surface().set_emissive_color(half3(rgb * gain));
}
