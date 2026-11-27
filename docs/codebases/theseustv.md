---
title: theseustv (Theseus Infinity, shipped)
tags: [codebase]
repo: ~/Development/theseustv
era: 2015 (game), 2020 (LevelGen tool)
status: shipped on the App Store; Swift 2, does not build on modern Xcode
---

# theseustv: *Theseus Infinity* (shipped)

The version on the App Store, for **tvOS and iOS**, built with **SceneKit** in
about six weeks (Sept–Oct 2015, build "v8"). This is the only shipped
version and the reference for **canonical rule behavior** and the original
**feel**. Full survey: [[theseustv-deep-dive]].

## Layout

| Path | What |
|---|---|
| `Theseus Infinity/` + root `.xcodeproj` | **tvOS** app (primary target) |
| `iOS/Theseus Infinity/` | **iOS** app. Shares Models/Nodes/Helpers/Shaders/assets by relative path and forks 5 files (AppDelegate, GameViewController, FakeDpad, SpecialCells, Bridging-Header). |
| `LevelGen/TheseusLevelGen/` | **macOS** editor, generator and solver (April 2020). Experimental mechanics; never fed the game. |
| `External/` | Vendored SnapKit, Finch (OpenAL), SKBounceAnimation, Flurry (disabled) |

## Rules as shipped

These match [[core-rules]] with the following specifics (they are the
"classic" behavior; differences from later versions are in
[[rule-variants]]):

- Minotaur step: **W/E toward Theseus if not walled → else S/N → else
  stay**. Each of its 2 steps is re-evaluated. See [[minotaur-ai]].
- Theseus **may walk into the Minotaur** (suicide).
- A blocked move is silently ignored. **Wait is ignored if the Minotaur
  couldn't move anyway.** Otherwise waits count as moves.
- Win and death are checked **only after the Minotaur's full turn**, so
  reaching the exit can still end in death (tutorial text: "The Minotaur
  always gets one last chance").
- The exit is an in-grid tile. There are no doors.
- Undo pops back one Theseus move, animating each Minotaur step in reverse.
  Reset discards history. No undo after escaping.
- Stars: **2 = optimal move count**, 1 = completed. The "best possible" count
  is shown only after the first clear.

## Levels

- **191 levels** in 3 packs: Tutorial (11), "The Original Levels" (100),
  "Extended Levels" (80, made by the generator). No locking; every level is
  selectable.
- Format: flat `[Int]` = `[w, h, author, bestMoves, cells…]`, rows top-first,
  cell bits `N=1 W=2 S=4 E=8 T=0x10 M=0x20 Exit=0x40`. See [[level-formats]].
- **Level ID = SHA1 of the decimal digits concatenated.** It keys iCloud KVS
  saves and pre-rendered thumbnails. Editing any number orphans saves.

## Solver & generator

- **Retrograde BFS** over all 65,536 (T, M) pairs from the exit. Outputs the
  optimal moves for every start and a "transit" count (steps where the
  Minotaur doesn't move).
- **Generator**: hill-climb with 40 generations × 64 wall mutations. Keeps
  the hardest start; rejects levels where the Minotaur sits still more than
  ~48% of the solution.
- LevelGen 2020 adds a forward DFS solver, a reverse solver, and
  **gorgons, trip tiles, sokoban boxes**. It uses a different coordinate
  convention (y-down, different wall bits) and has no export.
- Details: [[level-generation-and-solving]].

## Rendering (the reusable part)

Scene graph: camera + spotlight + ambient → `LevelNode` (swivel → offset →
board: `TileNode`s that parent their N/E `WallNode`s, `ExitNode`, two
`ActorNode`s). All tunables live in `LevelMetrics.swift`.

Signature feel to preserve:

- **Tumbling cubes**: both actors roll 90° with a ballistic hop. They have
  **faces** (Theseus normal/scared; Minotaur evil/happy/sleep), and the
  Minotaur's **horns retract** while moving.
- **Toon look**: banded cel lighting (`cel_entry_lighting.sh`, GLSL) plus
  **inverted-hull black outlines** (front-culled, normal-inflated copy).
- **Juice**: stomp dust and a **tile ripple** around every Minotaur landing,
  tiles raining in on intro, walls rising, a **podium rise** at victory, the
  **board morphing** between levels instead of switching scenes, stars flying
  to the counter.
- **Camera follow**: a polar camera south of the board drifts with Theseus
  and re-tweens after every move.

## UI & input

- tvOS: an invisible `FakeDpad` focus trap. Swipe = move, click = undo,
  hold = reset, Play/Pause = wait, Menu = level menu.
- iOS: landscape. Swipe anywhere = move, **tap = wait**, buttons for
  undo (hold = reset), menu, and sound toggles.
- Level select: a collection view of pre-rendered thumbnails composited with
  medal backing and stars.
- Tutorial panes are tied to (level, tile) triggers.
- Audio: Finch SFX pool + `AVAudioPlayer` music (6 shuffled tracks by Avaren
  and Spiff Tune, CC-BY).

## Tech debt (avoid in the rewrite)

- Swift 2, OpenGL ES 2 renderer with GLSL shader modifiers, OpenAL, GLKit:
  all deprecated.
- `GameViewController` is a 1,100-line god object. Timing is held together
  with `dispatch_main_after` chains and a global `dpadDisabled` flag.
- Separate iOS and tvOS projects instead of one multiplatform target.
- Known bugs: camera angle wrap sign, one undo branch ignores speed, missing
  `star_mini_0` asset, empty iCloud change handler.

Related: [[codebases-overview]] · [[apple-native-port]] · [[theseustv-deep-dive]]
