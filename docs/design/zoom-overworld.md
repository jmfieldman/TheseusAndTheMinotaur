---
title: Zoom overworld (Crete → biome → level)
tags: [design, progression, rendering]
status: direction decided 2026-11-27 — not prototyped
---

# Zoom overworld

> **Superseded 2026-12-01** by [[the-climb]]: there are no tiers: one vertically scrolling map of every level, with zones blending into each other. The seamless zoom from the map into a level carries over.

Navigation has **three fixed zoom tiers** connected by animated orthographic
zooms. There's no free pinch or pan. Inspired by Baba Is You.

```
   Crete map  ──tap biome──▶  Biome map  ──tap level──▶  Level (live game)
  (1 screen)  ◀──back/menu──  (1 screen)  ◀──back/menu──
                                   ▲              │ win
                                   └── pan ◀──────┘  (pan to the next level,
                                                      stay at level zoom)
```

## Tier 1: Crete map

- **One screen.** A stylized island of Crete (with the Ship of Theseus
  offshore for the tutorial). Each [[biomes|biome]] is a **marker**: a
  small diorama built from that biome's generic props (a clump of trees, a
  lava cone, a snowy peak, a bronze gear) placed loosely on the island.
- Each marker shows a **progress summary** (levels solved and stars, e.g.
  `7/12 · ★ 11`) and its state: locked (fogged or clouded), available,
  completed.
- Freeform layout, hand-placed, since it's about 10 markers once.
- Tap a marker to zoom into that biome map. Back or Menu on Crete opens
  the title or settings.

## Tier 2: biome map

- **One screen with every level in the biome** (about 10–15). Each level
  appears as **a small version of itself** (its rendered snapshot) with
  completion status overlaid (stars, solved tint, locked fog).
- **Freeform layout, not a grid.** It's not hard: a biome map is just a list
  of slot positions plus path links, authored once per biome (or
  auto-placed and then nudged). The space between slots is filled by the
  biome's [[biome-encroachment]] field computed over the whole map, so it
  reads as one painted place. Render that terrain once as the biome map's
  backdrop.
- Paths between slots show the unlock structure (see below).
- Tap a level to zoom in and play. Back or Menu zooms out to Crete.

## Tier 3: level

- **Full screen for the board.** No neighboring levels peek in; small
  iPhones need every pixel.
- Back or Menu zooms out to the biome map (tier 2).
- **On a win:** Theseus walks out through the exit door, then the camera
  **pans at play zoom across the biome map** to the next level. Use a
  smooth zoom-and-pan path (slight zoom-out mid-flight, van Wijk & Nuij
  2003) if the next slot is far. The next level's actors arrive (Minotaur
  drops in, Theseus walks in through the entrance). This makes progression
  feel like moving through the map.
  - "Next level" = the next slot in the biome's authored order that is
    unlocked and unsolved. If none remain, zoom out to the biome map.
  - Optional polish: lay out slots so each level's exit side faces the next
    level's slot, so the pan continues Theseus's direction of travel.

## Why the zooms can be seamless

The biome-to-level zoom is **pixel-exact**. With a fixed-direction
orthographic camera, a snapshot rendered with the same camera direction,
lighting and pixels-per-world-unit is identical to the live board at that
scale. The level slot's snapshot quad crossfades into the live board
during the zoom without any visible pop. The [[sdl-prototype]] design relied
on the same property.

The Crete-to-biome hop isn't literally pixel-exact (a marker is a symbol,
not the biome shrunk). Use a zoom into the marker plus a crossfade to the
biome map. That's standard and looks fine.

### Implementation notes

| Concern | Approach |
|---|---|
| Scene | One world per biome map: the live level sits at its slot, other levels are snapshot quads facing the camera. Zooming = animating `OrthographicCameraComponent.scale` (interpolate in **log** space) plus camera position. |
| Snapshots | ~10–15 per biome, initial level state. Render offscreen with `RealityRenderer` (iOS 18+) and cache to disk, or pre-bake at build time (theseustv had a thumbnail mode). Memory is trivial at this count. |
| Post-processing | Capture snapshots **before** the screen-space (watercolor or vignette) pass, then run that pass on the whole frame every frame, so paper grain doesn't scale with the zoom. See [[watercolor-rendering]]. |
| Status overlays | Separate quads (stars, check, fog), so progress never requires re-rendering snapshots. |
| iPhone portrait | The biome map must fit ~12–15 boards on one portrait screen. Thumbnails will be about 80–120 pt wide: enough to recognize shape and status, not detail. Cap levels per biome accordingly. |
| Input | Tap on touch devices. On tvOS and gamepads, a **selection cursor** moves between markers or slots along the paths with the D-pad; click enters; Menu or B goes back a tier. |

## Unlocks & fog of war

> **Decided 2026-11-28:** sliding window per biome, biomes opened by wreaths, white and gold stars. See [[game-structure#Progress rules (decided 2026-11-28)]]. The draft below is kept for context.

Goal: you can't skip ahead to hard content, but **one stuck level never
blocks the whole game**. Like Baba Is You, solving a level can open several.

**Proposed rules (draft):**

1. **Within a biome: a sliding look-ahead window.** Levels are ordered by
   difficulty. Level *k* is unlocked when `solvedInBiome ≥ k − W`, with
   window **W = 2**. There are always about 3 open unsolved levels, so being
   stuck on one leaves others to try.
   - Optionally, author explicit path links (a small DAG where a level
     unlocks when **any** predecessor is solved) for a more Baba-like map.
     The window rule is the simple default; the DAG is the flexible version.
2. **Fog of war:** levels beyond the window are shown fogged. Their slot
   and silhouette are visible but not the board, so the player sees how
   much is ahead.
3. **Biome gates:** the next biome(s) unlock when **K levels** of a
   prerequisite biome are solved (e.g. 60–70%), not all of them. Crete's
   biome graph can branch so two biomes are open at once, giving another
   escape route when stuck.
4. **The tutorial (Ship)** is linear and must be completed.
5. Stars (2 = optimal) are a completionist layer. Optionally, they gate
   secret or bonus levels only, never main progression.

Mechanic unlocks follow biome unlocks ([[biomes#Mechanic unlocks & affinity]]).
With branching biomes, the generator only uses mechanics the player is
guaranteed to have unlocked on every path to that level.

## Open questions

- [ ] Zooming out mid-level: keep the in-progress state, or reset?
- [ ] The window size W, and K per biome gate.
- [ ] Sliding window or authored DAG per biome?
- [ ] Does Theseus visibly travel along the path between levels during
  the pan, or does the camera just pan?

Related: [[game-structure]] · [[progression-and-overworld]] · [[core-rules#Entrance and exit]] · [[biomes]] · [[art-direction]] · [[apple-native-port]]
