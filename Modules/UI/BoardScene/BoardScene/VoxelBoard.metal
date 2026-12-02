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

// MARK: - The climb's baked strips

/// RealityKit tone-maps a custom material's output; an unlit material can
/// opt out, a custom one can't. The strips are pictures of the already
/// tone-mapped scene, so tone-mapping them again darkened them (the board's
/// median luminance 0.375 → 0.307, highlights gone). This undoes that curve:
/// for the linear value the screen should show, the value to emit. Measured
/// (`docs/design/look-scorecard.md`) from pixel-aligned screenshots of the
/// strips shown both ways; past the last knot it carries on along the
/// shoulder.
static float untone(float d) {
    constexpr float shown[15] = {0.0, 0.0018, 0.0052, 0.0086, 0.0168, 0.0284, 0.0497, 0.0782, 0.1119, 0.1441, 0.1981, 0.2582, 0.3231, 0.3916, 0.4397};
    constexpr float wanted[15] = {0.0, 0.0052, 0.0144, 0.0212, 0.0296, 0.0513, 0.0802, 0.1170, 0.1620, 0.2159, 0.2789, 0.3515, 0.4342, 0.5776, 0.6867};
    if (d >= shown[14]) {
        return wanted[14] + (d - shown[14]) * 3.0;
    }
    for (int i = 1; i < 15; i++) {
        if (d < shown[i]) {
            float t = (d - shown[i - 1]) / (shown[i] - shown[i - 1]);
            return mix(wanted[i - 1], wanted[i], t);
        }
    }
    return d;
}

static float3 untone(float3 c) {
    return float3(untone(c.r), untone(c.g), untone(c.b));
}

/// The motion mask (baked beside each climb strip): which animation a pixel
/// shows, as flat colors that survive filtering and compression.
///   ripple (1,0,0)  sway (0,1,0)  flicker (0,0,1)  churn (1,0,1)
[[visible]]
void voxelMask(realitykit::surface_parameters params) {
    int channel = int(params.geometry().uv1().x + 0.5);
    half3 mask = half3(0);
    if (channel == 1) {
        mask = half3(0, 0, 1);
    } else if (channel == 2) {
        mask = half3(1, 0, 0);
    } else if (channel == 3) {
        mask = half3(0, 1, 0);
    } else if (channel == 4) {
        mask = half3(1, 0, 1);
    }
    params.surface().set_emissive_color(mask);
}

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float valueNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static float fbm(float2 p) {
    return valueNoise(p) * 0.55 + valueNoise(p * 2.03 + 17.0) * 0.3 + valueNoise(p * 4.1 + 41.0) * 0.15;
}

