---
title: Voxel art study (16 voxels per tile)
tags: [design, visual, art-direction, voxel]
status: decided as the game's look (2026-11-27); built in voxel-board
sources: [research/voxel-art/site/, https://claude.ai/artifact/U3FXbhAGKG8z3nrAEKRtrG]
---

# Voxel art study (16 voxels per tile)

An exploration of a **pure voxel** look: every surface is a unit cube, and a
tile is **16 voxels** wide. Started 2026-11-27 because the watercolor build
(`~/Downloads/wc3-board.png`, see [[watercolor-rendering]]) "seemed a little
off". This is the alternative to the watercolor decision in [[art-direction]];
**Decided 2026-11-27: this is the game's look.** The Swift port and how
it runs in the game are in [[voxel-board]].

- **Live study:** https://claude.ai/artifact/U3FXbhAGKG8z3nrAEKRtrG (one page
  per round, tabs at the top).
- **Code:** `research/voxel-art/site/`. Each round is a frozen set of ES
  modules: `page-N.js` plus `pN-engine.js`, `pN-props.js`, `pN-biomes.js`.
  `index.html` is the shell. Later rounds copy the previous files; they never
  edit an earlier page. Run it with `python3 -m http.server` in that folder
  and open `index.html#page-N` (three.js 0.160 comes from jsDelivr).

## Scale rules

All sizes are whole voxels; the walking surface is y = 0 (`FY` in code).
Source: `research/voxel-art/site/p3-engine.js`.

| Element | Voxels | Notes |
|---|---|---|
| Tile | 16 × 16, 6 deep | Two-tone checker with per-tile and per-voxel jitter |
| Grout | 1 voxel, flush | **Hairline** (north and west ring 14% darker). Ice tiles use an ice-toned ring |
| Interior wall | 2 thick × 6 high | Centered on the edge (1 voxel from each tile). 4×2 bricks, lighter cap course |
| Boundary wall | 4 thick × 8 high | 1 voxel inside, 3 outside |
| Joint | 2×2 to 4×4 | Flush with the walls that meet there, no raised post |
| Theseus | 8 × 8 × 8 | Darker 2-voxel base band, eyes on the camera side |
| Minotaur | 12 × 12 × 10 + horns | Muzzle, gold nose ring, 5-voxel L horns |
| Spike trap | 5 spikes in an X | 2×2 base, 1×1 tip, 4 high, on a 12×12 plate |
| Groove + box | groove 10 wide, 1 deep; box 10 × 10 × 10 | The box sits down in the groove |
| Gateposts | 4 × 4, 16 high | Lantern cap: cyan at the entrance, gold at the exit |
| Portcullis | 3 deep × 8 high | Rises out of floor slots behind Theseus |
| Finish line | checkerboard of 2-voxel squares | On the corridor patch just outside the exit door (the study put it on the exit tile; moved 2026-11-27). ~40% toward white / 30% toward black over the path |
| Lamps | ~20 high | One design per biome |

## Decisions from the rounds

