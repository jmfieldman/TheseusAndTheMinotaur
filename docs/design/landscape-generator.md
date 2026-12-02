---
title: Landscape generator
tags: [design, voxel, climb, generator]
---

# Landscape generator

Status: **prototype** (2026-12-02) for the Stone Labyrinth, Shipwreck Shore
and Dark Forest, with blended bands between zones. The other biomes still
use their old terrain and props (and the default path tile).

## Why

The climb's ground was one flat height of noise with props scattered
around each board. Mockups the user had made (stone corridors with torch
lit alcoves; chasms crossed by bridges; a marble court with a fountain and
a mosaic) show what's missing:

1. **Height**: terraces, steps, chasms with depth, bridges.
2. **Set pieces**: two or three designed spots per screen (a shrine, a
   fountain court), not single props.
3. **Order**: walls, edges and floor patterns follow rules.
4. **Light**: warm pools around flames, cool glows in the depths.

## Tile grid

Rule for every biome (decided 2026-12-02): the landscape is built on the
levels' own tile grid, so the levels look like part of it (same size,
same lines, same look).

- A plan cell is one tile (16 voxels), aligned with every board.
- Structure follows the tile lines: wave function collapse decides each
  cell's edges, and a wall runs along a tile edge, centered on the line,
  like the levels' walls. Paths are tiles too ([[#Paths]]). Floors use one slab (or a 2 × 2 of slabs) per
  tile, grout on the tile lines.
- Set pieces take whole tiles.
- Most ground is filled with something (floor, walls, set pieces).
  Empty drops (chasms) are rare and small; too many made the climb look
  like it floats in space.

## Paths

Decided 2026-12-02: paths are part of the landscape, not a line drawn on
it.

