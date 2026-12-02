---
title: Game structure (menu, save slots, campaign data)
tags: [design, progression, saves, icloud, data]
status: decided 2026-11-28
sources: [user brief and answers 2026-11-28, zoom-overworld.md, progression-and-overworld.md, biomes.md]
---

# Game structure

> **Update 2026-12-01:** the Crete map, separate biome maps and wreaths
> are replaced by **one scrolling climb** of every level with blended
> zones ([[the-climb]]). The title menu, save slots, iCloud, settings,
> resuming, stars and the one-scene map engine below still apply.

How the whole game hangs together around the level screen: the title menu,
save slots synced through iCloud, the Crete map, biome maps, and the
**campaign data** that drives all of it. Builds on [[zoom-overworld]]
(three zoom tiers, win pans to the next level) and
[[progression-and-overworld]] (tutorial).

## Goals (the user, 2026-11-28)

1. **Data-driven.** The menu, Crete map, biome maps, level order and
   unlock rules all come from data files. The code knows nothing about
   specific biomes or levels.
2. **Test data first.** A small test campaign (a few biomes, a few levels
   each, made with [[level-tool|`theseus-level`]], hand-authored maps)
   exercises the whole loop. The real game is the same code with different
   data.
3. **A top-level menu** on iOS and tvOS.
4. **Three save slots per campaign**, synced through iCloud so progress
   travels between iPhone and Apple TV.

## Title menu

Items: **Continue**, **New Game**, **Settings** (decided 2026-11-28; more
can come later).

- **New Game** opens the slot picker. An empty slot starts a new game; a
  used slot continues it. Each used slot card has a **Delete** action that
  asks for confirmation first.
- **Continue** resumes the slot this device last played. If this device
  has no last-played slot (for example the first launch on the Apple TV
  after playing on the iPhone), Continue opens the slot picker.
- Debug builds (not Release) add a **debug menu** that picks the current
  campaign.

### Launching

