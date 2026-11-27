---
title: Visual style
tags: [design, visual]
sources: [SDL/design/02-visual-style.md, SDL/design/12-proposed-shadow-system.md, SDL/design/13-auto-turnstile-animations.md, theseus.pdf]
---

# Visual style

> **Newer direction:** see [[art-direction]] (Nov 2026 references: watercolor and encroaching voxel biomes). This page records the SDL-era spec.

The current target look is a **matte, low-poly voxel diorama**: a miniature
tabletop puzzle board on a raised platform, viewed by a fixed orthographic
camera, with darkness and biome dressing around the edges. The full spec is in
`SDL/design/02-visual-style.md`; this page summarizes it and adds notes for
the [[apple-native-port]]. Reference images are in [[concept-art]].

> The shipped [[theseustv]] game used a different, flatter cel-shaded SceneKit
> style with a rotating camera. Its node and shader code is the closest
> existing Apple-native reference.

## Geometry

- The scene is built from **freeform axis-aligned boxes** with arbitrary
  float position and size, *not* snapped to a voxel grid. A wall is 5–15
  jittered stone blocks with mortar gaps.
- Everything is **procedurally generated** from the logical level plus a biome
  configuration. Levels have no hand-made meshes. See [[biomes]].
- A coarse **occupancy grid** (~8 cells per tile) is used only for face
  culling and AO sampling while building the mesh.
- A **checkerboard floor** (5–15% lightness shift) keeps the grid readable
  without grid lines. Each tile is made of several smaller paving blocks.

### Proportions (relative to one tile)

| Element | Size |
|---|---|
| Theseus | 40–50% of tile width; blue cube RGB(80,168,251); keeps a fixed "down" face |
| Minotaur | ~75% of tile width; red cube RGB(239,34,34) with **white voxel horns** |
| Wall inset | ~10% per side |
| Wall height | **25–35% of tile**, low enough never to hide actors from the camera |

## Camera

- **Orthographic, fixed, no rotation** (decided in the SDL design). The
  elevation is a single constant (`CAMERA_ELEVATION_DEG`, target 30–40°), and
  everything else (wall height limit, shadow direction, framing, vignette)
  derives from it.
- Doors are **never on the bottom (camera-facing) wall**, so the camera
  always sees them. See [[core-rules#Entrance and exit]].
- iOS is **portrait-only**: a square game viewport at the top, controls below.
  See [[ui-and-input]].
- The [[ideas-pdf]] compared offset-perspective, 90°-perspective and
  orthographic cameras. [[theseustv]] used a perspective camera that rotates
  around the board.

## Lighting & materials

- Matte, solid colors with no specular. **Glow is the one exception**
  (lanterns, lava, exit).
- **Light temperature as language**: *cool* cyan lanterns and ambient light,
  *warm* gold for the exit "god-light", *hot* red/orange for danger.
- AO in three tiers (SDL implementation):
  1. Floors use a top-down **shadow lightmap** of wall footprints, Gaussian
     blurred.
  2. Walls use **vertex-color gradients** (darker at the floor seam, darker lip).
  3. Decorations use a **ray-traced AO atlas** (32×32 texels per face, 24 rays).
- Actors cast real-time soft shadows. `12-proposed-shadow-system.md` proposed
  multi-plane blob shadows instead of shadow maps.
- Post-processing: vignette, bloom on glow sources.

## Animation language

| Actor or event | Animation |
|---|---|
| Theseus move | **Hop**: parabolic arc, no rotation, lean into the jump, squash on landing (~0.15 s) |
| Minotaur step | **Roll**: rotates 90° about its leading bottom edge with a small hop. Horns retract during the roll and pop out on landing. Localized **ground shake** and dust puff. Short pause between step 1 and step 2. |
| Ice | Hop onto the first ice tile, then slide linearly (0.06 s per tile) |
| Teleport | Shrink and fade out, then grow and fade in |
| Groove box push | Box and Theseus move together |
| Turnstiles | Walls rotate around the junction pivot. Actors follow an **arc** (see `13-auto-turnstile-animations.md`: raised metal platform with gears underneath). |
| Death | Voxel-based and **fully reversible on undo**: squish, shatter on walk-in, spike impale, Medusa petrification, pit fall |
| Level start | Minotaur drops in with a ground shake, Theseus hops through the entrance, the door locks |
| Win | Forced step through the exit, the door seals, celebration loop |

Logic resolves **instantly** and animations play back from a queue of typed
events. Input can be buffered during playback, which then fast-forwards (1–4×).
See [[turn-resolution]].

## Mapping to Apple frameworks

| SDL technique | SceneKit / RealityKit equivalent |
|---|---|
| Procedural box mesh + face culling | Build one `SCNGeometry` / `MeshResource` per diorama from custom vertex buffers, or use instanced `SCNBox` nodes for prototyping |
| Baked AO in vertex colors / lightmap | Keep the bake: vertex color source (`SCNGeometrySource .color`) plus a lightmap texture on the floor material. Or try SceneKit's SSAO (`SCNCamera.screenSpaceAmbientOcclusionIntensity`) for a quick result |
| Ortho camera | `SCNCamera.usesOrthographicProjection` + `orthographicScale` |
| Bloom / glow | `SCNCamera.wantsHDR` + `bloomIntensity`, emissive materials |
| Vignette | `SCNCamera.vignettingIntensity` |
| Soft shadows | Directional light with `shadowMode = .deferred`, `shadowRadius`, `shadowSampleCount` |
| Tween / anim queue | `SCNAction` sequences or a custom timeline driven by `SCNSceneRendererDelegate` |

See [[apple-native-port]] for the framework decision (SceneKit is
soft-deprecated).

Related: [[concept-art]] · [[biomes]] · [[sdl-prototype]]