1. **Route on the tile grid first** (`PathRouter`, `MapBoardBuilder.drawPaths`):
   A* over tiles, four directions, a heavy cost per turn (6 steps' worth)
   so paths run straight with right-angle turns, a little noise per pair
   of tiles. A path leaves its door through the corridor's tile, starts
   one tile further out, and arrives the same way at the next door. It
   keeps off boards and other doors' corridors. Stepping onto another
   path's tile costs half, so paths merge into shared trunks instead of
   running side by side. Links to the next zone are routed first, around
   their two boards only, so both zones lay the same tiles.
2. **Path tiles** (`PathTiles`): each tile records its arms (north 1, east
   2, south 4, west 8): a straight, corner, junction or end.
3. **Pinned in the collapse** (`TileStructure`): path cells are fixed to
   the tile their arms need; an arm's edge is a *path* socket, so walls
   can't cross it, but walls may run along the path's sides (a walled lane
   through a hall).
4. **Drawn by the biome** (`Biome.pathTile`): the default lays a 6-voxel
   lane of the path color along the arms. Stone fills the tile: a
   12-voxel lane of big warm slabs edged dark, on cobbles; the landscape
   keeps off the whole tile.

## Structure

`TileStructure` (shared by every biome) runs wave function collapse over
the plan's cells. A tile is a cell's four edges, each *open*, *wall* or
*path*; neighbors must agree on their shared edge. Cells outside the
landscape (boards, bands) are wildcards. The biome says which edges may
hold a wall and how likely each tile is; the result is a wall mask per
cell, drawn on the tile lines.

## Blending

Decided 2026-12-02. Between two zones of the climb, the upper zone's
frame builds the band (its bottom rows; the lower zone builds the same
rows but doesn't save them).

- **Ownership by tile** (`MapLayout.blendOwns`): every tile of the band
  and three rows above it belongs to one biome. A seeded value-noise field
  (blobs about two tiles across) is added to a ramp from the top of those
  rows to the bottom, so the lower biome reaches up in fingers and islands
  and the upper one reaches down. The last row is always the lower
  biome's.
- **Each biome builds its own tiles**: `MapBoardBuilder.build` runs the
  zone's landscape on a plan where the other biome's tiles are wildcards
  (`LandscapePlan.Part.main`), then the lower biome's landscape on the
  band's other tiles (`.blend`, with `BuildContext.with(biome:)` so its
  palette and hooks apply). Path tiles in the band are drawn by their
  tile's biome. Structure never crosses: an edge between two biomes is
  always open.
- **Spill** (`MapBoardBuilder.spillAcross`): near the boundary (20
  voxels), each biome's `spill` hook (sand, grass, gravel) strews its
  ground cover onto the other's floor, thinning with distance.
- **Seams**: where two frames meet (the band's last row, and the lower
  zone's first saved row) cells are flagged `seam`: plain ground (beach,
  glade, court), no walls, no set pieces, no spill, so the two frames'
  landscapes join without a visible line.

## Shore and Forest kits (2026-12-02)

Code: `Biomes/ShoreLandscape.swift`, `Biomes/ForestLandscape.swift`;
shared helpers in `Landscape/LandscapeKit.swift`.

- **Shore**: beach (wind ripples, shells, wet sand and foam by water),
  dunes (raised, marram grass, palms), shallows (whole tiles of water
  shelving down, foam at the edge, rocks), wreck decks (planks, tarred
  hull sides, a few holes). Structure: ship's rails round decks, dune
  fences along dunes. Set pieces: a wreck (hull ribs, mast, cargo,
  lantern), a beached rowboat with nets, a driftwood bonfire; a mast in
  the biggest shallows. Path tile: a boardwalk, planks across the way.
- **Forest**: glades (grass, tufts, flowers), groves (one tree to a tile,
  bushes on low tiles), ruins (the old checker floor, mossy), ponds (dark
  water, lilies, reeds). Structure: clipped hedges, low mossy walls
  round ruins. Set pieces: a great oak, a standing-stone ring round a
  glowing mushroom, a well. Glowing mushrooms light it (up to ten).
  Path tile: a dirt lane with stepping stones.

## Layers

The generator runs on a map frame after terrain and paths and before the
levels' own passes (`MapBoardBuilder.build`), as the biome's
`landscape(_:plan:)` hook. Each layer is deterministic for the map seed.

1. **Plan** (`LandscapePlan`): a grid of tile cells (16 voxels, aligned
   with the boards). Cells are *board* (a board's own tiles), *door* (a corridor), *path*,
   *band* (rows a neighboring zone blends or saves) or *free*. Path cells
   come from the planned paths ([[#Paths]]); only free cells get ground
   and set pieces. The row
   of cells just south of a board is *low*: nothing tall may stand there, or it would
   hide the board from the camera (it looks from the south at 66°).
2. **Regions**: free and path cells split into regions (seeded Voronoi, then tiny
   ones merged). The biome gives each a kind and a height; Stone uses
   *hall* (raised flagstones, ruined walls), *court* (base height,
   patterned floor, set pieces), *chasm* (a deep drop) and *rubble*
   (broken ground). Paths keep their height, so a path through a raised
   hall is a cut lane, and one over a chasm is a causeway.
3. **Edges**: where a region meets lower ground, a cliff face of cut
   blocks with a lip; chasm walls darken with depth.
4. **Structure, by wave function collapse** (`TileStructure` on
   `WaveCollapse`): walls on tile edges around the pinned path tiles. In
   Stone an edge may hold a wall if a hall is on one side and neither
   side is low or chasm. Posts stand where walls end, turn or meet; some
   runs get arches and torches.
5. **Set pieces** (`StoneSetPieces`): multi-cell scenes placed where a
   free rectangle of the right region fits, tall ones away from low
   cells: a statue shrine with banners and braziers, a fountain, a
   mosaic medallion, a colonnade.
6. **Dressing**: moss on wall tops, rubble at wall and cliff feet, urns,
   broken columns.
7. **Light**: every flame adds a warm point light; chasms get a faint
   cool glow at the bottom.

## Why not WFC everywhere

Wave function collapse is good at local rules (walls that meet, edges
that line up) and poor at composition: on its own it makes an even,
repetitive texture. So regions and set pieces decide the composition and
WFC only fills structure inside them.

## Stone prototype (2026-12-02)

Code: `Landscape/LandscapePlan.swift`, `Landscape/WaveCollapse.swift`,
`Biomes/StoneLandscape.swift` (VoxelBoard); hooked in
`MapBoardBuilder.build` after `drawPaths`.

- Regions of about 10 tiles; the biggest is a court, the second a hall,
  the rest mostly halls (50%), courts (25%), rubble (17%); at most one
  region of 8 tiles or fewer becomes a chasm.
- Halls sit 3 voxels above the base ground, floored with the levels'
  checker a shade darker. Walls run on the tile lines: 4 voxels thick,
  posts 6 × 6 where walls end, turn or meet, 7–12 tall with crumbling tops, in the
  levels' brick (2-high courses, 4-wide bricks) weathered darker; some
  moss and ivy, arches, torches on south faces.
- Set pieces per court, the first that fits, each once per map: shrine
  (3 × 2 tiles:
  back wall with a statue alcove, banners, braziers on a dais with steps),
  fountain (2 × 2 tiles: square basin, tiered spout, braziers), medallion
  (2 × 2 tiles: a compass rose in the paving). Courts also get a colonnade on their north edge.
- Known gaps: courts beyond the first three get no set piece; no stairs
  between heights yet.
- Rebaking images after changing generator code needs `FORCE=1`, and
  `theseus-level maps --force` (or a `MapBoardBuilder.version` bump) (the
  fingerprint covers inputs, not code; bump `MapBoardBuilder.version`
  instead to mark everything stale). A forced rebake used to bake empty
  strips (the baker showed the old images instead of meshing); fixed.

## Next

- Iterate the stone prototype against the mockups (user's review).
- Import MagicaVoxel `.vox` set pieces, so an artist can model them.
- Landscape kits for the remaining biomes (Stone, Shore and Forest have one).

Related: [[the-climb]], [[voxel-art-study]], [[biomes]].
