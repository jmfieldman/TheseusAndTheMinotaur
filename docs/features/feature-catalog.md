---
title: Feature catalog
tags: [features, hub]
---

# Feature catalog

Environmental features beyond walls: the "expanded game". Every feature must
be **deterministic, visible/predictable, introduced gradually**, and must
**never harm the Minotaur** (it may only block or carry him). Origins of each
idea: [[ideas-pdf]].

> Ratings and keep/cut verdicts for every idea: [[mechanic-ratings]].

## Feature overlap (decided 2026-11-27)

The **level data model allows several features on one tile**, so later
exceptions stay possible. The **generator never stacks features**: its
mutation operators only place a feature on a tile that has none. The
designer can still stack features deliberately in the editor.

## Implementation matrix

Every row except the ideas row is implemented in the Swift engine, solver,
and editor as of 2026-11-27 ([[mechanics-build-log]]).

| Feature | Kind | Ideas PDF | theseustv / LevelGen | Adventure2025 | SDL | Biome (SDL plan) |
|---|---|---|---|---|---|---|
| [[spike-trap]] | tile | ✅ | — | ✅ | ✅ (+ Swift engine) | Dark Forest |
| [[crumbling-floor]] | tile | ✅ "weak support" | ✅ "trip tile" (LevelGen) | ✅ "weak floor" | ✅ | Sunken Ruins |
| [[groove-box]] | tile entity | ✅ sokoban-in-groove | ✅ free sokoban (LevelGen) | ✅ | ✅ | Stone Labyrinth |
| [[weight-plate]] | tile → edges | ✅ weight switches | — | — | — (Swift engine) | Mechanical Halls |
| [[toggle-plate]] (Swift version of [[pressure-plate]]) | tile → edges | ✅ gates, bridge, falling stone, weight switches | — | — | ✅ | Mechanical Halls |
| [[locking-gate]] | edge | ✅ locked gates | — | — | ✅ | Palace of Knossos |
| [[auto-turnstile]] | junction | ✅ moving tiles/walls | — | — | ✅ | Mechanical Halls |
| [[manual-turnstile]] | junction | ✅ turnstiles | — | — | ✅ | Mechanical Halls |
| [[teleporter]] | tile pair | ✅ portals | — | — | ✅ | Celestial Observatory |
| [[moving-platform]] (moving floor tile) | tile over pits | ✅ moving tiles | — | — | ✅ | Infernal Dungeon |
| [[medusa-wall]] | wall, line of sight | ✅ Medusa face | ✅ "gorgon" (LevelGen) | — | ✅ (+ Swift engine) | Overgrown Temple |
| [[ice-tile]] | tile | ✅ | — | — | ✅ | Crystal Caverns |
| [[conveyor]] | tile | listed (no ✅) | — | — | ✅ | — |
| [[pit]] (impassable tile) | tile | (bridge/chasm) | — | `Hole` flag, no behavior | ✅ | all |
| Multi-switch, keys, whip, Icarus boots, extra enemies | — | ideas | — | — | — | see [[enemy-ideas]] |

## Actor interaction matrix

From the SDL design (§3.4), with code differences marked †.

| Feature | Theseus triggers | Minotaur triggers | Deadly to Theseus | Blocks Minotaur |
|---|---|---|---|---|
| Spike trap | step on, then leave or wait | no | when up | when up |
| Pressure plate | step on | no | no | no |
| Locking gate | pass through | pass through | no | after locked |
| Auto-turnstile | automatic (carried) | automatic (carried) | indirectly | indirectly |
| Manual turnstile | push a wall | no | no | no |
| Teleporter | step on | step on | no | no |
| Crumbling floor | leave / wait | no | after collapse († SDL: blocks) | after collapse |
| Moving platform | rides | rides | gap is deadly († SDL: blocks) | gap blocks |
| Medusa wall | move toward it | no | yes | no |
| Ice | step on (slides) | no (walks normally) | no | no |
| Groove box | push along groove | no | no | yes |
| Conveyor | stand on (pushed) | stand on (pushed) | no | no |

## State cost (for the solver)

| Feature | Dynamic state | Bits (approx.) |
|---|---|---|
| Spike trap | up/down (+ armed, + countdown if `up_turns` > 1) | 1–3 |
| Crumbling floor | intact / stepped / collapsed | 1–2 |
| Groove box | offset along the track | ⌈log₂ len⌉ |
| Pressure plate | toggled | 1 |
| Locking gate | locked | 1 |
| Auto-turnstile | rotation 0–3 (carried features make it worse) | 2 |
| Manual turnstile | rotation 0–3 | 2 |
| Moving platform | path index + direction | ⌈log₂ len⌉ + 1 |
| Teleporter, ice, conveyor, Medusa | none | 0 |

See [[state-encoding]] and [[level-generation-and-solving#Scaling]].

Related: [[rule-variants]] · [[turn-resolution]] · [[biomes]]
