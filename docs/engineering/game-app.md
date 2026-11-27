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

## Turn playback

Logic resolves instantly; the board replays a timeline
([[turn-resolution#Animation playback]]):

1. Theseus hops (0.16 s).
2. The environment: last turn's spike drops, the one he left rises.
3. The Minotaur's steps, 0.22 s each, only the ones he actually takes.
4. Death (squash, impale, stone) or, on a win, the walk out through the
   exit door, which is the move the move count adds.

The level opens with the Minotaur dropping in and Theseus walking in
through the entrance. Undo plays the turn's timeline backward. A blocked
move plays a small bump and passes no turn. A `Choreography` is a pure
value, sampled each frame from a `SceneEvents.Update` subscription.
Weight-plate doors and spikes ease toward the state the current pose
implies; plates react when an actor passes the midpoint of a step.

**Input buffering:** presses during an animation are kept (last wins),
the animation fast-forwards at 2.5×, and the kept action runs when it ends
([[turn-resolution#Input buffering]]). Death and win messages appear only
after their animation.

## Controls (iPhone)

| Action | Touch | Keyboard (Simulator) | Gamepad |
|---|---|---|---|
| Move | D-pad, or swipe on the board | arrows / WASD | D-pad, left stick |
| Wait | hourglass (D-pad center) | space | A |
| Undo | Undo button | Z / U | B |
| Restart | Restart button | R | Y |

## Look (placeholder)

A flat, matte diorama: checkered warm floor on a slab, pale walls about a
third of a tile high with corner posts, a dark doorway outside the
entrance and a gold step outside the exit (the exit tile is gold too).
Spikes are steel cones that rise out of a dark plate; weight plates are
purple discs; plate-linked walls are purple and sink into the floor when
open; Medusa faces are green markers on their wall. Camera pitch is 68°
(`BoardSceneController.pitchDegrees`); the references suggest 70–90°
([[art-direction]]). Watercolor shading ([[watercolor-rendering]]) and
biome dressing ([[biome-encroachment]]) are next-milestone work.

RealityKit note: `OrthographicCameraComponent.scale` is **half** the
visible extent along `scaleDirection`.

## Not built yet

- Overworld and the zoom tiers ([[zoom-overworld]]), level progression,
  stars storage, menus.
- tvOS target and focus layout.
- Watercolor pass, biomes, audio, particles.
- An app icon.

Related: [[apple-native-port]] · [[ui-and-input]] · [[core-rules]] · [[open-questions]]
