---
title: The game app
tags: [engineering, game, ios, tvos, realitykit]
status: first playable slice, voxel look (2026-11-27)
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
  it.
- **Saves** (2026-11-28): `SaveStoreManager` keeps three slots per
  campaign in iCloud key-value storage with a local copy
  ([[game-structure#Save data]]). `Apps/Game/Game.entitlements` names the
  store; device builds need the iCloud capability on the
  `org.fieldman.theseus` App ID (automatic signing adds it).

## Modules

| Module | Archetype | What |
|---|---|---|
| `GameInput` | `{}` (+ tests) | `GameAction` (move, wait, undo, reset), `InputBuffer` (last press wins, fast-forward), `SwipeClassifier`, `HardwareInputMonitor` (keyboard via `GCKeyboard`; extended gamepads; the Siri Remote as a micro gamepad) |
| `VoxelBoard` | `{}` (+ tests), Engine | pure Swift: level → `VoxelBoard` (plan, build passes, biomes, props), `.voxels` files, the light-baking mesher, voxel actors ([[voxel-board]]) |
| `BoardScene` | `{}` (+ tests) | `BoardGeometry` (tile → world), `Choreography` / `Choreographer` (pure timelines from `TurnRecord`s), `LevelLayer` (one level's pieces, actors, effects and playback, with no camera), `BoardSceneController` + `BoardSceneView` (a level on its own), `MapSceneController` + `MapSceneView` (the climb, from stacked zone segments with the sky following the camera, browsing on baked images and meshing only around the level in focus, and the level being played, one scene), `ClimbImages` + `ClimbImageBaker` (the browsing images and their Mac bake), voxel rendering (`VoxelRender`, `VoxelActorBody`, `VoxelPostEffect`, `AmbientAnimators`) |
| `LevelPlayUI` | `{}`: API, Impl, Tests | `LevelPlayScreen`: the screen model owns the `GameSession` and the input buffer; the view is the HUD, board and controls |
| `TitleUI` | `{}`: API, Impl, Tests | `TitleScreen`: title menu, slot picker, settings ([[game-structure#Title menu]]) |
| `SettingsManager`, `CampaignManager`, `SaveStoreManager` | `{}`: API, Impl, Tests | settings; current campaign and active slot; iCloud saves ([[game-structure#Code]]) |
| `GameSceneDelegation` | `mainOnly` | the bootstrap: environment, injections, the root navigation controller on the title screen, the 48-hour resume, session end on backgrounding |
| `Apps/Game` | app target `Theseus` | thin `AppDelegate` / `SceneDelegate`, Info.plist, `Levels/` and `Campaigns/` as resource folders, `Game.entitlements` |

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

## Apple TV (2026-11-28)

The `Theseus` target builds for iOS and tvOS (`supportedDestinations`, one
bundle id, so both apps share the iCloud key-value store and saves).

- **Level screen**: no on-screen controls or swipes. The Siri Remote's
  clickpad swipes move and a click waits (`HardwareInputMonitor`, as
  before). **Play/Pause** opens the action menu (Undo, Wait, Restart); it
  stays open after Undo and Wait and closes after Restart, and remote
  moves are ignored while it's open. **Menu** closes the menu, else goes
  back to the climb. Gamepads keep their buttons (A wait, B undo, Y
  restart).
- **Maps**: the markers are buttons, so the remote's focus is the cursor:
  it jumps between selectable levels (locked ones can't take focus), the
  scroll view follows it, and the next level starts focused. A focused
  marker grows and gets a white outline. Menu goes back (the title, then
  the Home screen). The header back and jump-to-current buttons are
  iPhone-only.
- **Landscape**: maps show at least 18 rows (`MapFraming.minimumRows`), so
  on a TV the map is centered with sky either side. Level boards carry
  scenery for a 16:9 TV too (`VoxelFraming.landscapeAspect`; on a TV the
  board uses at most 66% of the height, centered between the HUD and the
  hint), so the level fills the TV screen with scenery
  (`VoxelBoard.generatorVersion` 5; boards and maps regenerated).
- **Settings**: volumes are − / + buttons (tvOS has no sliders); the D-pad
  side setting is iPhone-only.
- tvOS always opens on the title menu.
- **Checked in the tvOS Simulator** (Apple TV 4K at 1080p, 2026-11-28):
  title (Continue focused by default, focused buttons grow with a white
  outline), Crete, a biome map, a level, the action menu. Remote input
  can't be sent from here, so focus moves, Menu and Play/Pause presses
  aren't exercised. Debug launch settings open any screen directly:
  `THESEUS_OPEN=climb`, `level:<id>` or `solo:<id>` (the level without
  the map), and `THESEUS_ACTIONS=1` for the action menu (with
  `xcrun simctl launch`, prefix them `SIMCTL_CHILD_`). Rechecked
  2026-12-01 with the climb: it opens at the bottom on the next level.

## Look: the voxel board (2026-11-27)

The board is the [[voxel-art-study]] look, generated per level and saved
(`Levels/<id>.voxels`), with baked light, bloom and vignette, shader
animation and ambient animators. The whole pipeline is in [[voxel-board]].
It replaced the earlier SDL-diorama port with a watercolor pass
(`BoardBake`, `BoardBlueprint`, `BoardStyle`, `Watercolor.metal`, removed;
see git history before this change and [[watercolor-rendering]]).

- **Full screen:** the world fills the phone and the HUD and controls float over it; the camera (66° pitch) fits the board between them and the world fades into the sky at the top and bottom ([[voxel-board#Full-screen framing (2026-11-27)]]).
- **Actors:** voxel Theseus (8³) and Minotaur (12³ with a face and horns that tuck in while he rolls), moved by the SDL motion above. Blob shadows fall toward camera-right, away from the north-west sun.
- **Pieces:** spikes rise out of their iron plate, plates press one voxel, plate-linked bars sink into the floor, and the entrance portcullis rises out of its slots once Theseus is on the board.

RealityKit notes:
- `OrthographicCameraComponent.scale` is **half** the visible extent.
- Texture `v` runs bottom-up.
- One `customPostProcessing` effect per view, set once; re-setting it traps.

## Not built yet

- Overworld and the zoom tiers ([[zoom-overworld]]), level progression,
  stars storage, menus.
- tvOS target and focus layout.
- Biome per level (everything is Stone Labyrinth for now), particles, audio. See [[voxel-board#Not built yet]].
- An app icon.

Related: [[apple-native-port]] · [[ui-and-input]] · [[core-rules]] · [[open-questions]]
