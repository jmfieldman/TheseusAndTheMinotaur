---
title: Mechanic ratings (interest × generator difficulty)
tags: [features, design, decisions]
status: draft 2026-11-27, for discussion
---

# Mechanic ratings

Every movement, environment, enemy and tool idea from [[ideas-pdf]], plus
the variants that appeared in code, scored on two axes so we can prune.

## Rubric

**Interest (1–5, higher is better)**: how much new puzzle depth it adds.
The main factor is **how much it changes the Minotaur's options**: features
that block, move or redirect him, or that the player can use against him,
create the richest puzzles. Mechanics that only affect Theseus are weaker.
Readability matters too (can the player predict it?).

**Generator difficulty (1–5, higher is harder)**: the cost to a solver and
generator.

- **State growth:** how many *reachable* states it adds (see
  [[solver-scaling]]). Stateless or position-derived features cost about
  nothing; independent monotonic state is exponential.
- **Placement search space:** linked parts (a plate and its targets, a key
  and its gate) make random mutation much less likely to produce something
  meaningful.
- **Rule edge cases:** interactions with the Minotaur, other features, undo.

## Movement & environment

| # | Mechanic | Interest | Gen. difficulty | Notes | Verdict |
|---|---|---|---|---|---|
| 1 | **Weight plate**: active only while something stands on it | **5** | **1** | No state at all; it's derived from positions. Theseus waiting on it, a box on it, or **the Minotaur standing on it** holds a door open. That makes Wait and Minotaur positioning central. Wasn't implemented anywhere yet. | **Keep (top pick)** |
| 2 | [[spike-trap]] | 4 | 1 | Temporary wall against the Minotaur right after Theseus steps off. Measured as nearly free (16 spikes ≈ 4 spikes in reachable states). | **Keep** |
| 3 | [[medusa-wall]] | 4 | 1 | Stateless direction ban that changes routes. Cheap and readable. | **Keep** |
| 4 | **Toggle plate**: one family covering the PDF's *gates*, *bridge* and *falling stone / chasm* | 4 | 2–3 | 1 bit per plate, but the generator must choose **targets**, a big placement space. Constrain it (targets within N tiles, or must lie on the solution path). Drop "kills the occupant" (the Minotaur is immune). **2026-11-27: plates come alone or in colour-coded pairs**, one raising the linked walls and the other lowering them. | **Keep as one family** |
| 5 | [[groove-box]] | 4 | 3 | Movable wall that blocks the Minotaur; also a weight for plates. State is the product of track lengths. | **Keep** (≤ 3 boxes) |
| 6 | [[manual-turnstile]] | 4 | 2 | Reshapes walls on demand; 2 bits each. Readability risk: the player must see which way it turns. | **Keep** |
| 7 | [[crumbling-floor]] (weak support) | 4 | **4** | One-way routes that burn bridges. **True exponential**: 12 floors = 18.7 M reachable states. **Decided 2026-11-27: Theseus only** (a more controlled experience); waiting on it drops him into the chasm. | **Keep with a budget** (≤ 6 per level) |
| 8 | [[conveyor]] | 3 | 1 | Stateless. Interesting because it **moves the Minotaur**, dragging him out of position. | **Keep** |
| 9 | [[ice-tile]] | 3 | 1 | Stateless. Only affects Theseus, so less Minotaur interplay. | **Keep** (one biome) |
| 10 | [[teleporter]] (tile pairs) | 3 | 1 | Stateless. The Minotaur teleporting makes his greedy chase non-local: powerful but hard to read. | **Keep** (late game) |
| 11 | **Clockwork**: [[auto-turnstile]], moving walls, [[moving-platform]] | 3 | 2 | If every periodic element runs on the turn counter, the whole family shares **one global phase** (lcm of periods) instead of state per feature. Carrying actors makes the Minotaur's movement confusing. | **Keep, one biome** |
| 12 | [[locking-gate]] (one-way) | 3 | 2 | 1 monotonic bit; the Minotaur can lock himself out. A minor spice. | **Keep (minor)** |
| 13 | Wall portals (PDF's preferred portal form) | 3 | 2 | "Closer to Theseus" becomes ambiguous for the Minotaur across a portal edge. | **Defer** |
| 14 | Multi-switch (hit several to open) | 2 | 3 | Tends toward fetch quests; many bits plus a large placement space. | **Defer** |
| 15 | Timed trip tile (LevelGen: reopens after N turns) | 3 | 3 | A counter per tile; overlaps crumbling floor. | **Cut** (or one-off) |
| 16 | Locked gate + key | 2 | 3 | A fetch quest that's weak with the Minotaur chase; inventory bits; linked placement. | **Cut** |

## Enemies

| Idea | Interest | Gen. difficulty | Notes | Verdict |
|---|---|---|---|---|
| Spitting snake (line-of-sight timer) | 3 | 2 | Stationary; effectively a timed [[medusa-wall]]. Adds a counter. | **Maybe** (as a Medusa variant) |
| Cyclops (wakes on line of sight, then chases) | 4 | **4** | A second chaser: +8 bits plus an awake bit, and two AIs to reason about. Breaks the "one Minotaur" rule. | **Defer** (endgame idea) |
| Harpies (fly over walls) | 2 | 3 | Ignoring walls removes the core strategy. | **Cut** |
| Centaur, Basilisk, Manticore, Spiders | — | — | No mechanics defined. Basilisk could be a moving Medusa. | **Park** |

## Tools & gamification

| Idea | Interest | Gen. difficulty | Notes | Verdict |
|---|---|---|---|---|
| Multiple exits (pick your overworld route) | 3 | 2 | The solver just runs once per exit. Supports branching progression. | **Cut** (2026-11-27) |
| Optional pickups (chests/stars harder than the base solve) | 3 | 4 | The PDF itself says it's hard to generate. Needs "optimal with pickup" ≫ "optimal without". | **Defer** |
| Whip (swing over a chasm) | 2 | 3 | An inventory item with niche geometry. | **Cut** |
| Icarus boots (ignore spikes) | 2 | 2 | Removes a mechanic rather than adding one. | **Cut** |

## Takeaways

- **Best value:** weight plates, spikes, Medusa, conveyors. They're
  stateless or nearly so, and each changes how the Minotaur chase plays out.
- **Worth their cost:** toggle plates, groove boxes, turnstiles, crumbling
  floor (with a budget).
- **One look per mechanic, used in every biome.** Each mechanic keeps a
  single canonical model tinted by the biome palette, with no per-biome
  re-skins. Biomes unlock mechanics but don't own them. See
  [[biomes#Mechanic unlocks & affinity]].
- A notable gap: almost nothing lets the player **use the Minotaur's weight
  or position** as a tool. Weight plates fill it, and the "Minotaur
  crumbles floor" variant helps too.

Related: [[feature-catalog]] · [[solver-scaling]] · [[biomes]] · [[enemy-ideas]] · [[rule-variants]]
