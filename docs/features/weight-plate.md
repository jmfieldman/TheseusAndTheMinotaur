---
title: Weight plate
tags: [feature, mechanic]
status: rules agreed 2026-11-27; implemented 2026-11-27
---

# Weight plate

A floor plate that is **down while anyone stands on it**, and while down
flips the walls linked to it. It's the top pick in [[mechanic-ratings]]: no
extra solver state (pressure follows from where the actors stand), and it
lets the player use the **Minotaur's weight** as a tool. It's the
"weight switch" from [[pressure-plate]]; toggle plates (latching) are a
separate, later mechanic.

## Rules (agreed with the user 2026-11-27)

1. **Pressed while occupied.** A plate is down while Theseus or the
   Minotaur stands on it (later, groove boxes too).
2. **A plate links to interior edges.** A link's *rest state* is the edge's
   own wall bit: a wall at rest is a **door** (opens while pressed); an
   opening at rest is a **gate** (closes while pressed). Links are edges
   only, so nothing can be crushed.
3. **Doors react instantly.** Walls are re-evaluated before every single
   movement: Theseus's move, then each of the Minotaur's two steps, each
   with the actors where they stand at that moment. If the Minotaur steps
   onto a plate with his first step, the door is open for his second.
4. **One plate per edge.** A plate may link several edges; an edge belongs
   to at most one plate.
5. **Placement.** Not on the entrance or exit tile, not stacked on another
   feature by the generator, and links are interior edges only, so a plate
   can **never affect the entrance or exit door** (decided 2026-11-27).
6. **Waiting on a plate** holds it down; it's a real turn when the
   Minotaur moves.

## Locks and the generator (agreed 2026-11-27)

- **Locked plate** (tile lock on the plate): the plate, all its links and
  their rest states are fixed.
- **Locked connection** (edge lock on a linked edge, wall or open): that one
  link and its rest state are fixed; the plate keeps its tile, but its other
  links stay generator-managed.
- **Unlocked plates belong to the generator**, within
  `featureLimits.plates` (default 0…0, like spikes). It adds, removes and
  moves plates, adds, removes and moves links (within a reach of the plate,
  `plateLinkReach`, default 3), keeps each plate's generator links within
  `plateLinks` (default 1…2), and flips each link's rest state (door ↔
  gate) through the ordinary soft-wall bits.

## Look

Each plate and its links share a tint (cycled per plate). A door is drawn
as a tinted wall; a gate as a thin tinted dashed outline; pressed plates
sink. Starting point; to be judged by feel.

## Implementation

See [[feature-locks-and-limits]] for the shared lock model, and
`docs/engineering/ARCHITECTURE.md` for where the code lives.

Related: [[feature-catalog]] · [[pressure-plate]] · [[spike-trap]] · [[mechanic-ratings]]
