---
title: Pressure plate
tags: [feature]
implemented: [sdl]
---

# Pressure plate

A floor switch that toggles linked **walls** (present ↔ absent) and **tiles**
(passable ↔ impassable, e.g. a bridge). This one feature covers several PDF
ideas: gates, bridges, falling stone / chasm opening, and floor switches.
Part of the [[feature-catalog]].

## SDL behavior

- `on_enter` by **Theseus only**. Each entry applies `action`: `toggle`
  (default), `set` or `clear`. Every target then gets
  `active = initial_active XOR toggled`.
- Re-entering toggles again. The Minotaur doesn't trigger it.
- Targets can be **anywhere** on the grid. `color` is a visual link: the plate
  and its targets share a tint.
- **Gotcha:** targets are not applied at load. The level's `walls` and
  `impassable` arrays must already match each target's `initial_active`.

## Open design ideas (PDF)

- **Weight switches**: active only while something stands on them (Theseus
  waiting, or a [[groove-box]]).
- **Multiple switches** needed to activate something.
- A tile turning impassable **while occupied** ("killing/disabling what was
  on it"). The Minotaur can't be harmed, so that case needs a rule.

Related: [[locking-gate]] · [[groove-box]]
