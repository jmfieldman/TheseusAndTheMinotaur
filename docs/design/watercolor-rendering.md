---
title: Watercolor rendering
tags: [design, visual, rendering, tech]
status: research — not prototyped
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

Related: [[art-direction]] · [[visual-style]] · [[apple-native-port]]
