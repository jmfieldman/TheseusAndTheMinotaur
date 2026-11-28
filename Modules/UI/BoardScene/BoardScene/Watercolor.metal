//
//  Watercolor.metal
//  Copyright © 2026 Theseus.
//
//  The watercolor pass over the rendered frame (docs/design/watercolor-rendering.md):
//  paper wobble, a pigment wash onto warm paper, pigment turbulence and
//  paper granulation (Bousseau et al. 2006 density model), dark pigment
//  pooling at color edges, thin ink lines at strong color edges, and a
//  deckled vignette. It works from color alone: RealityView's post-process
//  depth isn't usable (it reads as zero), as the wiki anticipated.
//

#include <metal_stdlib>
using namespace metal;

struct WatercolorParameters {
    float2 size;            // target size in pixels
    float pixelScale;       // pixels per reference pixel (1 at ~1000 px wide)
    float wobble;           // edge wobble, reference pixels
    float wash;             // 0 = rendered colors, 1 = full wash onto paper
    float keepSaturated;    // how much saturated colors resist the wash
    float turbulence;       // low-frequency pigment density variation
    float stains;           // colored pigment blotches
    float granulation;      // high-frequency paper grain in the pigment
    float edgeDarkening;    // pigment pooling at color edges
    float inkStrength;      // ink lines at strong color edges
    float inkThreshold;     // edge strength where ink starts
    float vignette;         // deckled darkening toward the frame edge
    float time;             // for the optional boil (0 = still)
    float3 paper;           // paper color
    float3 ink;             // ink color
};

// MARK: Noise (same hash as the board bake)

static float hash2d(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash2d(i);
    float b = hash2d(i + float2(1, 0));
    float c = hash2d(i + float2(0, 1));
    float d = hash2d(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm(float2 p) {
    float value = 0.0;
    float amplitude = 0.5;
    for (int i = 0; i < 4; i++) {
        value += amplitude * valueNoise(p);
        p *= 2.17;
        amplitude *= 0.5;
    }
    return value;
}

// MARK: Sampling

static half3 load(texture2d<half, access::read> source, int2 p) {
    int2 clamped = clamp(p, int2(0), int2(source.get_width() - 1, source.get_height() - 1));
    return source.read(uint2(clamped)).rgb;
}

static half3 bilinear(texture2d<half, access::read> source, float2 p) {
    float2 q = p - 0.5;
    int2 i = int2(floor(q));
    float2 f = q - floor(q);
    half3 a = load(source, i);
    half3 b = load(source, i + int2(1, 0));
    half3 c = load(source, i + int2(0, 1));
    half3 d = load(source, i + int2(1, 1));
    return mix(mix(a, b, half(f.x)), mix(c, d, half(f.x)), half(f.y));
}

static float luminance(half3 c) {
    return dot(float3(c), float3(0.299, 0.587, 0.114));
}

/// Bousseau's pigment density: d > 1 darkens and saturates, d < 1 thins.
static float3 density(float3 c, float d) {
    return c - (c - c * c) * (d - 1.0);
}

// MARK: Kernel

kernel void watercolor(texture2d<half, access::read> source [[texture(0)]],
                       texture2d<half, access::write> target [[texture(1)]],
                       constant WatercolorParameters &params [[buffer(0)]],
                       uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= target.get_width() || gid.y >= target.get_height()) {
        return;
    }

    float2 pixel = float2(gid) + 0.5;
    float s = params.pixelScale;
    float2 reference = pixel / s;            // resolution-independent coordinates
    float2 uv = pixel / params.size;

    // Paper: a fixed height field, sampled in reference pixels so grain size
    // doesn't change with the device.
    float paperHeight = fbm(reference * 0.35) * 0.6 + valueNoise(reference * 1.7) * 0.4;

    // Wobble: shift sampling along the paper's slope, so edges look hand-painted.
    float boil = floor(params.time * 4.0);
    float2 wobbleNoise = float2(fbm(reference * 0.045 + boil * 7.1), fbm(reference * 0.045 + 31.7 + boil * 3.3)) - 0.5;
    float2 samplePoint = pixel + wobbleNoise * 2.0 * params.wobble * s;

    half3 color = bilinear(source, samplePoint);

    // Color edges (Sobel on luminance) for pigment pooling and ink.
    int2 center = int2(samplePoint);
    int step = max(1, int(round(s)));
    float gx = 0.0;
    float gy = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            if (i == 0 && j == 0) {
                continue;
            }
            float l = luminance(load(source, center + int2(i, j) * step));
            gx += l * float(i) * (j == 0 ? 2.0 : 1.0);
            gy += l * float(j) * (i == 0 ? 2.0 : 1.0);
        }
    }
    float gradient = length(float2(gx, gy));
    float colorEdge = saturate(gradient * 2.5);
    float inkEdge = smoothstep(params.inkThreshold, params.inkThreshold * 2.0, gradient);

    float3 c = float3(color);

    // Wash: lighten toward the paper like a transparent glaze, keeping
    // saturated gameplay colors (Theseus, the Minotaur, the exit) strong.
    float maxC = max(c.r, max(c.g, c.b));
    float minC = min(c.r, min(c.g, c.b));
    float saturation = maxC > 0.001 ? (maxC - minC) / maxC : 0.0;
    float wash = params.wash * (1.0 - params.keepSaturated * smoothstep(0.35, 0.75, saturation));
    float3 glazed = params.paper * (1.0 - (1.0 - c) * (1.0 - wash * 0.72));
    c = mix(c, glazed, wash);

    // Stains: large soft blotches where the pigment shifts warm (ochre) or
    // cool (blue-grey), like the reference washes. Saturated colors keep theirs.
    float stainNoise = fbm(reference * 0.008 + 17.3);
    float3 ochre = float3(1.06, 0.97, 0.80);
    float3 cool = float3(0.86, 0.95, 1.02);
    float3 stainTint = mix(cool, ochre, smoothstep(0.35, 0.65, stainNoise));
    float stainAmount = params.stains * (1.0 - smoothstep(0.35, 0.75, saturation)) * (0.4 + 1.2 * abs(stainNoise - 0.5));
    c *= mix(float3(1.0), stainTint, saturate(stainAmount * 2.0));

    // Pigment turbulence (blotchy washes) and granulation (pigment in paper valleys).
    float turbulence = (fbm(reference * 0.02 + 3.7) - 0.5) * 2.0;
    float d = 1.0 + params.turbulence * turbulence + params.granulation * (paperHeight - 0.5) * 2.0;
    // Pigment pools at edges.
    d += params.edgeDarkening * colorEdge;
    c = density(saturate(c), d);

    // Ink: thin, slightly broken lines along strong edges (silhouettes, walls).
    float inkBreak = smoothstep(0.25, 0.55, fbm(reference * 0.08 + 11.0));
    float ink = params.inkStrength * inkEdge * (0.55 + 0.45 * inkBreak);
    c = mix(c, params.ink, saturate(ink));

    // Deckled vignette: the frame's edge darkens unevenly, like a painted sheet.
    float2 edgeDistance = min(uv, 1.0 - uv);
    float border = min(edgeDistance.x, edgeDistance.y) + (fbm(reference * 0.03) - 0.5) * 0.03;
    float vignette = 1.0 - params.vignette * (1.0 - smoothstep(0.0, 0.07, border));
    c *= vignette;

    target.write(half4(half3(saturate(c)), 1.0h), gid);
}
