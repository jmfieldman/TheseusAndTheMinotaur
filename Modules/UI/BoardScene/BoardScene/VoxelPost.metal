//
//  VoxelPost.metal
//  Copyright © 2026 Theseus.
//
//  The voxel look's post-process: bloom on bright glowing voxels (the
//  study's UnrealBloomPass: strength 0.75, threshold 1.0), the world fading
//  into the biome's sky at the top and bottom of the screen (the HUD and
//  controls float there), and a soft vignette at the sides.
//

#include <metal_stdlib>
using namespace metal;

struct PostParameters {
    float2 size;        // target size in pixels
    float threshold;    // bloom threshold (max channel)
    float strength;     // bloom strength
    float3 vignette;    // vignette color (linear)
    float vignetteAlpha;
    float3 sky;         // the background the world fades into (linear)
    float fadeTop;      // fade band at the top, share of the height
    float fadeBottom;   // fade band at the bottom
};

static float3 load(texture2d<half, access::read> t, int2 p) {
    int2 c = clamp(p, int2(0), int2(t.get_width() - 1, t.get_height() - 1));
    return float3(t.read(uint2(c)).rgb);
}

/// Downsamples 2× (box of 4) and keeps what's above the threshold, with a
/// soft knee.
kernel void bloomPrefilter(texture2d<half, access::read> source [[texture(0)]],
                           texture2d<half, access::write> target [[texture(1)]],
                           constant PostParameters &params [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) {
        return;
    }

    int2 p = int2(gid) * 2;
    float3 c = (load(source, p) + load(source, p + int2(1, 0)) + load(source, p + int2(0, 1)) + load(source, p + int2(1, 1))) * 0.25;
    float bright = max(c.r, max(c.g, c.b));
    float knee = params.threshold * 0.5;
    float soft = clamp(bright - params.threshold + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 1e-4);
    float contribution = max(soft, bright - params.threshold) / max(bright, 1e-4);
    target.write(half4(half3(c * contribution), 1.0h), gid);
}

/// Downsamples 2× with a box of 4.
kernel void bloomDownsample(texture2d<half, access::read> source [[texture(0)]],
                            texture2d<half, access::write> target [[texture(1)]],
                            uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) {
        return;
    }

    int2 p = int2(gid) * 2;
    float3 c = (load(source, p) + load(source, p + int2(1, 0)) + load(source, p + int2(0, 1)) + load(source, p + int2(1, 1))) * 0.25;
    target.write(half4(half3(c), 1.0h), gid);
}

/// A 9-tap Gaussian along `direction` (one pixel steps).
kernel void bloomBlur(texture2d<half, access::read> source [[texture(0)]],
                      texture2d<half, access::write> target [[texture(1)]],
                      constant int2 &direction [[buffer(0)]],
                      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) {
        return;
    }

    const float weights[5] = { 0.2270270, 0.1945946, 0.1216216, 0.0540541, 0.0162162 };
    int2 p = int2(gid);
    float3 sum = load(source, p) * weights[0];
    for (int i = 1; i < 5; i++) {
        sum += (load(source, p + direction * i * 2) + load(source, p - direction * i * 2)) * weights[i];
    }
    target.write(half4(half3(sum), 1.0h), gid);
}

static float3 sampleBilinear(texture2d<half, access::read> t, float2 uv) {
    float2 q = uv * float2(t.get_width(), t.get_height()) - 0.5;
    int2 i = int2(floor(q));
    float2 f = q - floor(q);
    float3 a = load(t, i), b = load(t, i + int2(1, 0)), c = load(t, i + int2(0, 1)), d = load(t, i + int2(1, 1));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

struct CompositeVertex {
    float4 position [[position]];
};

/// A triangle covering the whole target.
vertex CompositeVertex voxelCompositeVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    CompositeVertex out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

/// The frame plus bloom (two blur levels), under the vignette. A render
/// pass rather than a compute kernel: the target is often an sRGB format,
/// which shaders may not write directly but render passes may.
fragment half4 voxelCompositeFragment(CompositeVertex in [[stage_in]],
                                      texture2d<half, access::read> source [[texture(0)]],
                                      texture2d<half, access::read> bloomNear [[texture(2)]],
                                      texture2d<half, access::read> bloomFar [[texture(3)]],
                                      constant PostParameters &params [[buffer(0)]],
                                      device float4 *probe [[buffer(1)]]) {
    uint2 gid = uint2(in.position.xy);
    float2 uv = (float2(gid) + 0.5) / params.size;
    float3 c = float3(source.read(gid).rgb);
    // The probe: the frame's color at the board's center, before any
    // effect, so the game can tell when the board itself is on screen.
    if (gid.x == uint(params.size.x * 0.5) && gid.y == uint(params.size.y * 0.44)) {
        probe[0] = float4(c, 1.0);
    }
    float3 bloom = sampleBilinear(bloomNear, uv) * 0.6 + sampleBilinear(bloomFar, uv) * 0.9;
    c += bloom * params.strength;

    // A soft side vignette (the study's radial gradient, measured across
    // the width so a tall screen isn't darkened top to bottom).
    float side = abs(uv.x - 0.5) * 2.0;
    float a = saturate((side - 0.62) / 0.38);
    c = mix(c, params.vignette, a * a * params.vignetteAlpha * 0.7);

    // The world fades into the sky toward the top and bottom edges.
    float top = params.fadeTop > 0.0 ? 1.0 - smoothstep(0.0, params.fadeTop, uv.y) : 0.0;
    float bottom = params.fadeBottom > 0.0 ? 1.0 - smoothstep(0.0, params.fadeBottom, 1.0 - uv.y) : 0.0;
    c = mix(c, params.sky, max(top, bottom));
    return half4(half3(c), 1.0h);
}