Dated 2026-11-27, from Jason's review of each round. Also in
[[open-questions#Decided]].

- **Flat world.** Entrance and exit corridors stay at floor height and run off
  the scene. No stairs.
- **Entrance gate** rises behind Theseus after he steps on, so he can't leave.
- **Exit** = a subtle black-and-white checkerboard ("finish line") plus gold
  lanterns on its gateposts. No glowing floor. Theseus steps on, then scoots
  off along the corridor. *Revised 2026-11-27:* the checkerboard sits on the
  corridor just outside the exit door, not on the exit tile, because he wins
  by leaving the board.
- **Blocked tiles** (marked or walled on all four sides) become biome scenery.
  Neighbors merge, and blocked tiles on the edge open the boundary wall into
  the biome. "Cut into the floor" pits (the lava pit) were the favorite.
- **Grout:** hairline. **Joints:** no bump. **Glow:** a slider, used sparingly.
- **Spikes:** an X of five, not a 3×3 grid.
- **Groove:** as wide as the box; the box sits in it.
- **Props:** many, and unique per biome where possible ("a much vaster set").
  This loosens [[biomes#Generic prop kit]].

## Findings (things that didn't work)

- **A sunken grout groove reads as walls** at thumbnail size. Flush grout only.
- **A lintel or arch over a side door reads as solid wall** from a steep
  camera. Mark doors with tall gateposts instead.
- **A hanging portcullis on a side wall** is seen edge-on and vanishes. Bars
  rising from the floor (3 deep, dark, spiked) read from above.
- **Dark wall caps hide the maze.** From above you mostly see caps, so caps
  must contrast with the floor (Sanctum round 3).
- **Warm fill light turns Theseus grey.** Gameplay colors need protecting from
  biome lighting (Forge, round 1).
- **Mound-shaped blockers** (snowbanks, bush hills) looked odd. Pits and
  distinct objects (trees, columns) on sunk soil work better.

## Biomes (round 3)

The 11-biome roster from [[biomes]]. Each has its own terrain, blocked-tile
scenery, lamp and props; see `p3-biomes.js` and the prop shelves on page 3.

| Biome | Blocked tiles | Lamp |
|---|---|---|
| Shipwreck Shore | tide pool (lone tile: crate pile) | driftwood post lantern |
| Stone Labyrinth | chasm (lone tile: dais with broken column) | cyan lantern |
| Dark Forest | sunk grove, one tree per tile | glowing mushroom |
| Sunken Temple | flooded pool with lilies and reeds | teal fire pillar |
| Volcano | lava pit | brazier |
| Frozen Peaks | black water with ice floes | ice crystal |
| Bronze Workshop | gear pit | bronze tripod lamp |
| Marble Ruins | garden bed, olive tree or column | marble fire bowl |
| Underworld | Styx pit | teal brazier |
| Sky Terraces | void to the clouds (paths ride cloud banks) | floating orb |
| Minotaur's Sanctum | abyss over blood-red magma | spiked tripod brazier |

## Rendering techniques (prototype)

These are WebGL (three.js) techniques; the RealityKit port would reuse the
ideas, not the code.

- **Mesher:** one mesh per scene from a dense voxel volume; only faces next to
  empty space; per-vertex ambient occlusion (the standard 3-neighbor rule)
  with quad-diagonal flipping. Emissive voxels go in a second unlit mesh that
  feeds bloom.
- **One WebGL context:** a single renderer draws each view and copies it into
  that view's 2D canvas, so dozens of scenes fit on one page.
- **Fixed light count:** every scene gets exactly 10 point lights (padding
  with dark ones). A different count per scene forces a slow shader
  recompile.
- **Orthographic camera** at about 66° elevation; walls up to 8 voxels never
  hide actors.

## Rounds

1. Four biomes, one rule: everything is unit cubes.
2. Grout, joints, glow slider, shallow groove, blocked tiles (merge and open
   the edge).
3. All 11 biomes; flat doors with a rising portcullis; checkered exit;
   animated entrance/exit; prop shelves (~8–11 props per biome).
4. Moving elements per biome (waves, birds, leaves, lava flow, snow, gears…).
   See [[#Round 4: motion]] below.

## Round 4: motion

Every biome gets its own subtle movement (page 4, `p4-fx.js`). None of it
rebuilds the board mesh.

- **Liquids** (surf, calm water, lava, Styx, magma, icy water) are tagged per
  voxel and drawn with their own material. A shader shifts their color with
  scrolling noise **sampled once per voxel column**, so motion stays blocky.
  Surf adds crest bands that roll toward the board.
- **Particles** are instanced unit cubes: snow, wind streaks, leaves and
  petals, fireflies, dust, embers, lava bursts, smoke and steam, sparks,
  fountain spray, bubbles, soul wisps, and grit falling off pit edges.
- **Creatures** are a few boxes with flapping wings: gulls (circle, land on
  sand, take off), butterflies, birds, bats.
- **Gears** are separate voxel meshes on a pivot, so they turn. **Clouds** in
  the sky biome are separate puffs drifting in lanes beside the terrace.
- **Fire lights flicker**; their intensity follows two summed sine waves.

| Biome | Motion |
|---|---|
| Shipwreck Shore | waves rolling in with foam crests, gulls landing and taking off |
| Stone Labyrinth | dust motes, grit falling into the chasm |
| Dark Forest | falling leaves, fireflies |
| Sunken Temple | drifting light on the water, bubbles, green fireflies, teal sparks |
| Volcano | flowing lava, lava bursts, embers, vent smoke, flickering braziers |
| Frozen Peaks | snowfall, wind gusts, shimmering black water |
| Bronze Workshop | turning gears, steam, anvil and furnace sparks |
| Marble Ruins | drifting petals, butterflies, fountain spray |
| Underworld | swirling Styx, rising soul wisps, teal sparks |
| Sky Terraces | drifting clouds, wind streaks, circling birds |
| Minotaur's Sanctum | churning magma, magma bursts, rising red ash, bats |

Prototype cost: every visible view redraws at 30 fps. Shadow maps are freed
when a view scrolls off screen.

Related: [[art-direction]] · [[biomes]] · [[biome-encroachment]] · [[visual-style]] · [[open-questions]]
