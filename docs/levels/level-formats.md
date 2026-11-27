---
title: Level formats
tags: [levels, data]
---

# Level formats

Three incompatible formats exist. The new project should use **one canonical
format** (proposal: SDL-style JSON, extended).

> **Decided 2026-11-27:** no legacy import. The new game gets new levels built
> for the new mechanics, so the older formats are reference only.

## Convention comparison

| | theseustv `[Int]` | LevelGen 2020 (Codable) | Adventure2025 tile flags | SDL JSON |
|---|---|---|---|---|
| Origin | bottom-left (data stored top row first, flipped on load) | **top-left, y down** | bottom-left (`x + 16y`) | bottom-left |
| Wall bits | N=1 **W=2 S=4** E=8 | N=1 **S=2 W=4** E=8 | N=1 S=2 W=4 E=8 (bit index = enum) | `"side"` strings |
| Wall storage | either side, OR'd | explicit, including borders | both sides (editor keeps them in sync) | one entry, mirrored on load |
| Actors / exit | cell bits T=0x10 M=0x20 Exit=0x40 | fields | Exit flag; actors live in the `int64` state | `theseus`, `minotaur`, `exit{side}`, `entrance{side}` |
| Features | — | gorgons, trip tiles, sokoban | Spikes=1<<16, WeakFloor=1<<17, GrooveH/V=1<<6/7 | `features[]` with `type` + `config` |
| Optimal moves | `bestMoves` header | computed | computed | `optimal_turns` |
| Identity | **SHA1 of the digits concatenated** | file | none | `id` string (also seeds the diorama RNG) |

## theseustv `[Int]`

```swift
// [ width, height, author(unused), bestMoves, cells... ]  rows listed TOP first
[ 5, 3, 0, 6,
  0x10, 0x08, 0x00, 0x00, 0x20,   // top row: T start, wall E, …, M start
  0x00, 0x00, 0x01, 0x01, 0x01,
  0x00, 0x00, 0x00, 0x00, 0x40 ]  // bottom row: exit at the right
```

191 levels live in `theseustv/Theseus Infinity/Models/LevelDataRaw.swift`
(Tutorial 11, Original 100, Extended 80). Saved progress is keyed by
`sha1(join(ints, ""))`. An importer should keep that hash if old saves or
thumbnails matter.

> Possible IP issue: the 100 "Original" levels may be adaptations of
> Abbott's / Nelson's published mazes ([[origins]]). Check before reusing
> them in a new commercial release. See [[open-questions]].

## SDL JSON

`SDL/assets/levels/{tutorial,test}/*.json`. Schema from `level_loader.c`
(the full per-feature config table is in [[sdl-prototype-deep-dive]] §1.8):

```jsonc
{
  "id": "test-pressure-plate", "name": "…", "biome": "mechanical_halls",
  "difficulty": 1, "optimal_turns": 99,
  "grid": { "width": 8, "height": 8 },
  "entrance": { "col": 0, "row": 0, "side": "west" },
  "exit":     { "col": 7, "row": 0, "side": "east" },
  "theseus":  { "col": 0, "row": 0 },
  "minotaur": { "col": 7, "row": 7 },
  "walls":      [ { "col": 3, "row": 3, "side": "east" } ],
  "impassable": [ { "col": 6, "row": 3 } ],
  "features": [ { "type": "pressure_plate", "position": {"col":2,"row":3},
                  "config": { "color": "blue", "targets": [ … ] } } ]
}
```

Feature `type`s: `spike_trap`, `pressure_plate`, `locking_gate`,
`auto_turnstile`, `manual_turnstile`, `teleporter`, `crumbling_floor`,
`moving_platform`, `medusa_wall`, `ice_tile`, `groove_box`, `conveyor`.

Gotchas: pressure-plate initial targets must be pre-applied in
`walls`/`impassable`; moving-platform path tiles must also be listed as
`impassable`; `difficulty` and `entrance` aren't used by the logic.

## Proposed canonical format (draft)

- SDL JSON as the base, with a `"version"` field.
- Stable explicit `id` (a UUID or slug), **not** a content hash.
- Add `solver: { optimal_turns, interest, solved_with_version }` so
  levels can be re-verified when the rules change.
- Keep logic and visuals separate: only `biome` (and maybe a decoration
  `seed`) affects visuals.
- Swift: `Codable` structs; `GameState` built from `Level`.

Related: [[state-encoding]] · [[level-generation-and-solving]] · [[codebases-overview]]
