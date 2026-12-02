---
title: Voxel boards (scenery generation and rendering)
tags: [engineering, game, voxel, realitykit, biomes]
status: built 2026-11-27 (Stone Labyrinth first; the other ten biomes ported from the study)
sources: [Modules/Engine/VoxelBoard/, Modules/UI/BoardScene/, research/voxel-art/site/p3-*.js]
---

# Voxel boards

How a level becomes the voxel diorama from the [[voxel-art-study]], and how
the game draws and animates it. Decided 2026-11-27: the game's look is the
pure voxel style (16 voxels per tile), replacing the watercolor build
([[open-questions#Decided]]).

## The pipeline

```
Level (JSON) ──► BoardPlan ──► build passes + Biome hooks ──► VoxelBoard ──► Levels/<id>.voxels
                                                                    │
                                     game: load file (or build) ────┴──► VoxelMesher ──► RealityKit
```

1. **`BoardPlan`** reads the level: rows from the north, every edge's kind
   (open, wall, Medusa wall, plate-linked, entrance, exit), the doors, and
   which tiles are **blocked**. A blocked tile is never walkable: today
   that means walled on all four sides (not a door, start or feature tile).
   The level editor will get an explicit "inaccessible" mark later; it plugs
   in at the same place (`BoardPlan.init`). `applyBlockers` then opens the
   scenery: walls between blocked tiles drop, the boundary next to them
   opens, and walls between blocked and walkable tiles drop too.
2. **`VoxelBoardBuilder`** runs an ordered list of **build passes** on a
   shared `BuildContext` (the study's `ctx`): terrain, plinth, floor, exit
   tile, spikes, plates, blocked tiles, walls (with Medusa faces and plate
   bars), doors (corridors, gateposts, portcullis), spill, lamps, decor.
   A new mechanic is a new pass; the list is a parameter.
3. **`Biome`** is a protocol of hooks (`terrain`, `blocker`, `blockerProps`,
   `lamp`, `decorate`, `spill`, `wallTint`, `floorDetail`, `plinthTint`,
   `underside`, `corridorBase`) plus a palette and an `Atmosphere` (sun,
   sky, background, vignette, glow). Every hook has a default, so a biome
   writes only what differs. `BiomeCatalog.all` lists them; a new biome is
   one file and one line there.
4. The result, **`VoxelBoard`**, is the static volume plus **pieces**
   (small volumes that move), **lights**, and **ambient effects**. It's
   deterministic: same level, biome and `generatorVersion`, same board.
5. **`VoxelBoardFile`** saves it as `<id>.voxels` beside the level's JSON
   (in `Levels/` or one of its subfolders; [[level-tool#Level folders]]) (a JSON header plus
   run-length voxels, LZFSE-compressed; ~900 KB for an 8×8 level with the full-screen margins). A board
   is **current** when its level fingerprint (gameplay content only) and
   generator version match; `loadOrBuild` uses a current file, else rebuilds
   in the saved biome. **`make voxels`** writes or refreshes every level's
   file, so everyone sees the same board for a level. The editor will own
   this step later.

Sources: `Modules/Engine/VoxelBoard/VoxelBoard/` (`BoardPlan.swift`,
`BuildContext.swift`, `VoxelBoardBuilder.swift`, `Biome.swift`,
`Biomes/*.swift`, `Props.swift`, `VoxelBoardFile.swift`).

## Faithful port

The noise (`hash`, `vnoise`, `fbm`), the seeded generator (mulberry32) and
color helpers are bit-exact ports of `p3-engine.js`, checked against values
from Node in `VoxelBoardTests`. Biome and prop code ports line for line, so
the study is the reference for how a biome should look.

Changes from the study:
- **Pieces.** Spikes, plates, plate-linked bars and the entrance portcullis
  are separate small volumes, so they can move.
- **Plate-linked edges** use the study's "locking gate" bars, sinking into
  the floor when open.
- **Medusa faces** sit on whichever side of the wall they look from (the
  study only drew south faces).
- **The Minotaur is a 12-voxel cube** (the study's is 10 high). A cube keeps
  the SDL roll over his leading edge exact. His face and horns are
  attachments that tuck in while he rolls and regrow after.
- **The ten strongest lights** shade the board, as in the study.

## Rendering (BoardScene)

- **Baked light.** The board never moves, so `VoxelMesher` bakes the
  study's three.js lighting into vertex colors once at load:
  - Lambert under a hemisphere sky, the sun and point lights (no tone
    mapping).
  - Per-vertex ambient occlusion.
  - **Sun shadows** ray-traced through the voxel grid, averaged over the
    four cells around each corner for a one-voxel penumbra.

  Meshing runs in parallel z-slabs over flat buffers. A 16×16 board
  (~170k faces) builds in about 1 s and meshes in about 1.4 s in a Debug
  build on the Mac; the game reads the saved board, so only meshing
  happens at load.
- **One material** for every voxel: a RealityKit `CustomMaterial`, unlit
  (`VoxelBoard.metal`). Vertex RGB is display-encoded lit color, alpha the
  glow (bright voxels draw 2.6× so they bloom). Requires the Xcode Metal
  Toolchain.
- **Post-process** (`VoxelPost.metal`): bloom on bright glowing voxels (a
  prefilter, then two blurred levels) and the biome's vignette (the study's
  CSS radial gradient). Bloom runs as compute kernels; the final composite
  is a render pass (a full-screen triangle), because the frame's target is
  often sRGB, which compute shaders may not write (Metal validation
  rejects it). RealityKit allows one post-process effect per view,
  so the style goes through `VoxelPostControl`. Long-press the level name
  (Debug) to turn it off.
- **Actors** are voxel models re-posed on the CPU each frame through the
  SDL `Deform` (squash, flare, lean, roll), so the SDL motion is unchanged.
  Theseus is 8³ (0.5 tile), the Minotaur 12³ (0.75 tile).

## Full-screen framing (2026-11-27)

The world fills the iPhone screen edge to edge; the HUD and controls float
over it on frosted panels (`LevelPlayView`).

- **Margins come from the board size** (`VoxelFraming.margins`): the
  board fits the width with a tile beside it (wider margins for tall
  boards), and the ground runs north and south far enough to fill the
  tallest portrait screen (height/width 2.25) at the 66° pitch, with the
  board a little above the middle. The saved board doesn't depend on the
  device; shorter screens crop. level-0001 (8×8) is about 900 KB.
- **The camera** (`BoardSceneController.frameCamera`) fits the width, or
  the board's height into the band between the HUD and the controls, and
  centers the board in that band. `BoardSceneView` takes the overlays'
  heights (`BoardInsets`) from the screen's layout.
- **The world fades into the biome's sky** under the HUD and the lower
  part of the controls (the post-process; the radial vignette became a
  soft side vignette), so no hard frame edge shows.
- Swipes work anywhere on the screen.

**Built (2026-11-28):** margins now also cover a 16:9 landscape TV (the
board using at most 66% of its height), as well as the tallest and widest
portrait phones; the camera crops per device
([[game-structure#Level boards fill any screen]]). Generator version 5.

Later: a sparse scatter of props on the far ground, gentle parallax.

## Biome maps (2026-11-28)

`MapBoardBuilder` builds a whole biome map with the same passes: terrain
over the map (distance measured to the nearest level's plinth, through a
map mode in `BuildContext`), paths, then each level in place
(`BuildContext.focus(on:x:z:)`). The result is saved in 12-tile chunks
(`VoxelMapFile`). Each level's moving pieces are kept apart from the
ground (`VoxelMap.levelPieces`, saved as `level-<id>.voxels`), so the game
can animate them on the map. Details:
[[game-structure#How maps are built (2026-11-28)]].

In the game, `LevelLayer` (BoardScene) is one level's live layer with no
camera: pieces, actors, effects and playback. `BoardSceneController`
wraps one with a camera and the whole board for a level on its own;
`MapSceneController` places one per level on the climb.

## The climb's segments (2026-12-01)

The climb ([[the-climb]]) is built as one map segment per zone, each a
normal chunked map. `ClimbLayout.segments` (VoxelBoard) stacks the zones:
each zone's frame has, top to bottom, `band` (6) rows it builds but crops
(the zone above saves them), a pad (`topRoom` for the top zone, else
`zonePad` 3), its levels at their zone-local positions, then `zonePad`
and the 6-row transition band (`bottomRoom` 8 for the first zone).

- **Blending** (`MapLayout.blend`, `MapBoardBuilder.blendBand`): the band
  at the bottom of a zone takes, column by column, either its own terrain
  or the zone below's terrain, rebuilt from the lower zone's own frame
  (same seed and plinths), so the band's last row meets the lower
  segment's first saved row with no seam. Which one wins is stretched
  value noise against the row's depth in the band; the outer half-tiles
  are pinned.
- **Cropping** (`MapLayout.cropTop`): the rows above are dropped after
  building; pieces, effects and lights are moved up with them.
- **Paths across zones** (`MapLayout.links`): each zone also draws the
  path from the last level below to its first level (and on up), in its
  own frame; the out-of-frame part is clipped, so the two halves meet.
- The hash of a segment covers the lower zone's frame (not its blend), so
  a zone rebuilds when it or the zone below changes. Map generator
  version 3.
- **Band light**: `VoxelMesher.Blend` mixes in the zone below's sky and
  sun (with its own shadow cache) across the band, smoothstepped from the
  band's top to its bottom, so the band's last row is lit exactly like the
  segment below (`MapSource.bandLight`).
- At browsing zoom the climb is drawn from baked images, not these
  chunks: [[the-climb#Images at browsing zoom]].

## Motion (making levels feel alive)

Two mechanisms, both open-ended:

| Kind | How | Use for | Add one |
|---|---|---|---|
| **Voxel channels** | A 5-bit channel per voxel, read by the shader every frame. Displacements depend on position only, so the mesh never cracks | Many voxels moving a little: water `ripple`, foliage `sway`, flame `flicker`, lava `churn` | a `VoxelChannel` case, a branch in `VoxelBoard.metal`, and builders stamping it (`vol.painting(.sway) { … }`) |
| **Ambient effects** | An `AmbientEffect` (kind, parameters, optional piece) saved with the board; the game's `AmbientAnimatorRegistry` turns kinds into per-frame animators | Whole props moving: gears `spin`, boats and clouds `bob`/`drift`; particles later (birds, falling leaves, smoke) | `AmbientAnimatorRegistry.register("birds") { … }` and `ctx.addEffect` / `ctx.addAnimatedProp` in a biome |

Unknown kinds and channels are ignored, so boards saved with newer effects
still load.

## Not built yet

- The editor's "inaccessible tile" mark and an editor button to save boards
  (today: `make voxels`).
- Real-time actor shadows (blob shadows stand in), a lit actor that turns
  under the sun, particles (birds, leaves, embers).
- Choosing a biome per level (every level uses Stone Labyrinth until the
  overworld assigns biomes). Debug: launch with `THESEUS_BIOME=forest`
  (any catalog id) to preview a level in another biome.
- A smaller file format (palette indices instead of raw colors) and greedy
  meshing, if bigger boards need them.

Related: [[voxel-art-study]] · [[game-app]] · [[biomes]] · [[art-direction]] · [[open-questions]]
