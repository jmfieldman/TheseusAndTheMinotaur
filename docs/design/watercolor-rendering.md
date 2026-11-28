---
title: Watercolor rendering
tags: [design, visual, rendering, tech]
status: first pass built (2026-11-27), see Implementation
---

# Watercolor rendering

How to get the [[art-direction#Watercolor]] look in real time. Short
answer: **mostly shaders**, in two layers: per-material shading that stays
fixed to the geometry, plus one or two full-screen post-process passes. A
fixed orthographic camera makes this much easier than in a free-camera game.

## Background reading

- Bousseau et al., *Interactive watercolor rendering with temporal
  coherence and abstraction* (NPAR 2006): the classic real-time pipeline
  (paper texture, pigment density, edge darkening, wobbling).
- Montesdeoca et al., *Art-directed watercolor stylization of 3D animations
  in real-time* (2017–18, the "MNPR" Maya plugin): a modern, art-directable
  version that controls effects per object with painted parameter masks.

## The effect stack

| # | Effect | What it does | Where to implement |
|---|---|---|---|
| 1 | **Flat base shading** | Mostly unlit albedo with a soft "shadow side" band and baked AO. Avoid specular and hard shadows. | material (`UnlitMaterial`, or a `CustomMaterial` with 2-band lighting) |
| 2 | **Pigment turbulence** | Low-frequency noise varies pigment density across each surface (the blotchy tile washes). Density darkens with `c' = c - (c - c²)(d - 1)` (Bousseau). | material: **world-space** noise, so stains stick to the geometry and don't swim. Or bake it into floor textures and vertex colors per level. |
| 3 | **Per-tile variation** | Each checker tile gets its own wash and edge pooling | procedural floor texture generated per level (seeded, like the SDL diorama generator) |
| 4 | **Edge darkening** | Pigment pools at shape boundaries | post-process: edges from color/luminance gradient (Sobel or difference of Gaussians), then darken. Or per material: darken near mesh edges using a baked edge-distance attribute. |
| 5 | **Ink lines** | Thin dark outlines on key objects | inverted hull (theseustv technique) on actors, walls, boxes; or color-edge detection in post |
| 6 | **Wobble** | Edges shift slightly as if hand-painted | post: offset sampling coordinates by the paper's normal or height map (a few pixels) |
| 7 | **Paper granulation** | Pigment settles in paper valleys | post: modulate density by a paper height texture fixed to the screen |
| 8 | **Color bleeding** | Soft bleeding at selected edges | post: masked blur. Optional and expensive; use sparingly |
| 9 | **Light washes** | Lantern glow as soft circular blooms | additive unlit decal quads on the floor (cheap and art-directable) rather than real point lights |
| 10 | **Paper border and vignette** | Deckled paper edge around the board | post, or a UI overlay |

## RealityKit specifics

- **Post-processing:** a `RealityView` post-process effect
  (`content.renderingEffects.customPostProcessing = .effect(...)`) receives
  the color texture and lets you run Metal compute passes. That covers items
  4, 6, 7, 8 and 10. See [[apple-native-port]].
- **Depth may be unavailable in `RealityView` post-processing** (forum
  report). The pipeline above works from **color alone**, which suits
  flat-colored scenes, so it doesn't depend on depth.
- **Materials:** `CustomMaterial` surface shaders (Metal) for world-space
  noise and banded shading. Or keep materials simple (`UnlitMaterial` with
  generated textures) and bake the noise into textures at level load.
- **Ink lines via inverted hull:** a slightly inflated duplicate mesh with
  front-face culling, drawn black. Check whether RealityKit materials expose
  `faceCulling` on the target OS; if not, rely on post-process edges.

## Using the fixed camera

The camera never moves during a puzzle (SDL decision), so:

- **The screen-space paper texture is correct, not a compromise.** Real
  paper doesn't move, and actors moving "through" the grain look painted on.
- The **static board can be painted once per level**. Render the board
  without actors, run an expensive, high-quality watercolor filter (more
  blur, more bleed) into a texture, and use that as the background. Only
  actors and animated features (turnstiles, spikes, boxes) render live with
  the cheaper per-frame pass. This is the SDL "pre-rendered backdrop" idea
  ([[visual-style]], `SDL/design/02-visual-style.md` §9).
  - Watch out: live elements must match the baked look. Run the same
    per-frame pass over the whole frame so everything shares the same paper
    and edges.
- An optional **"boil"**: re-seed the wobble noise a few times per second
  for a hand-animated feel. It's a style choice, so make it a setting.

## Performance

A couple of full-screen compute passes at device resolution is routine on
A-series and M-series GPUs. The baked backdrop keeps the expensive work out
of the frame loop. On tvOS at 4K, consider rendering the post passes at
reduced resolution.

## Prototype plan

1. Run a flat-shaded orthographic board (`UnlitMaterial`) at about an
   85° pitch.
2. Add a seeded per-tile wash texture (item 3) and lantern wash decals
   (item 9). This alone gets about half the look.
3. Add a post pass: paper multiply, granulation, wobble, edge darkening
   (items 4, 6, 7, 10).
4. Add ink lines (item 5) on actors and walls.
5. Toggle the post pass on and off over a voxel biome scene to judge the
   blend ([[art-direction#The tension between them]]).

## Implementation (2026-11-27)

The first pass is built. It is one compute kernel run as a RealityKit post-process effect:
- `Modules/UI/BoardScene/BoardScene/Watercolor.metal`
- `WatercolorEffect.swift`

It runs on top of the SDL-ported board, which stays as the "plain" look ([[game-app]]). In order, the kernel does:

1. **Wobble:** samples the frame along a low-frequency paper-noise offset (≈1.6 reference px).
2. **Wash:** a light glaze toward warm paper (0.96, 0.93, 0.86), `paper × (1 − (1 − c)(1 − 0.72·w))`, with `w` = 0.15. Saturated colors resist it (`keepSaturated`), so Theseus, the Minotaur and the exit stay strong. **Keep the wash low.** The first tuning (0.75) faded the board and flattened the light-top/dark-side contrast that gives walls depth. The paper feel comes from the palette, stains and paper texture instead.
3. **Stains:** large soft blotches tinting the pigment ochre or blue-grey, as in the reference washes.
4. **Pigment density** (Bousseau `c − (c − c²)(d − 1)`), where `d` adds:
   - low-frequency turbulence (blotchy washes)
   - paper granulation
   - pooling at color edges (Sobel on luminance)
5. **Ink:** thin, slightly broken dark lines where the luminance gradient is strong (silhouettes, wall slabs, plates).
6. **Deckled vignette:** a thin, uneven darkening at the frame edge.

The watercolor look depends as much on the **palette** as on the pass. The game uses `BoardStyle.sandstone`, matched to `ref-watercolor-boxes.jpg`:
- a warm cream (0.86, 0.79, 0.67) and taupe (0.60, 0.55, 0.48) checker
- sandy tan walls (0.80, 0.66, 0.46)
- soft offset shadows (floor-shadow blur σ 3 texels, offset (0.08, −0.10))

The darker SDL biome palettes wash out to grey.

In watercolor mode the backdrop is drawn in the paper color, so the board sits on a sheet.

`WatercolorStyle` holds the knobs. `WatercolorControl` switches styles live; `nil` passes the frame through. **Debug:** long-press the level name to toggle the plain SDL look. `THESEUS_WATERCOLOR=0` starts with it off.

**RealityKit findings**

- `content.renderingEffects.customPostProcessing` can be set **once**, when the `RealityView` is made. Setting it again later traps inside `ARView.renderCallbacks`. So the effect reads its settings from a shared control object.
- **The post-process depth texture reads as zero** (seen in the iOS 26/27 Simulator), so nothing uses depth: ink comes from color edges, as this page suggested.
- `.metal` files in a SwiftPM target compile to `default.metallib` in the module bundle automatically (`Bundle.module`). This needs the Xcode Metal Toolchain.
- Recreating a `RealityView` (for example with `.id`) and moving the scene root into it renders nothing. Keep one view.

**Not done yet**
- Watercolor palettes for the other biomes (only sandstone is tuned).
- Lantern light washes (decal quads).
- Pre-painting the static board once at higher quality.
- The optional boil (`boils`) exists but is off.

Related: [[art-direction]] · [[visual-style]] · [[apple-native-port]]