/// A climb strip at browsing zoom: the baked picture (base color), brought
/// to life with its motion mask (custom texture) the way the voxel material
/// moves the meshes, plus weather over the whole picture: cloud shadows
/// drifting east and wisps of wind.
///
/// custom_parameter: x first row; y width * 100 + rows (tiles); z, w the
/// weather at the strip's top and bottom, round(clouds * 1000) + wind * 0.999.
[[visible]]
void climbStrip(realitykit::surface_parameters params) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float2 uv = params.geometry().uv0();
    uv.y = 1.0 - uv.y;
    float4 info = params.uniforms().custom_parameter();
    float width = floor(info.y / 100.0);
    float rows = info.y - width * 100.0;
    float t = params.uniforms().time();
    auto picture = params.textures().base_color();
    auto motion = params.textures().custom();

    // Where the pixel is on the floor: tiles, and voxels (16 per tile).
    float2 tile = float2(uv.x * width, info.x + uv.y * rows);
    float3 p = float3(tile.x, 0, tile.y) * 16.0;
    float2 perVoxel = float2(1.0 / (width * 16.0), 1.0 / (rows * 16.0));

    // The bake's renderer writes "full" as about 2/3: rescaled.
    half4 m = saturate(motion.sample(s, uv) * 1.5h);
    float3 rgb = float3(picture.sample(s, uv).rgb);
    bool ripple = m.r > 0.5 && m.b < 0.5;
    bool churn = m.r > 0.5 && m.b > 0.5;
    bool flicker = m.b > 0.5 && m.r < 0.5;

    if (m.g > 0.05) {
        // Foliage leans with the voxel material's wind; only where foliage
        // lands on foliage, so silhouettes hold still and nothing smears.
        float gust = sin(t * 0.9 + p.x * 0.05 + p.z * 0.04);
        float rustle = sin(t * 3.1 + p.x * 0.6 + p.z * 0.45);
        float2 lean = float2(gust * 0.45 + rustle * 0.12, cos(t * 0.7 + p.z * 0.05) * 0.25 + rustle * 0.08) * 1.6;
        float2 from = uv - lean * perVoxel;
        float w = float(m.g) * saturate(float(motion.sample(s, from).g) * 1.5);
        rgb = mix(rgb, float3(picture.sample(s, from).rgb), w);
    }
    if (ripple) {
        float swell = sin(t * 1.4 + p.x * 0.31 + p.z * 0.23) * 0.6 + sin(t * 2.1 - p.x * 0.17 + p.z * 0.41) * 0.4;
        float3 q = p * 1.7;
        float fine = sin(t * 1.8 + q.x * 0.31 + q.z * 0.23) * 0.6 + sin(t * 2.7 - q.x * 0.17 + q.z * 0.41) * 0.4;
        rgb *= 1.0 + 0.05 * swell + 0.06 * fine;
        // Glints: a few voxels catch the sun now and then.
        float2 cell = floor(p.xz / 2.0);
        float glint = smoothstep(0.93, 1.0, sin(t * (1.5 + hash21(cell) * 2.0) + hash21(cell + 7.0) * 40.0)) * step(0.82, hash21(cell + 3.0));
        rgb += glint * 0.35;
    } else if (flicker) {
        float phase = hash21(floor(p.xz));
        float f = sin(t * 9.0 + phase * 30.0) * 0.5 + sin(t * 13.7 + phase * 11.0) * 0.3 + sin(t * 4.3) * 0.2;
        rgb *= 1.0 + 0.12 * f;
    } else if (churn) {
        float roll = sin(t * 0.8 + p.x * 0.21 - p.z * 0.17) * 0.5 + sin(t * 1.9 + p.z * 0.33) * 0.5;
        rgb *= 1.0 + 0.11 * roll;
    }

    // Weather, mixed down the strip (it changes across a zone's band).
    float top = info.z, bottom = info.w;
    float2 weatherTop = float2(floor(top) / 1000.0, fract(top) / 0.999);
    float2 weatherBottom = float2(floor(bottom) / 1000.0, fract(bottom) / 0.999);
    float2 weather = mix(weatherTop, weatherBottom, uv.y);

    if (weather.x > 0.0) {
        // Cloud shadows: soft blobs a few tiles wide, drifting east and a
        // little north.
        float2 c = (tile + float2(-t * 0.35, t * 0.08)) / 7.0;
        float shade = smoothstep(0.5, 0.72, fbm(c));
        rgb *= 1.0 - 0.3 * weather.x * shade;
    }
    if (weather.y > 0.0) {
        // Wind: thin bright wisps racing east, in gusts that come and go.
        float gustWindow = smoothstep(0.55, 0.8, valueNoise(float2(tile.x * 0.04 - t * 0.25, tile.y * 0.12)));
        // Short, curling: each wisp's row wavers as it travels.
        float curl = sin(tile.x * 0.45 - t * 1.7 + tile.y * 0.9) * 0.35;
        float2 w = float2(tile.x * 0.32 - t * 3.0, (tile.y + curl) * 2.6);
        float streak = smoothstep(0.8, 0.96, valueNoise(w)) * smoothstep(0.35, 0.75, valueNoise(w * float2(0.6, 1.0) + 9.0));
        rgb = mix(rgb, float3(1.0), 0.16 * weather.y * gustWindow * streak);
    }
    params.surface().set_emissive_color(half3(untone(rgb)));
}
