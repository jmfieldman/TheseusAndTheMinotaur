---
title: Concept art & visual studies
tags: [ideas, visual, source]
---

# Concept art & visual studies

Images extracted from [[ideas-pdf|theseus.pdf]] into `docs/assets/concept-art/`.
Analysis and decisions are in [[visual-style]].

## Camera studies (pages 3–5)

Early blocky prototype: red Minotaur cube with white horns, blue Theseus cube,
dark low walls, light floor inside a tall boxed room.

| Non-orthogonal, slight offset | Non-orthogonal, 90° | Orthographic |
|---|---|---|
| ![[01-camera-offset-perspective.jpg]] | ![[02-camera-90deg-perspective.jpg]] | ![[03-camera-orthographic.jpg]] |

The PDF puts the labels *between* the images, so which caption belongs to
images 2 and 3 is our best reading. The [[sdl-prototype]] later settled on
**orthographic at ~30–40° elevation**.

## Voxel feature prototype (pages 6–7)

A cream floor, an orange line (possibly a conveyor or bridge edge), scattered
yellow dots (likely a path or trail), a green groove/box, a turnstile corner,
a tree, and the exit with its checkered flag. Soft AO-style shadows.

![[04-voxel-proto-perspective.jpg]]
![[05-voxel-proto-topdown.jpg]]

## Maze prototype (page 8)

Dark voxel walls of varying thickness, with a green tree and a colored
multi-segment wall. Close to the theseustv look, but voxel-based.

![[06-maze-proto-walls.jpg]]

## "Island" prototype (pages 9–10)

A small checkerboard floor floating on blue water or void, with rough stone
walls around Theseus and the Minotaur. Strong blue drop shadows. This
experiments with the edge of the diorama and with a stone wall material.

![[07-island-proto-topdown.jpg]]
![[08-island-proto-perspective.jpg]]

## Mood pieces (pages 11–17)

These look like AI-assisted paintings over the same layout: the
Minotaur and Theseus boxed in at lower left, a dark entrance doorway at top
left, a glowing yellow exit doorway at top right, a raised dais with a
pressure plate at top center, stairs at lower right, and lantern pillars on
the sides. They define the **diorama target look**.

| Forest (pixel) | Forest (voxel) | Forest ruins A | Forest ruins B |
|---|---|---|---|
| ![[09-mood-forest-pixel.jpg]] | ![[10-mood-forest-voxel.jpg]] | ![[11-mood-forest-ruins-a.jpg]] | ![[12-mood-forest-ruins-b.jpg]] |

| Mechanical Halls (bronze/gears) | Stone (checker floor) | Stone (flagstone floor) |
|---|---|---|
| ![[13-mood-mechanical-halls.jpg]] | ![[14-mood-stone-checker.jpg]] | ![[15-mood-stone-flagstone.jpg]] |

### Recurring visual vocabulary

- **Actors stay as simple primitives** (a red cube with horns, a blue cube),
  even inside highly detailed environments. Readability comes first.
- **Entrance** is a dark doorway and **exit** is a lit (golden) doorway, both on
  the back wall. This matches the door rules in [[core-rules#Entrance and exit]].
- **Lantern pillars** with a cyan glow mark the corners and sides.
- **Low walls** are built from stacked stone blocks.
- **Checkerboard floors** keep the grid readable.
- Biome dressing (moss, vines, gears) sits **outside** the playable area.

Related: [[visual-style]] · [[biomes]] · [[ideas-pdf]]
