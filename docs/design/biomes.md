---
title: Biomes
tags: [design, content]
sources: [SDL/design/03-level-design.md, SDL/assets/biomes/*.json, theseus.pdf]
---

# Biomes

A biome is a themed world: palette, wall and floor style, decorations,
lighting, music, and which [[feature-catalog|features]] it unlocks. All
biomes are Greek, Cretan or labyrinth themed.

## Principles (decided 2026-11-27)

1. **No bespoke sculptures.** A biome's identity comes from **palette,
   materials, a procedural encroachment field, lighting, and a small kit of
   generic parametric props** (see [[#Generic prop kit]]). Trees and rocks
   are fine; statues, skulls and detailed machinery are not.
2. **Mechanics aren't owned by biomes.** A biome *introduces* (unlocks) a
   mechanic. After that the mechanic joins a global pool, and any later
   level in any biome may use it. Biomes only **bias** which mechanics
   appear (affinity), so blends like groove boxes in the workshop happen
   naturally. See [[#Mechanic unlocks & affinity]].
3. **Each mechanic has one look everywhere**, tinted by the biome palette.
   A spike trap always reads as a spike trap; there are no per-biome
   re-skins like "thorns" or "steam vents". That's cheaper to build and
   more readable, the same rule the references follow for walls
   ([[art-direction#Consistent rules across both]]).

The total art budget is then about 12 mechanic models plus a shared prop
kit of about 10 generic props, used across every biome.

## Generic prop kit

> **Loosened (2026-11-27):** the [[voxel-art-study]] asks for many props, unique per biome where possible. The kit below is still the base.

Every prop is **parametric and procedural**: a handful of jittered boxes
with size, color and noise parameters. These are the SDL `prefabs` (≤ 24
boxes each) made parametric.

| Prop | Parameters | Used as |
|---|---|---|
| **Block cluster** | count, size range, jitter, palette | rocks, rubble, boulders, ice chunks, cooled lava, snowdrifts |
| **Column / pillar** | radius or square, height, broken top, fluting on/off | ruins, temple, marble, stalagmites |
| **Tree** | trunk height and width, canopy blob count, canopy colors | forest trees, dead trees (no canopy), palms |
| **Blob mass** | noise field, density, palette | foliage, clouds, snowbanks, coral |
| **Light post** | shape (lantern, brazier, torch), emissive color | every biome's lighting |
| **Shard** | elongation, tilt, emissive on/off | crystals, ice spikes, obsidian |
| **Plank / beam** | length, weathering | shipwreck, scaffolding, bridges |
| **Liquid plane** | color, emissive, flow speed, wave | water, lava, Styx, void, cloud sea |
| **Ground scatter** | voxel size, density, colors | grass, embers, sand, snow, gravel, petals |
| **Gear disc** (procedural, already in SDL) | radius, teeth, spin | workshop dressing |

## Proposed roster (draft 2026-11-27, for iteration)

All biomes use only the prop kit. Encroachment follows
[[biome-encroachment]].

| # | Biome | Props / encroachment | Unlocks |
|---|---|---|---|
| 0 | **Shipwreck Shore** (tutorial) | planks, block clusters, sand scatter, water plane | walls, Wait |
| 1 | **Stone Labyrinth** | columns, rubble clusters, dust scatter | [[groove-box]], [[locking-gate]] |
| 2 | **Dark Forest** | trees, foliage blobs, grass scatter, cyan light posts | [[spike-trap]], **weight plate** |
| 3 | **Sunken Temple** | columns, water plane, reed shards, moss scatter | **toggle plate**, [[conveyor]] |
| 4 | **Volcano** | lava plane, dark block clusters, braziers, ember scatter | [[crumbling-floor]], [[moving-platform]] |
| 5 | **Frozen Peaks** | snow blobs, ice shards, block clusters, snow scatter | [[ice-tile]] |
| 6 | **Bronze Workshop** | metal block clusters, gear discs, planks (scaffold) | [[manual-turnstile]], [[auto-turnstile]] |
| 7 | **Marble Ruins** (replaces Gorgon's Garden: no statues) | broken columns, foliage blobs, petal scatter | [[medusa-wall]] (the one mechanic-specific sculpt, a simple face plate) |
| 8 | **Underworld** | dark block clusters, teal braziers, Styx liquid plane, shards | [[teleporter]] |
| 9 | **Sky Terraces** | cloud blobs, marble slabs, columns | — (remix, heavy on clockwork and teleporters) |
| 10 | **Minotaur's Sanctum** | red stone clusters, braziers | — (final remix) |

Changes from the previous draft: Gorgon's Garden became **Marble Ruins**
(statues aren't generic). The Workshop's pistons and workbenches are gone
(gear discs and blocks only). Underworld has no bones. The Sanctum has no
horn sculptures.

## Mechanic unlocks & affinity

How the generator picks mechanics for a level in biome *B*:

1. **Pool** = every mechanic unlocked by *B* or any earlier biome.
2. **Featured**: in the first few levels of *B*, its newly unlocked
   mechanics are required and appear mostly alone (they teach).
3. **Mix**: later levels in *B* draw 1–3 mechanics from the pool,
   weighted by *B*'s **affinity** (● = favored, blank = allowed, ✗ = never,
   for thematic clashes).

| Biome | Groove box | Locking gate | Spikes | Weight plate | Toggle plate | Conveyor | Crumbling | Platform | Ice | Manual turnstile | Auto turnstile | Medusa | Teleporter |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Stone Labyrinth | ★ | ★ | | | | | | | | | | | |
| Dark Forest | ● | | ★ | ★ | | | | | | | | | |
| Sunken Temple | ● | | | ● | ★ | ★ | | | | | | | |
| Volcano | | | ● | | ● | ● | ★ | ★ | ✗ | | | | |
| Frozen Peaks | ● | | | ● | | | ● | | ★ | | | | |
| Bronze Workshop | ● | ● | | ● | ● | ● | | | | ★ | ★ | | |
| Marble Ruins | | ● | ● | ● | | | ● | | | | | ★ | |
| Underworld | | ● | | | | | ● | ● | ✗ | | | ● | ★ |
| Sky Terraces | | | | ● | | ● | | ● | | | ● | | ● |
| Sanctum | ● | ● | ● | ● | ● | ● | ● | ● | ● | ● | ● | ● | ● |

★ = unlocked and featured here.

Biome order doesn't have to be linear. If the overworld branches
([[progression-and-overworld]]), the unlock order follows the path the
player takes, and the generator draws from whatever that player has
unlocked. Content can be generated per path or limited to the guaranteed
unlocks.

Open questions:

- Is ~10 biomes right, or fewer and deeper (6–8)?
- Introduction order: should cheap, high-value mechanics (weight plate,
  Medusa) come earlier?
- Greek-mythic only, or broader (desert, jungle, crystal caves; all
  doable with the kit)?

## SDL candidate list (March 2026)

The earlier list from `SDL/design/03-level-design.md`, which was still
pending creative review.

| # | Biome | Look | Introduces |
|---|-------|------|------------|
| 0 | Ship of Theseus | Wooden deck, rigging, sea. **Tutorial**, at most 3 levels | basics, Wait |
| 1 | Stone Labyrinth | Sandstone/marble Cretan maze | [[groove-box]] |
| 2 | Dark Forest | Twisted olive and cypress, overgrown ruins | [[spike-trap]] |
| 3 | Mechanical Halls | Bronze gears, Daedalus automata | [[pressure-plate]], [[auto-turnstile]], [[manual-turnstile]] |
| 4 | Infernal Dungeon | Lava cracks, Tartarus | [[moving-platform]] |
| 5 | Sunken Ruins | Flooded corridors, moss | [[crumbling-floor]] |
| 6 | Palace of Knossos | Painted columns, frescoes | [[locking-gate]] |
| 7 | Catacombs | Bones, torchlight, narrow passages | — |
| 8 | Crystal Caverns | Geodes, luminescent minerals | [[ice-tile]] |
| 9 | Overgrown Temple | Jungle-reclaimed architecture | [[medusa-wall]] |
| 10 | Volcanic Forge | Hephaestus, molten channels | — |
| 11 | Celestial Observatory | Astrolabes, constellations | [[teleporter]] |
| 12 | The Minotaur's Sanctum | Final biome | — |

Not assigned to a biome yet: [[conveyor]] (it exists in the SDL code).

## Content targets (SDL design)

- About 10 levels per biome plus secret levels, 100–200 levels in total.
- Early biomes use 4×4 to 8×8 grids with few features. Later ones go up to
  16×16 with interacting features.
- Each biome introduces **at most 1–2 new features**, and its first levels
  teach them.

## Biome definition data

`SDL/assets/biomes/*.json` defines four biomes so far (stone_labyrinth,
dark_forest, mechanical_halls, crystal_caverns). Each JSON has:

- `palette`: floor_a/floor_b checker colors, wall, accent, impassable,
  platform side, back wall
- `wall_style`: stone height and width range, mortar width and darkness,
  bevel, color variation, grain, wear
- `floor_style`: subdivisions, regularity, height and color jitter
- `floor_decorations` / `wall_decorations`: density, max per tile, prefab names
  (`stone_pebble`, `floor_crack`, `wall_moss`, …)
- `lantern_pillars`: glow color, density, placement rules
- `platform`: diorama base and edge

Impassable tiles render per biome: tree trunks (forest), deep water (sunken),
lava (infernal), machinery (mechanical), crystals (caverns), rubble
(catacombs), columns (stone).

These parameters carry over directly to a Swift `Codable` biome config for
the [[apple-native-port]].

Related: [[visual-style]] · [[progression-and-overworld]] · [[concept-art]]
