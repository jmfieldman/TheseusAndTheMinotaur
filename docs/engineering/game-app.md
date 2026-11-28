---
title: The game app
tags: [engineering, game, ios, tvos, realitykit]
status: first playable slice (2026-11-27)
---

# The game app

The iPhone game, built on the same engine as the level editor. tvOS comes
later, on the same modules. Code layout and conventions are in
`docs/engineering/ARCHITECTURE.md`; this page records what the game does
and why.

## Decisions (2026-11-27)

See [[open-questions]] for the table.

- **RealityKit**, not SceneKit (soft-deprecated). An orthographic
  `OrthographicCameraComponent` renders through `RealityView` with
  `content.camera = .virtual`, so no AR session is involved.
- **iPhone first**, iOS 26 floor, portrait only. tvOS is deferred, but
  nothing below the view layer is touch-specific: RealityKit,
  `RealityView` and `GameController` all exist on tvOS 26, and input is
  already semantic (`GameAction`). Adding tvOS means one more app target
  (or XcodeGen `supportedDestinations`, which the pinned XcodeGen 2.46
  supports), a tvOS layout for `LevelPlayView`, and focus handling. No
  XcodeGen upgrade is needed.
- **The game registers its own injections** (`GameSceneDelegator`). The
  generated `Injection.swift` imports every `injects` and `buildersAuto`
  module, including the editor screen and the generator, so linking it
  would put editor code in the game. Game modules use the `{}` package
  archetype with explicit `API` / `Impl` / `Tests` folders, so Velocity
  leaves them out of `Injection.swift`.
- **Levels ship read-only in the bundle**: the app target copies the repo's
  `Levels/` folder, and `AppEnvironment` points `LevelLibraryManager` at
  it. Progress storage isn't built yet (tvOS can purge local files, so
  iCloud key-value storage is the likely home).

## Modules

| Module | Archetype | What |
|---|---|---|
| `GameInput` | `{}` (+ tests) | `GameAction` (move, wait, undo, reset), `InputBuffer` (last press wins, fast-forward), `SwipeClassifier`, `HardwareInputMonitor` (keyboard via `GCKeyboard`; extended gamepads; the Siri Remote as a micro gamepad) |
| `BoardScene` | `{}` (+ tests) | `BoardGeometry` (tile → world), `Choreography` / `Choreographer` (pure timelines from `TurnRecord`s), `BoardSceneController` (RealityKit entities, per-frame posing), `BoardSceneView` (the `RealityView`) |
| `LevelPlayUI` | `{}`: API, Impl, Tests | `LevelPlayScreen`: the screen model owns the `GameSession` and the input buffer; the view is the HUD, board and controls |
| `GameSceneDelegation` | `mainOnly` | the bootstrap: environment, injections, root screen |
| `Apps/Game` | app target `Theseus` | thin `AppDelegate` / `SceneDelegate`, Info.plist, `Levels/` as a resource folder |

Engine use is unchanged and read-only: `CompiledLevel.step` (through
`GameSession`) decides everything; the choreographer only replays
`TurnRecord`s, and the renderer asks `CompiledLevel.wallMask` which
plate doors are shut.

## Turn playback (ported from the SDL prototype, 2026-11-27)

Logic resolves instantly; the board replays a `Choreography` built from a
`TurnRecord`. The motion is a port of the SDL animation code: the code, not
its design docs, since the code is what was tuned by eye. File and line
citations are in `BoardScene/Choreography.swift` and `Deform.swift`.

- **Phases run strictly one after another** (`anim_queue.c`):
  1. Theseus: a 0.15 s hop.
  2. Effects: 0.10 s when he leaves or lands on a plate.
  3. Environment: 0.25 s per spike change, otherwise a 0.10 s pause.
  4. Minotaur: 0.15 s per step, with no pause between steps.

  A normal turn lasts 0.55 s.
- **Theseus hop:**
  - Ease-out-cubic travel along a parabolic arc that peaks at 0.09 tiles. SDL scaled the arc twice, and that is the height that shipped.
  - Squash and flare by phase: squat (0–10%), stretch (to 50%), airborne, landing flare (85–100%).
  - A forward-then-back lean along the move.
  - Then a 0.18 s damped wobble (`0.04 sin(22t) e^(−18t)`).
- **Deformation** is the SDL vertex deform (`renderer.c:78-93`):
  - squash with volume kept
  - base flare tapering to the top
  - lean as a shear
  - squish along a direction

  It is anchored at the cube's base, on a 4×4-subdivided cube rebuilt each frame (`LowLevelMesh`).
- **Minotaur roll:**
  - An 8% anticipation squat.
  - A 90° tip over his leading bottom edge (ease-out-quad), with a 0.10 arc and a gap-filling residual slide.
  - Horns tuck in at the first step and regrow during the 0.20 s landing wobble (`0.06 sin(20t) e^(−14t)`).
  - He faces his last move.
  - Each landing raises a dust puff (8 billboards) and a small camera shake.
