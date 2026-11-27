---
title: Biome encroachment (procedural dressing)
tags: [design, visual, procedural]
status: research — not prototyped
---

# Biome encroachment

How to generate the [[art-direction#Voxel biomes]] look, where lava, rubble
and foliage surround the board and spill into it, procedurally from level
data plus a [[biomes|biome]] config, without hurting readability.

## Idea: a distance field from the playable area

For every voxel cell around and inside the board, compute **d = distance to
the nearest walkable tile** (negative inside walkable tiles). Biome
"material" grows with d, broken up by noise:

```
density(p) = smoothstep(d0, d1, d(p) + noise(p) * amplitude)
```

| Zone | d | What is generated |
|---|---|---|
| Deep outside | far | full biome mass: lava sea, forest canopy, cliff |
| Border band | ≈ 0–1.5 tiles outside | **broken boundary**: stone outcrops and braziers (fire), bushes and lantern pillars (forest), voxel masses that overlap the boundary wall |
| Boundary wall | 0 | stays **functionally intact** (always blocks), but its look can be partly hidden or broken *outside* the play edge |
| Edge tiles | just inside | **flat scatter only**: rubble chips, grass voxels, embers, at most about 0.05 tall, low density, never on feature tiles |
| Interior | inside | clean floor except for biome tint and texture |
| **Impassable tiles** | inside, blocked | **islands of biome mass**: lava pool, tree cluster, collapsed stone. This is where the biome enters the level design itself |

The SDL design already has **impassable tiles rendered as biome blocking
geometry** (`SDL/design/09-content-pipeline.md` §2.4), so this generalizes
that idea outward.

## Rules that protect gameplay

1. **Walls never change their functional look across biomes.** In both
   references they are the same pale stone strips. Biome dressing may
   *touch* walls (moss on top, rubble against them) but not replace them.
2. Nothing on a walkable tile is taller than the actor's feet, and nothing
   on a walkable tile hides an entrance, exit, or feature.
3. The **entrance and exit get a clear zone**: no scatter, and their lighting
   stays dominant (warm exit glow).
4. **Deterministic:** seed from the level id (SDL used djb2(level_id) +
   xorshift32), so a level always looks the same.
5. **Light comes from the biome:** lava emissive and braziers (warm/hot),
   lanterns (cool). Place light sources on the border band at corners and
   wall ends (SDL `lantern_pillars` rules).

## Biome config additions

This extends the SDL biome JSON ([[biomes#Biome definition data]]):

```jsonc
"encroachment": {
  "mass":    { "prefab_set": ["cracked_stone_block", "lava_cell"], "d0": 1.0, "d1": 2.5, "noise_scale": 0.35, "amplitude": 0.8 },
  "border":  { "prefab_set": ["stone_outcrop", "brazier"], "density": 0.6, "max_overlap_into_wall": 0.3 },
  "scatter": { "prefab_set": ["rubble_chip", "ember"], "density": 0.08, "max_height": 0.05, "edge_tiles_only": true },
  "impassable_fill": ["lava_pool", "collapsed_stone"],
  "ambient_particles": "embers"
}
```

## Rendering notes

- Hundreds to a few thousand small voxel boxes. Merge them into a few static
  meshes per level (SDL `voxel_mesh` approach; in RealityKit,
  `MeshResource` built from merged geometry or `LowLevelMesh`), and keep
  animated pieces separate (lava shimmer, flickering braziers, swaying
  leaves).
- Lava: emissive material with slow scrolling noise, plus ember particles
  (`ParticleEmitterComponent`).
- A dark vignette into the biome's base color sells the "set into the
  world" feel.

Related: [[art-direction]] · [[biomes]] · [[visual-style]] · [[watercolor-rendering]]