| Platform | On launch |
|---|---|
| iOS | If this device's last session ended **less than 48 hours** ago, skip the menu and resume exactly where the player left off (as if they pressed Continue). Otherwise show the title menu. |
| tvOS | Always the title menu. Menu on the title returns to the Home screen (Apple's rule). |

### Resuming

Continue restores **exactly** where the player quit: the Crete map, a
biome map, or inside a level at the exact turn they were on (with their
undo history). The saved location is part of the slot, so it travels to
the other device.

## Settings

Per device, not synced:

- music volume
- sound-effects volume
- **handedness** (iOS): swaps the D-pad and the action buttons left and right

## Controls outside the board

- **iOS:** the existing on-screen buttons (Wait, Undo, Reset) plus a back
  control that zooms out to the biome map.
- **tvOS, Siri Remote:** no pause menu; the game is turn-based.
  **Play/Pause** opens a small action menu: **Undo, Reset, Wait**. It
  stays open after Undo and Wait (so the player can undo several times)
  and closes after Reset. **Menu/Back** is the only way out to the biome
  map (and from there to Crete, then the title).
- **Gamepads** (tvOS, iOS): Undo and Wait get dedicated buttons, so no menu
  is needed for them; Reset can stay in the menu.

## Campaign data

> **Superseded 2026-12-01** by [[the-climb]]: campaigns are zones (`zone.json`) stacked into one climb; there is no Crete map and no `biome.json` gates.

A **campaign** is a folder under `Campaigns/`; the folder name is the
**campaign slug**. The app bundles every campaign folder as raw data and
reads whichever is current (Release: the main one; Debug: chosen in the
debug menu). Switching from test data to the real game is adding a folder.

```
Campaigns/
  test/                      slug "test"
    campaign.json            title, Crete map, biome order and gates
    shore/
      biome.json             style, level order, map layout, unlock window, wreath
      shore-01.json          levels (+ .voxels boards beside them)
      shore-02.json
    stone/
      biome.json
      ...
  main/                      the real game, same shape
```

A biome folder is a level folder ([[level-tool#Level folders]]) with a
`biome.json` in it, so the editor and `theseus-level` work on the levels
unchanged. A level is in the game only if its `biome.json` lists it.

Maps are **hand-authored data**, not generated on the fly (decided
2026-11-28). Test campaigns get small hand-made maps too.

### `campaign.json`: the Crete map

| Field | Meaning |
|---|---|
| `title` | display title |
| `start` | the first biome (the tutorial) |
| `biomes[]` | `folder` (also the biome's id), `position` of its marker on the Crete map, `requires`: `{ "wreaths": n, "gold": m }`, wreaths of either color plus how many of them must be gold (both default 0) |
| `map` | the Crete map's own glue data (terrain, paths between markers, decor) |

### `biome.json`: one biome map

| Field | Meaning |
|---|---|
| `name` | display name (the id is the folder name) |
| `style` | a `BiomeCatalog` id (`"forest"`): the look of its levels and map |
| `levels[]` | `{ "id", "position" }` **in difficulty order**; the position is the level's north-west corner on the map, in tiles. Each level is `<folder>/<id>.json` |
| `window` | the unlock look-ahead (default 2; 0 = linear, for the tutorial) |
| `wreath` | the share of levels to solve to earn the biome's white wreath (default 0.6) |
| `map` | glue data between the levels: terrain, paths, decor |

### The biome map is a composition

The biome map and the level screen are **one scene at two zooms**: the
biome map is the biome's glue data plus every level's board placed at its
slot. Zooming into a level is the camera moving in, not a scene change
(this is what makes the [[zoom-overworld]] zoom seamless). The Crete map
is built the same way from `campaign.json`.

### Level boards fill any screen

A level's saved voxel board carries enough scenery to fill the whole
screen around it on **any device**, in either orientation: iPhone and iPad
(portrait only) and Apple TV (landscape). Rather than margins tuned for
tall phones, the board meshes a **square** of ground around the level,
large enough for the tallest portrait framing and the widest landscape
framing (decided 2026-11-28). The camera crops it per device. See
[[voxel-board#Full-screen framing (2026-11-27)]].

### Biome maps: images plus live motion

At map zoom each level is a **captured image** of its static board (as
[[zoom-overworld#Implementation notes]] planned); the live board replaces
it as the camera zooms in. Motion stays on top of the images:

- **Ambient effects keep playing.** Birds, drifting clouds, bobbing boats,
  spinning gears and future particles (leaves, embers, wind gusts) are
  separate pieces and animators, not part of the static volume, so they
  run live over the images. The map's glue data can add its own.
- **Shader motion** (water ripple, foliage sway, flicker, lava churn) is
  baked into an image and would freeze. Proposal: capture a second, tiny
  mask image of each voxel's motion channel alongside, and let the map
  shader shift those pixels a little (ripple, shimmer) over the image. If
  that isn't enough, liquids can stay live meshes (they're flat and cheap).

### Maps (decided 2026-11-28)

> **Superseded 2026-12-01** by [[the-climb]]: there is one map, the climb, scrolling upward through every zone; the zoom, the level on the map and the one-scene engine carry over.

- **Vertical scrolling, no pinch or zoom.** The Crete map and every biome
  map are tall maps the player scrolls up and down. Earlier biomes (on
  Crete) and earlier levels (in a biome) are at the top, later ones below.
- **The game moves the camera itself** between levels in a biome: after a
  win it zooms and pans to the next level. After the biome's **last**
  level it zooms out to the biome map, to show the finished biome, rather
  than moving on to the next biome.
- **Crete map ↔ biome map is a fade** out and in (not a zoom).
- **Generated ground, frozen in a file.** The ground between levels is
  generated from the biome's terrain and props. Tools regenerate it from
  the raw data while we iterate (props, parameters); once it looks right,
  the saved map file is used as is until the next regeneration, so it
  looks the same on every launch.
- **Paths are decorative.** The cursor (tvOS, gamepads) jumps between
  selectable levels; paths only draw the route.

#### How maps are built (2026-11-28)

- **Layout** comes from `biome.json`: each level's `position` (its
  north-west tile; y grows down the map) and the optional `map` block:
  `width`, `height` (default: the levels' extent plus 3 tiles), `seed`
  (change it to reroll the ground) and `paths` (lists of tile points;
  default: from each level's exit, down through the gap, to the next
  level's entrance).
- **Generation** (`MapBoardBuilder`, VoxelBoard): the biome's own
  `terrain` over the whole map, measuring distance to the *nearest*
  level's plinth, so the ground around a level looks as it does on the
  level's own board. Then the paths, then every level built in place by
  the standard level passes (plinth, floor, walls, doors with short
  corridors, lamps, the biome's decor around it). Mechanism pieces are
  stamped at rest; ambient pieces (gears, boats) stay pieces and keep
  moving.
- **Saved** as `<biome>/map/`: `map.json` (size, levels, fingerprint) and
  `chunk-NN.voxels`, 12-tile-tall horizontal chunks, so the game meshes
  only what's on screen. About 0.6–1.8 MB per test biome.
- **Regenerate**: `make maps` builds missing or stale maps (a map is
  stale when its layout, a level's content or the generator changes);
  `bin/theseus-level maps Campaigns/test --force --preview /tmp/maps`
  rebuilds them all and writes a top-down PNG of each for quick looks.
  The game uses a saved map as is; a missing or stale one is built in
  memory with a logged warning, and a test fails until it's saved.

#### The map screens (first version)

- **Biome map** (`OverworldUI`): the voxel map fills the width and
  scrolls vertically (a native scroll view drives the camera), under a
  header with the biome's name and stars. Each level has a marker: its
  name, a white or gold star, or a lock and dimming; the next level to
  play is outlined in gold. Tap an open level to play it.
- **Crete map** (2026-11-28, `CreteMapBuilder`): a voxel island in the
  sea, scrolling like a biome map. Each biome in `campaign.json` is a
  `position` (the center of its podium, tiles; earlier biomes higher);
  the optional `map` block sets `width`, `height`, `seed`. The island runs
  along the chain of biomes with a ragged coast (sand, grass, rock, olive
  trees), a sandy road joins each biome to the next, and at each biome a
  disc of that biome's own terrain, lamps and props surrounds a small
  checkered podium in its colors. Markers over the podiums show the name,
  levels solved (or a lock and the wreaths still needed) and both
  wreaths. Saved in `<campaign>/map/` like a biome map (the podiums are
  its "levels"); `theseus-level maps` builds it with the biome maps
  (`--biome crete` for only it). Crete ↔ biome map crossfades.
- **Navigation**: title → Crete → biome map → level, rebuilt from the
  saved location on Continue and on the iOS 48-hour resume. Each screen
  saves its location as it appears.
- **One scene** (2026-12-01, replacing the earlier two-view hand-off):
  the biome map and the level being played are a single RealityView with
  one camera and one post-process (`MapSceneController`). Every level on
  the map is a `LevelLayer` at its place, its moving pieces (spikes,
  plates, plate bars, the portcullis) posed at rest. Tapping a level
  zooms the camera down to the level screen's framing
  (`BoardFraming.play`: board fills the width with a tile beside it,
  centered between the HUD and the controls). The level's game logic (a
  `LevelPlayer`, the level screen's model without its view) starts at the
  tap, with its HUD laid out but hidden, so the zoom aims at the exact
  final framing; when the camera arrives the HUD fades in and the level's
  layer gets the actors and plays the intro right there. Any later change
  in the framing eases rather than snapping. A level's surroundings while playing are
  the real biome map. **Back** fades the HUD and zooms out; the layer
  returns to rest. **Next level** fades the HUD, pans at play zoom to the
  next level (widening mid-flight on long moves) and starts it. Resuming
  opens the map already at the level (`MapCommand.snap`). There are no
  fades between views, no snapshots and no second renderer. Map files keep
  each level's moving pieces apart from the ground
  (`<biome>/map/level-<id>.voxels`); the static board is the map's own
  geometry. A level outside a campaign (or `THESEUS_OPEN=solo:<id>` in
  Debug) still uses the standalone level screen with its own board file.
- **Chunks** mesh as they come on screen (one either side ahead) and are
  dropped once they're more than two chunks off screen. Markers (and
  scrolling) appear once the chunks on screen are drawn.
- **Controllers**: gamepads already have dedicated buttons (A waits, B
  undoes, Y restarts), as decided.
- **Apple TV**: built and shown in the tvOS Simulator (2026-11-28;
  [[game-app#Apple TV (2026-11-28)]]).
- **Not yet**: captured images for large maps. On first entry the
  Simulator can show a map's markers a moment before the map itself.

### Validation

A check (in `theseus-level` and the test suite): every listed level exists
and is solved, ids are unique across the campaign, start and gates name
real biomes, every biome can be reached with the wreaths available before
it, and slot positions don't overlap.

## Progress rules (decided 2026-11-28)

> **Superseded 2026-12-01** by [[the-climb]]: one sliding window over the whole climb (default 3); stars unchanged; wreaths and biome gates dropped.

- **Within a biome: a sliding window.** Levels unlock in difficulty
  order; level *k* (from 0) is open when `solved ≥ k − window`.
- **Stars per level:** a **white star** for solving it, a **gold star**
  for solving it in the optimal move count. Stars are worked out from the
  stored best and the level's current optimum (`solverSummary`), so
  re-tuning a level later doesn't break saves.
- **Wreaths open biomes.** Each biome awards two wreaths:
  - a **white wreath** when the set share of its levels is solved;
  - a **gold wreath** when every level in it has a gold star.

  Each biome on the Crete map requires a number of wreaths to open.

## Save data

### Slots

Three slots **per campaign** (saves of the test campaign never mix with
the main one).

A slot is a **flexible dictionary** (a JSON object), so keys can be added
later without a migration. Readers ignore keys they don't know and keep
them when writing the slot back. Starting keys:

```
{
  "version": 1,
  "created": "...", "lastPlayed": "...",
  "location": {                       // where the player is
    "tier": "level",                  // "crete" | "biome" | "level"
    "biome": "stone", "level": "stone-04",
    "history": "EEW.N",              // every turn (N E S W, . = wait), redoable ones too
    "cursor": 4                       // turns currently applied (the undo cursor)
  },
  "levels": { "stone-01": { "best": 14 }, ... }   // solved = present
}
```

Replaying the action list through the engine rebuilds the exact level
state, undo stack included. Anything derivable (stars, wreaths, which
levels are open) is computed, not stored.

### Merging

Two copies of a slot (two devices, or offline play) merge **progress** as
a union: a level solved on either copy is solved, `best` is the smaller.
**`location` is taken from the copy played most recently**, and it
overrides the other. Unknown keys: the more recent copy wins.

### Per device

Not in the slot: settings, the last-played slot (per campaign), and when
the last session ended (for the 48-hour rule).

### iCloud

- **`NSUbiquitousKeyValueStore`** (iCloud key-value storage). It runs on
  iOS and tvOS, needs no CloudKit schema, and announces the other device's
  changes. Its 1 MB / 1024-key limit is far more than three small slots
  per campaign need.
- One key per slot: `<campaign slug>.slot.<1–3>`, a JSON blob merged as
  above on every external change.
- The iPhone and Apple TV apps share the store when both entitlements name
  the same key-value store identifier.
- A local copy in Application Support is always kept (tvOS may purge
  caches; offline play needs it).
- **iCloud off or unavailable:** the game plays locally and shows a
  warning that progress won't sync; it merges when iCloud comes back.

CloudKit is the fallback if saves ever outgrow key-value storage.

## Code

Built 2026-11-28 (engine, with tests):

| Module | What |
|---|---|
| `SaveSlots` (Engine) | `JSONValue`; `SaveSlot` (the open dictionary: `campaign`, `created`, `lastPlayed`, `location`, `levels`, `best`, `recordSolve`, encode/decode); `SlotLocation`; `SaveSlot.merged`; `SaveSlotKey` |
| `Campaign` (Engine) | `CampaignManifest` / `BiomeManifest` (the files); `Campaign` (loaded, `load(from:)`, `slugs(in:)`, lookups, `newGameLocation`); `validate()` → `[CampaignIssue]`; `CampaignProgress` (stars, wreaths, open levels and biomes, `nextLevel(after:)`); `SessionHistory` (a `GameSession` to and from the history string) |

Loading throws only when `campaign.json` is unreadable; missing biome or
level files become `loadIssues` and are left out, so a half-built campaign
still opens in Debug.

| `SaveStoreManager` (Manager) | slots on disk and in iCloud key-value storage: every read and write merges both copies and writes back where they differ; deletion is a marker (`SaveSlot.deleted(at:)`) so a stale device can't bring a slot back; the other device's changes arrive by notification. Per device: last slot per campaign, last session end. The game's `Game.entitlements` names the key-value store `$(TeamIdentifierPrefix)org.fieldman.theseus` |

| `SettingsManager` (Manager) | music and effects volume, handedness, in `UserDefaults` |
| `CampaignManager` (Manager) | the current campaign (Release: `main`; Debug: the picker's choice, else `main`, else the first), the active slot, its `CampaignProgress`, slot-card summaries, `open(slot:)` (new game or continue), location and solve recording, level folders, the 48-hour resume rule. Refreshes when the save store changes |
| `TitleUI` (UI) | the title menu: Continue, New Game (slot picker with delete confirmation), Settings (volumes, D-pad side), iCloud-off warning, Debug campaign menu |
| `LevelPlayUI` (UI, changed) | plays campaign levels in their biome's style, resumes the saved turn (shown at rest), saves the location after every turn, records wins, "Next level" after a win, a back button, D-pad side from settings. Without a `CampaignManager` (tests) it plays from the level library as before |

The game's root is a navigation controller (bar hidden) on the title
screen; a level is pushed on it. Until the maps exist, a map location
plays the first open, unsolved level of its biome, and Back returns to
the title.

### Test content

`Campaigns/test/` (2026-11-28): Shipwreck Shore (3 levels, linear,
needs all for its white wreath), Stone Labyrinth (4, needs 1 wreath),
Dark Forest (3, needs 2). Levels were made with `theseus-level`
(`THESEUS_LEVELS=$PWD/Campaigns/test bin/theseus-level generate …`); the
bases sit in `_bases/`, which no `biome.json` lists. `make voxels` saves
boards for `Campaigns/` too, in each biome's `style`. A test checks every
bundled campaign validates.

Still to build:

| Module | Kind | What |
|---|---|---|
| `OverworldUI` | UI | the Crete and biome maps, composing level boards with map glue |

Also: the tvOS action menu and gamepad buttons, the level editor working
on campaign folders (it reads `Levels/` today), and hand-made map layouts
for the test campaign once the map renderer defines `map`.

## Open follow-ups

- The board-size cost of square margins (file size, load time) once
  measured.
- Whether the motion-mask trick looks good enough on biome maps.

Related: [[zoom-overworld]] · [[progression-and-overworld]] · [[biomes]] · [[level-tool]] · [[game-app]] · [[ui-and-input]] · [[open-questions]]
