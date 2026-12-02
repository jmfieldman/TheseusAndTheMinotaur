---
title: The climb (one scrolling map of every level)
tags: [design, progression, overworld, maps, data]
status: decided 2026-12-01, not built yet; replaces the Crete map, separate biome maps and wreaths
sources: [conversation 2026-12-01, game-structure.md, zoom-overworld.md, biomes.md]
---

# The climb

Decided 2026-12-01: the game's whole map is **one vertically scrolling
world holding every level**, 100 or more, from the first at the bottom
to the last at the top. There is no Crete overworld and no separate biome
maps. Biomes remain as **zones**: runs of levels with their own look that
**blend** into each other, so the world changes slowly as the player
climbs. Progress is a single **sliding window** over the whole list.
**Wreaths are dropped.**

This replaces the Crete map, the per-biome maps and wreath gates in
[[game-structure]] and the three zoom tiers in [[zoom-overworld]]. What
stays: the title menu, save slots and iCloud ([[game-structure#Save data]]),
white and gold stars, resuming, settings, and the one-scene map engine
(the camera zooms into a level on the map, the level's HUD is an overlay;
[[game-structure#Maps (decided 2026-11-28)]]).

## Why

- **One journey instead of a menu tree.** Title, then the climb, then a
  level, and back. Every move is a camera move in the one scene; there is
  no layer to fade between and no "which biome am I in".
- **The world shows the progress.** Sand giving way to stone, then
  forest, then ruins rewards the player all the time, not only at chapter
  screens. Climbing upward suits the theme: Shipwreck Shore at the
  bottom, the Minotaur's Sanctum or the Sky Terraces at the top.
- **Simpler content.** A campaign is an ordered list of levels in zones,
  with no gates or wreath thresholds to balance.
- **Mostly built already.** The scrolling map, chunked map files, level
  layers on the map, zooms, Next level and resume all carry over.

## What the player sees

- **The title** goes straight to the climb (Continue resumes exactly where
  the player was, as before: on the climb or inside a level).
- **The climb opens on the player's current level** (the next one to
  play), not at the bottom.
- **Scrolling** moves up and down the whole world. Earlier levels are
  below, later ones above. Locked levels show a lock; the next level to
  play is outlined; solved ones show a white or gold star (unchanged).
- **A "jump to current" button** appears once the player has scrolled
  away from their current level. On Apple TV this matters most: scrolling
  far with the remote is slow.
- **Zone names** show faintly in the margin as the player scrolls past a
  zone's start (optional polish).
- **Playing:** tap an open level and the camera zooms down to it; Back
  zooms out to the climb; Next level pans **up** to the next level. These
  work as today.
- **Apple TV:** the remote's focus jumps between selectable levels as on
  the biome maps today; Menu from the climb returns to the title.

## Zones

A zone is a run of consecutive levels with a look. It's data, not
navigation.

| Field | Meaning |
|---|---|
| `name` | shown in the margin and on slot cards ("Stone Labyrinth") |
| `style` | a `BiomeCatalog` id: palette, terrain, props, lamps, sky |
| `levels[]` | `{ "id", "position" }` in play order; the position is the level's north-west tile **within the zone**. Leave out every position to have the zone laid out automatically ([[#Level layout]]) |
| `introduces` | optional: the mechanics this zone teaches (for the generator and level design; the game shows nothing yet) |
| `window` | optional: overrides the unlock window inside this zone (0 = linear, for the tutorial zone) |
| `music` | later |

- **Mechanic pacing still lives here.** A zone that introduces spikes
  starts with levels that teach spikes. Zones keep the role biomes had in
  [[biomes#Mechanic unlocks & affinity]]; only the navigation goes.
- **Each level looks like its zone**: its floor, walls and lamps use the
  zone's style, even inside a transition band.
- **Zone height** comes from its levels (their positions and sizes) plus
  room above and below.

## Blended transitions

Between two zones the ground blends across a **transition band** (default
6 tiles tall):

- **Landscape (2026-12-02):** each tile of the band (and three rows
  above it) belongs to one zone's biome, by a seeded field that ramps from
  the upper zone to the lower one, in blobs a few tiles across; each
  biome's landscape builds its own tiles, and each strews its ground cover
  onto the other's near the boundary. See
  [[landscape-generator#Blending]].
- **Terrain:** underneath, for each ground column in the band, a smooth
  noise value against the column's height in the band decides which
  zone's terrain builds it.
- **Props:** a prop belongs to whichever zone owns its column, so trees
  thin out as rocks begin.
- **Sky and light:** the sky color, fog and post-process tints follow the
  camera, interpolated between the zones' atmospheres across the band.
  The baked light of a ground chunk uses the atmosphere at its own height.
- Levels never sit inside a band.

## Progress

- **One sliding window over the whole climb.** Level *k* (counting from
  the bottom, from 0) is open when `k ≤ solved + window`, where `solved`
  is the number of solved levels. The player can always leave up to
  `window` levels unsolved behind them and keep climbing; a hard level
  never walls them in completely.
- **Default window: 3** (proposal; was 2 per biome). A zone may override
  it (the tutorial zone: 0, strictly in order).
- **Stars:** unchanged: white for solving a level, gold for solving it in
  the optimal number of moves, worked out from the saved best.
- **Wreaths and biome gates are gone.** An optional "zone complete"
  flourish (every level in a zone solved, or all gold) can come later.
  It would only be decoration and wouldn't gate anything.

## Data

```
Campaigns/
  test/
    campaign.json         title, zone order, map width, window
    shore/
      zone.json           name, style, levels (zone-local positions), optional window, introduces
      shore-01.json       levels, as now
      map/                the zone's saved map segment
    stone/
      zone.json
      ...
```

- **`campaign.json`**: `title`, `zones` (folder names, bottom to top),
  `width` (the climb's width in tiles, the same for every zone, so the
  camera's zoom doesn't change while scrolling), `window` (default 3),
  optional `seed`.
- **The climb's width** has to fit the widest level plus room (grids go
  up to 16×16, so about 20 tiles). In portrait the width fills the screen.
- **Zones stack in order, bottom to top**, with a transition band between
  each pair. Positions inside a zone are zone-local, so zones can be
  edited and re-laid out independently.
- **Map segments.** Each zone's ground is generated and saved in its own
  folder (`<zone>/map/`), including the transition band below it, which
  needs only the lower zone's style. Changing one zone's levels
  regenerates only that zone's segment. `theseus-level maps` and
  `make maps` keep working per zone.
- **Size.** At today's density 100 levels is roughly 900–1,000 tiles
  tall and about 30–40 MB of map files. The game meshes only the chunks
  on screen, as now.
- **Saves.** A slot's location becomes the climb or a level (zone
  implied); old `crete` and `biome` locations read as the climb. Progress
  is still per level id.

## What changes in the code

| Area | Change |
|---|---|
| `Campaign` (engine) | zones instead of biome folders and gates; `campaign.json` with `zones`, `width`, `window`; `zone.json`; validation (zones exist, ids unique, levels fit the width, no overlaps) |
| `CampaignProgress` | one window over the whole ordered list (zone overrides); no wreaths or open biomes; `nextLevel(after:)` = the next open, unsolved level above |
| `SaveSlots` | `SlotLocation` tiers `climb` and `level` (reading old tiers as the climb) |
| `VoxelBoard` map building | the climb builder: zones stacked upward, transition bands with blended terrain and props, per-zone segments saved as today's chunked maps; zone atmospheres for chunk lighting |
| `BoardScene` | `MapSceneView` over the whole climb from segments; sky and post-process colors interpolated by camera height; opens at a given level; "jump to current" |
| `OverworldUI` | one climb screen (today's biome map screen, generalized); the Crete map screen goes |
| `TitleUI`, navigation | title → climb → level; `OverworldNavigation` simplifies |
| `CampaignManager` | slot cards show the current zone name, solved and gold counts (no wreaths) |
| `theseus-level` | `maps` builds per-zone segments; `validate` for the climb |
| Test content | `Campaigns/test` becomes one climb: shore (linear), stone, forest; its levels reused, positions laid out upward |
| Docs | [[game-structure]], [[zoom-overworld]], [[progression-and-overworld]], [[biomes]] point here |

## Build order

All five steps were built on 2026-12-01:

1. Data model and progress: zones, the global window, slot locations,
   validation, tests. Convert the test campaign.
2. The climb builder: zones stacked with blended bands, saved per zone;
   preview PNGs to tune the blending.
3. The climb screen on the existing map scene: segments, opening at the
   current level, Next level upward, jump to current, sky interpolation.
4. Remove the Crete map and wreaths; title → climb; Apple TV focus.
5. Docs and Simulator checks on iPhone and Apple TV.

**How it's built** (2026-12-01):

- Engine: `Campaign` (`zones`, `orderedLevels`, `position(of:)`),
  `CampaignProgress` (`isOpen(level:)`, `nextLevel(after:)`,
  `currentLevel`), `ClimbLayout` and the blend in `MapBoardBuilder`
  ([[voxel-board#The climb's segments (2026-12-01)]]), `CampaignMaps`
  (per-zone segments).
- Game: `ClimbScreen` (OverworldUI) shows `MapSource` segments stacked in
  one `MapSceneView`. The sky color and post-process follow the row in the
  middle of the screen, mixed across each band (`MapSource.atmosphere(at:)`).
  Each zone's name sits in the left margin at the zone's foot. A
  jump-to-current button (iPhone) scrolls back to the next level.
- Test content: `Campaigns/test` is shore (window 0), stone, forest, 20
  tiles wide, about 123 tiles tall.
- Not done yet: the zone-complete flourish; motion over the browsing
  images (below).

## Level layout

Decided 2026-12-02. Hand-placed levels on two columns a fixed distance
apart read like rows of a table. A zone whose `zone.json` gives no
positions is laid out automatically (`ZoneLayout`, Campaign module),
the same way on every load (seeded by the campaign's seed and the zone's
id). Positions are all given or all automatic; a mix is a load issue and
is laid out automatically.

- **A winding line**: a sine across the climb with its own pace and phase
  per zone, so the swing from side to side is uneven, never a strict
  left, right, left. Each level aims at the line, jittered about a tile
  and a half.
- **Placement**: levels go up in play order. For every column the level
  takes the lowest row where it fits; candidates up to 4 rows higher are
  scored by distance from the line, height (lightly), path length from the
  last level's exit, a little noise, and a penalty for sitting straight
  above the last level (or the one before it).
- **Fitting**: boards keep 3 tiles apart (`boardGap`); each door needs 3
  tiles beyond its board for its corridor and path (`doorRoom`), clear of
  other boards and inside the climb's width. Each level starts at least 4
  rows above the last and its top is at least 3 rows higher, so the climb
  always reads upward. Levels may share rows when side by side.
- **Paths** between levels are routed on the levels' tile grid, in
  straight runs with right-angle turns, and the landscape grows around
  them (see [[landscape-generator#Paths]]). A path to a level in the next
  zone avoids only its two boards, so the two zones (each building its
  own frame) draw the same tiles across the band.

The test campaign uses automatic layout everywhere. With 20 tiles of width
and doors on both sides, levels rarely fit side by side; a wider climb
(an open question below) would give the line more room.

## Images at browsing zoom

Decided 2026-12-01. At browsing zoom the camera is orthographic, at a
fixed pitch and zoom, and scrolling only slides it: every frame is a window
onto one long, still picture. So the climb is drawn from that picture,
baked once on the Mac, instead of meshing and lighting voxels as the player
scrolls (which made the ground appear slowly).

- **Baking** (`make climb-images`, also run by `make maps`): a Mac Catalyst
  test (`OverworldUITests/ClimbImageExport`) drives the game's own
  `MapSceneController` through RealityKit's offscreen renderer
  (`ClimbImageBaker`, BoardScene). Every chunk is meshed with its band light
  and every level's pieces are at rest; the camera steps down the climb one
  strip at a time. Strips are 64 pixels per tile across (a 20-tile climb
  is 1,280 pixels, about a phone's width and a 1080p TV's) and 512 pixels
  tall, saved as HEIC in `<campaign>/climb/` with `climb.json`. The test
  climb is 15 strips and their motion masks, 2 MB, about 30 s to bake.
- **Raw frames**: strips hold the scene before the post-process. Bloom,
  the side vignette and the sky fades run live over them, as over meshes,
  so they match exactly and follow the zone's sky while scrolling.
- **In the game** (`MapSceneController` with `MapSource.images`): strips
  are textured quads facing the camera, set far behind the floor along the
  view, so they land on screen exactly where the bake saw them and any mesh
  draws in front. Only strips near the screen are loaded (decoded off the
  main thread). While browsing no chunk is meshed. Zooming into a level, or
  playing one, meshes only the chunks around it (and around the next
  level while travelling); until they arrive the strip shows, scaled with
  the camera. Back at browsing zoom the meshes are dropped.
- **Stale images**: `climb.json` records the map's fingerprint (every
  segment's). If it doesn't match, the game logs a warning and meshes the
  ground as it scrolls, as before.
- **Strip edges**: sampled clamp-to-edge, and each quad is one pixel taller
  than its strip, so neighbors overlap instead of leaving a hairline.
- **Motion over the images** (2026-12-01): each strip is baked a second
  time as a *motion mask* (`motion-NNN.png`): every voxel material swapped
  for `voxelMask`, which paints each voxel's animation channel as a flat
  color (ripple red, sway green, flicker blue, churn magenta; anything
  else black). In the game the strips draw with the `climbStrip` shader
  (`VoxelBoard.metal`), which moves the picture where the mask says, the
  way the voxel material moves the meshes:
  - **Water** shimmers in brightness, with a few voxels glinting now and
    then.
  - **Foliage** leans with the same wind field as the meshes, by sampling
    the picture a voxel or two upwind, only where foliage lands on
    foliage, so silhouettes hold still and nothing smears.
  - **Flames and lamps** flicker (bloom follows, since it runs after);
    **lava** rolls in brightness.
  - **Weather** over the whole picture, by biome (`ClimbWeather`,
    `MapScene.swift`): cloud shadows (soft dark blobs drifting east) and
    wind wisps (short, faint curling streaks in gusts that come and go).
    None in the Underworld or the Sanctum; mixed across a zone's band.
  - Not done: birds and other moving props over the picture.

  The mask's "full" comes out of the bake's renderer at about 2/3 (0xAA),
  so the shader rescales it. The test climb's masks add 0.4 MB.

## Open questions

- [ ] Window size: 3 over the whole climb?
- [ ] Transition band height: 6 tiles?
- [ ] Climb width: 20 tiles for every zone (fits 16-wide levels with room)?
  Wider (24–28) would let automatic layout set levels side by side.
  Narrower boards would leave more ground beside them.
- [ ] Zone names in the margin while scrolling: wanted?
- [ ] A "zone complete" flourish later, or nothing?

Related: [[game-structure]] · [[zoom-overworld]] · [[progression-and-overworld]] · [[biomes]] · [[biome-encroachment]] · [[open-questions]]
