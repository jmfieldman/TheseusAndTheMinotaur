---
title: Apple-native port
tags: [tech, plan]
status: RealityKit chosen; first game slice built (see game-app)
---

# Apple-native port

> **Update 2026-11-27:** RealityKit is chosen, and the first playable
> iPhone slice exists. See [[game-app]].

**Direction (2026-11-27):** stop the SDL/OpenGL engine and build an
Apple-only game. The user's working assumption is **SceneKit**. This repo is
the hub. Nothing is built yet; this page collects the relevant research.

## ⚠️ SceneKit status

At **WWDC 2025 Apple soft-deprecated SceneKit** (session 288, "Bring your
SceneKit project to RealityKit"). Existing apps keep working, it's in
maintenance mode (major bug fixes only), and Apple says there is **no plan
for a hard deprecation yet**. Apple recommends **RealityKit** for new
games.

| | SceneKit | RealityKit |
|---|---|---|
| Status | soft-deprecated, stable, mature | actively developed |
| Platforms | iOS, iPadOS, tvOS, macOS, visionOS | iOS, iPadOS, macOS, visionOS, **tvOS (since 26)** |
| Prior art here | [[theseustv]] (shipped) | none |
| Ortho camera, shader modifiers, `SCNTechnique` outline pass, `SCNAction` | ✅ all built in | ortho camera ✅ (`OrthographicCameraComponent`); custom shading via ShaderGraph / `CustomMaterial` (no tvOS for some); post-processing needs more work |
| Architecture | scene-graph nodes | ECS (entities, components, systems) |

Making the **rules engine and level/solver code framework-agnostic** (pure
Swift package, no SceneKit imports) keeps the renderer swappable. That's the
low-risk path whichever framework is chosen. See [[open-questions]].

## Proposed structure (draft)

```
TheseusCore/          Swift package, no UI imports
  Level (Codable), GameState (Hashable), Rules (pure turn function → TurnRecord),
  Features (protocol + 12 impls), Solver (retrograde BFS), Generator, Importers (legacy formats)
  Tests/              rule tests per feature, solver regression on known levels
TheseusRender/        SceneKit (or RealityKit) diorama builder, actor nodes, TurnRecord → animation
TheseusApp/           multiplatform app target (iOS / iPadOS / tvOS / macOS), input adapters, UI, saves
TheseusEditor/        macOS (or Catalyst) level editor using TheseusCore
```

## What to port from where

| Concern | Take from |
|---|---|
| Rules + 12 features | SDL `src/game/` (port ~1:1). Resolve [[rule-variants]] first |
| Compact hashable state | Adventure2025 / ideas PDF ([[state-encoding]]) |
| Solver + generator + metrics | theseustv BFS + transit ratio; Adventure2025 interest score ([[level-generation-and-solving]]) |
| Turn records → animation, input buffering | SDL ([[turn-resolution]]) |
| Feel: tumbling cubes, faces, horns, dust, ripple, podium rise, board morph | theseustv ([[theseustv]]) |
| Diorama look, biomes, AO, lantern lights | SDL design + [[concept-art]] ([[visual-style]], [[biomes]]) |
| Overworld, stars, secrets | SDL design ([[progression-and-overworld]]) |
| Level content | theseustv 191 levels (check IP), plus newly generated ones |

## Orthographic camera in RealityKit

Confirmed 2026-11-27. Orthographic 3D is our preferred look ([[visual-style#Camera]]).

- Use `OrthographicCameraComponent` on an `Entity` (added with the iOS 18-era
  SDK; check the availability badge in Xcode). It has `scale` with
  `scaleDirection` for the visible extent, plus `near` / `far` clipping.
  Position and aim the entity with `look(at:from:relativeTo:)`.
- On iOS, `RealityView` needs `content.camera = .virtual` to render a
  non-AR scene through your own camera entity.
- Settings to match the SDL prototype: pitch 35–65° (the code default was
  65°, the design target 30–40°), `scale ≈ max(cols, rows) * 0.7`, yaw 0
  (south edge at the bottom of the screen).
- Reported issues: Apple forum threads describe crashes with an orthographic
  camera on macOS and a hang with orthographic USDZ cameras on iOS 18.1–18.2.
  Test on current OS versions early.

## SceneKit mapping cheatsheet

| Need | SceneKit |
|---|---|
| Ortho camera at a fixed angle | `camera.usesOrthographicProjection = true`, `orthographicScale ≈ max(w,h) * 0.7`, pitch ≈ 35–65° |
| Outline | inverted hull (theseustv) or a depth/normal-edge `SCNTechnique` (SDL port) |
| Cel bands | lighting-model shader modifier (rewrite theseustv's GLSL in Metal syntax) |
| AO | bake into vertex colors / floor lightmap, or `screenSpaceAmbientOcclusionIntensity` |
| Glow / bloom / vignette | `wantsHDR`, `bloomIntensity`, `vignettingIntensity`, emissive |
| Soft shadows | directional light, `shadowMode = .deferred`, `shadowRadius` |
| Squash / stretch | `.geometry` shader modifier with uniforms, or node scale animation |
| Minotaur roll | pivot node at the leading bottom edge, rotate π/2 |
| Dust | `SCNParticleSystem` burst |
| Voxel death | 64 `SCNBox` nodes + a small custom integrator with keyframes (reversible) |
| Audio | `AVAudioEngine` / `SCNAudioSource` (replaces Finch/OpenAL) |
| Saves | `Codable` + iCloud KVS (merge: max stars, min moves) or CloudKit/SwiftData |
| Input | `GCController` (gamepad + Siri Remote), keyboard (`GCKeyboard`/`UIKey`), touch D-pad |

## Avoid (lessons)

- No god view controller; no timing via `dispatch_after` chains (theseustv).
- No content-hash level IDs (theseustv).
- No separate projects per platform; use one multiplatform target.
- No unpinned dependencies (SDL). Prefer zero third-party dependencies.
- Write rules tests from day one (no prior codebase has any).

Related: [[index]] · [[codebases-overview]] · [[open-questions]]
