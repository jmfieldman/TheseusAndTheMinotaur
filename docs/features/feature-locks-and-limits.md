---
title: Feature locks & generator limits
tags: [features, generator, editor, design]
status: implemented for spikes and weight plates 2026-11-27; multi-tile design proposed
---

# Feature locks & generator limits

How the designer and the generator share control of a level's features.
This extends the wall model (soft / locked wall / locked open, see
[[editor-generator-plan]]) to every feature, starting with spikes.

## Principles

1. **Locked means the generator never changes it.** A lock is a generator
   instruction only: the designer can still edit a locked feature directly.
2. **Unlocked features belong to the generator.** It may add, remove, move
   or reshape them, within the limits below.
3. **Limits are per feature kind**, as a range `min … max` of *unlocked*
   (generator-managed) instances. Locked instances are extra and always
   present. The default is `0 … 0`: the generator adds none, and removes any
   unlocked ones.
4. **No stacking.** The generator never puts a feature on a tile another
   feature uses (decided 2026-11-27). The data model still allows stacking
   for designer-made exceptions.
5. **Reserved space.** Locking an *empty* tile keeps it empty: the
   generator never places a feature there (like a "locked open" wall).

## Single-tile features (spikes; later ice, crumbling floor, conveyor)

| Concept | Data | Editor |
|---|---|---|
| Feature on a tile | `FeatureGrid` feature bits | Spikes tool toggles it |
| Lock | per-tile lock bit in `FeatureGrid` (covers whatever is on the tile, including nothing) | Lock tool: clicking a tile **center** toggles its lock; clicking near an **edge** still cycles the wall lock |
| Limits | `GeneratorConfiguration.featureLimits.spikes = min … max` | Generator panel: Spikes min/max steppers, with a note of how many are locked and how many unlocked ones would be replaced |

Generator, per kind:

- **Genome:** one bit per *eligible* tile (not locked, not a door tile, no
  other feature). Set means a generated feature is there. The genome now
  carries edge bits followed by feature segments.
- **Initial population:** the base level's own unlocked spikes (clamped to
  the limits), plus random layouts with a random count in `min … max`.
- **Mutation:** besides wall flips, sometimes add, remove or move one
  feature (move = remove + add elsewhere).
- **Crossover** mixes feature bits like wall bits. A **repair** step then
  restores the count to `min … max` by removing or adding at random. This
  keeps every candidate legal without special crossover operators.
- **Diversity** counts feature bits too.

## Weight plates (implemented 2026-11-27)

Plates are a single tile plus links to edges, so they got a small instance
form early: the genome carries up to 8 plate genes (tile + links). A
**locked plate** keeps its tile, links and their rest states; a **locked
linked edge** keeps that one link (and pins the plate's tile); everything
else about unlocked plates belongs to the generator within
`featureLimits.plates`, `plateLinks` and `plateLinkReach`. See
[[weight-plate]].

## The newer mechanics (implemented 2026-11-27)

- **Designer-placed mechanisms are fixed.** Gates, toggle plates and links,
  grooves, turnstiles, auto-turnstiles, moving floors and pits are never
  changed by the generator, and the edges and tiles they own leave its
  soft walls and free tiles. No lock is needed.
- **Generated tile mechanics.** Crumbling floors, ice, conveyors and
  teleporter pairs have limits like spikes (`featureLimits.crumbling`,
  `.ice`, `.conveyors`, `.teleporters`, default `0 … 0`). The generator adds
  them on free tiles (never stacked, never on the pinned Minotaur's tile).
  Unlike spikes, the level's own are kept, not replaced.

See [[mechanics-build-log]].

## Multi-tile features (proposed; not built)

Groove boxes, plates with linked walls, teleporter pairs and moving
platforms span several tiles, or tiles plus edges. A bit per tile doesn't
describe them. The proposal is to switch from per-tile bits to **feature
instances**, once the first multi-tile feature arrives:

```
FeatureInstance {
  kind: groove | weightPlate | togglePlate | teleporter | platform | spikes …
  footprint: tiles (and edges) it occupies      // used for the no-stacking rule
  parameters: kind-specific (track tiles + box offset; plate + target edges; …)
  locked: Bool                                   // the whole instance is fixed
}
```

- **Single-tile features become one-tile instances.** Existing level files
  are converted on load, the same way `features` was added
  (`Level.init(from:)` already tolerates older files).
- **Locking is per instance:** a locked groove box keeps its track, length
  and box start. A finer "lock the track but let the box start vary" can
  come later as a per-parameter lock if it's ever needed.
- **Limits stay per kind** (instance count `min … max`), plus **shape
  limits** where they matter:
  - groove: track length `minLength … maxLength`
  - plates: target count `1 … maxTargets`, and a target distance bound
  - teleporters: count of pairs
  - platforms: path length range
- **Genome = a list of instances, not bits.** Each generator-managed
  instance is a small struct (kind, anchor tile, orientation, length,
  parameters). Operators per kind:

| Kind | Add | Remove | Mutate |
|---|---|---|---|
| Groove box | random straight run of free tiles, random box offset | drop instance | slide box start, grow or shrink the track by one, shift the track |
| Weight / toggle plate | plate on a free tile plus 1–k soft target edges nearby | drop | move the plate, add, remove or move a target |
| Teleporter pair | two free tiles | drop | move one end |
| Moving platform | path over pit tiles (pits are their own feature) | drop | extend or shorten the path, change ping-pong or loop |

- **Repair** after crossover or mutation: drop instances whose footprints
  overlap (keep the older or locked one), drop instances that became
  invalid (a target edge that's now a locked wall, a track cut by a locked
  tile), then top up or trim to the count limits.
- **Crossover** picks whole instances from each parent (per kind), never
  half of one, then repairs.
- **Edges shared with walls:** a plate's target edges must be *soft* walls.
  A target edge stays generator-owned through the plate, even if the wall
  genome would flip it. Plate targets are resolved after walls.

### Why instances only then

Spikes work fine as per-tile bits, which are faster and simpler. Instances
add bookkeeping that only pays off once a feature has shape. The switch
should happen with groove boxes (the next multi-tile feature in
[[mechanic-ratings]]). Weight plates come first and are single-tile, except
that they need links to the walls they open; that question goes into the
weight-plate rules discussion.

Related: [[feature-catalog]] · [[spike-trap]] · [[level-generation-and-solving]] · [[editor-generator-plan]]