- **Deaths** are the SDL voxel burst. Theseus splits into 64 cubes that fly, bounce (0.35 restitution) and settle. The kinds are:
  - **squish:** caught by the Minotaur
  - **walk-into:** bursts mid-hop, while the Minotaur recoils
  - **spike:** a taffy stretch first

  Every death also gets a 0.25 s shake. The simulation is precomputed, so undo rewinds it in 1.5 s.
- **Win:** the exit hop (peak 0.3), the gate closing (0.30 s), then looping celebration hops. An optimal win adds a half spin.
- **Undo** follows SDL reverse playback:
  - Phases run in reverse order at twice the speed, with positions swapped.
  - Curves still run forward.
  - The Minotaur rolls backward.
  - There is no dust or shake.
- **Fast-forward** with a buffered press is 2× (the SDL default). Wobbles, dust and shake run on real time and outlive the turn, as in SDL.
- **Not in SDL, added here:**
  - The level intro: the Minotaur drops in with a thud, then Theseus hops in.
  - A bump against walls, using SDL's groove-box bump, shortened to stop at the wall.
- **Debug:** launch with `THESEUS_TIME_SCALE=0.1` for slow motion (SDL had this on its P key).

**Input buffering:** presses during an animation are kept (last wins),
the animation fast-forwards, and the kept action runs when it ends
([[turn-resolution#Input buffering]]). Death and win messages appear only
after their animation.

## Controls (iPhone)

| Action | Touch | Keyboard (Simulator) | Gamepad |
|---|---|---|---|
| Move | D-pad, or swipe on the board | arrows / WASD | D-pad, left stick |
| Wait | hourglass (D-pad center) | space | A |
| Undo | Undo button | Z / U | B |
| Restart | Restart button | R | Y |

## Look (ported from the SDL diorama)

The board is generated and **baked on the CPU at level load**, then shown
with unlit materials (`BoardBlueprint`, `BoardBake`, `AtlasMesh`). The
only custom Metal is the watercolor post-process, which needs the Xcode
Metal Toolchain.

- **Walls:** one box per tile edge, plus a corner block wherever a horizontal and a vertical wall meet. Segments are trimmed at corners.
  - The surface is the SDL wall shader run per texel: full-height stone slabs of jittered width with mortar gaps, worn bevels, per-slab color variation and grain.
  - The SDL vertex gradient darkens the floor seam and the top.
  - Styles come from the SDL biome configs (`BoardStyle`: stone labyrinth, dark forest, mechanical halls, crystal caverns), so each biome's walls feel different. The game defaults to **sandstone**, a warm style tuned for watercolor against `ref-watercolor-boxes.jpg`. It isn't one of the SDL biomes.
- **Floor:** a checker with seeded per-tile brightness jitter and an fbm wash. The floor lightmap adds wall shadows: padded, offset rectangles weighted by height, then a Gaussian blur.
- **Light:** the SDL model.
  - Ambient plus half-Lambert from a light behind and to the west.
  - A warm point light at the exit.
  - No specular.
- **Trim:** door frames get pillars and a lintel. The exit gets a gold inlay. Bevel and grain come from the SDL AO atlas.
- **Edge border ring:** made symmetric (the SDL ring left gaps).
- **Step outside each door** for Theseus to stand on. This is an addition; SDL left the outside tile empty.
- **Actors:**
  - SDL sizes: Theseus 0.45, Minotaur 0.65 with white pyramid horns.
  - SDL colors.
  - Shading via a lookup texture (light × ground contact), so it stays right while they roll.
  - Pre-blurred blob shadows.
- **Features:** spike traps (a recessed panel with five holes, steel spikes that rise), weight plates (purple), plate doors (purple-tinted slabs that sink), Medusa faces (green masks).
- **Camera:** 65° pitch (SDL default). Ortho half-height is 0.7 × the larger side, widened to fit.

RealityKit notes:
- `OrthographicCameraComponent.scale` is **half** the visible extent.
- Texture `v` runs bottom-up.

The **watercolor pass** runs on top of this as a RealityKit post-process
effect (Metal kernel). It does wobble, a wash onto paper, pigment
turbulence, granulation, edge pooling, ink lines and a deckled vignette
([[watercolor-rendering#Implementation (2026-11-27)]]). Long-press the level
name (Debug) to compare it with the plain SDL look. Biome dressing
([[biome-encroachment]]) comes next. The decided look is watercolor over this
cubic geometry, with dark pigment edges ([[art-direction#Decision (2026-11-27)]]).

## Not built yet

- Overworld and the zoom tiers ([[zoom-overworld]]), level progression,
  stars storage, menus.
- tvOS target and focus layout.
- Watercolor tuning per biome (warmer palettes), light washes. Biome dressing and decorations (SDL prefabs, lanterns), audio.
- An app icon.

Related: [[apple-native-port]] · [[ui-and-input]] · [[core-rules]] · [[open-questions]]
