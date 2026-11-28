---
title: Art direction (Nov 2026 references)
tags: [design, visual, art-direction]
status: direction — not final
sources: [~/Downloads/theseus/*.png (copied to assets/references/)]
---

# Art direction (Nov 2026 references)

> **Under review:** a pure-voxel alternative (16 voxels per tile) is being explored in [[voxel-art-study]].

Four target images from Jason, added 2026-11-27. They refine
[[visual-style]], which describes the earlier SDL voxel diorama. Rendering
techniques for the watercolor look are in [[watercolor-rendering]];
procedural biome dressing is in [[biome-encroachment]].

## Watercolor

| Boxes | Turnstiles |
|---|---|
| ![[ref-watercolor-boxes.jpg]] | ![[ref-watercolor-turnstile.jpg]] |

These look like the SDL test rooms (`test-groove-box`,
`test-auto-turnstile`) repainted. The layout, groove trenches, 12-sided
diamond-plate turnstile platforms with corner gears and hazard stripes,
lantern posts, blue start bottom-left, red Minotaur in an alcove top-right,
and exit grate bottom-right all match the SDL content. **The geometry
already exists; what changes is the shading.**

What makes them read as watercolor:

- **Paper:** a warm off-white border, visible paper grain over everything,
  and a slightly uneven, deckled edge.
- **Pigment variation:** each checker tile has a blotchy, uneven wash. Color
  pools darker at some edges and is lighter in the middle. No two tiles are
  alike.
- **Edge darkening:** pigment collects at shape boundaries, so walls,
  boxes and trenches get a darker rim.
- **Thin ink lines** on important objects (boxes, actors, walls) keep them
  readable.
- **Soft light as washes:** lantern glow appears as pale cyan circular
  blooms on the floor, not physically accurate light.
- **Flat, nearly shadowless shading.** Shadows are small and soft, and
  objects show only a darker "side" band.
- **Camera almost straight down** (about 85–90°). That's steeper than the
  SDL default of 65° and the design target of 30–40°.
- **Saturated gameplay colors** (red Minotaur, blue Theseus, orange boxes,
  yellow exit trim) over a desaturated environment.

## Voxel biomes

| Fire | Forest |
|---|---|
| ![[ref-fire-biome.jpg]] | ![[ref-forest-biome.jpg]] |

What makes them work:

- **The biome invades the board edge.** Lava, cracked stone blocks and
  braziers (fire), or dense voxel foliage (forest), surround the grid and
  **spill over the boundary**. Rubble and grass voxels scatter onto edge
  tiles, the boundary wall is broken by stone masses, and the board looks
  set *into* the world rather than on a plinth.
- **Walls keep one consistent functional look:** pale stone strips with
  slight per-block variation, **identical in both biomes**. The biome changes
  everything around the walls, never the walls. That keeps gameplay
  readable.
- **The floor checker is tinted to the biome** (warm brown, mossy green),
  with low contrast and subtle texture.
- **Light from the biome:** lava glow and braziers (warm) in fire, cyan
  lantern pillars (cool) in forest. The exit is a **glowing yellow tile**;
  the entrance is a **dark doorway in the back wall**.
- **Juice:** the Minotaur kicks up a dust or rubble puff when it lands.
- **Camera:** steep, about 70–80°, with a hint of front faces on the
  actors and pillars. Orthographic or nearly so.
- **Heavy vignette** into the biome's dark color.

## Decision (2026-11-27)

> **Superseded the same day:** the game uses the pure voxel look from the [[voxel-art-study]] (built in [[voxel-board]]). The watercolor decision below is kept for history.

**Watercolor, over cubic art.** "Voxel" meant that the art is *made of
boxes*: walls, props and actors are assembled from cubes and blocks of
varying sizes, not a uniform voxel grid. The whole scene is then shaded as
watercolor, with dark pigment edges like the watercolor references. Walls
are procedural (built from blocks, not a single mesh, as in the SDL
diorama generator), and their style can vary per biome while staying
readable as walls. The sections below are the reasoning that led here.

## The tension between them

The two references pull in different directions:

| | Watercolor | Voxel biomes |
|---|---|---|
| Edges | soft, bleeding | crisp, pixel-exact |
| Light | painted washes, almost no shadow | emissive glow, dark vignette, contrast |
| Material feel | paper and pigment | chunky blocks |
| Mood | calm, a puzzle book | atmospheric, a game world |

They're **not mutually exclusive**. Most of the watercolor look is a
shading layer (material noise plus a screen-space pass) on top of geometry,
so the same voxel biome scene can be rendered with or without it. A
prototype should build the biome geometry once and toggle the watercolor
pass, so the two can be compared directly. Possible blends:

- A watercolor pass over the voxel biomes, softening them into a painted
  diorama.
- **Watercolor for the puzzle and voxel for the world**: the board as a
  painted map, the encroaching biome as solid voxels around it.
- Watercolor as a per-biome style choice (a calm "parchment" biome).

## Consistent rules across both

These hold for both references:

1. **Gameplay elements keep functional colors** regardless of biome or
   style: blue Theseus, red Minotaur with white horns, pale walls, yellow
   exit, cyan lanterns.
2. **The camera is steep** (70–90°). Walls read as thin strips. That's
   steeper than the SDL docs proposed; see [[open-questions]].
3. **Decoration never covers gameplay information.** Encroachment stops at,
   or lies flat on, playable tiles.
4. **Light carries meaning:** warm for the goal, cool for ambience, hot for
   danger (lava is the exception, since it's ambient danger outside the board).

Related: [[visual-style]] · [[watercolor-rendering]] · [[biome-encroachment]] · [[concept-art]] · [[biomes]]
