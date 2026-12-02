---
title: Theseus research hub
tags: [hub]
---

# Theseus research hub

The research wiki for **Theseus and the Minotaur**, Jason Fieldman's
turn-based logic-maze game, now being rebuilt as an **Apple-native** game. It
collects what earlier codebases, design docs and notes established, so new
work starts from known ground.

> **New here?** Read [[core-rules]] → [[minotaur-ai]] → [[codebases-overview]]
> → [[apple-native-port]] → [[open-questions]].

## The game

- [[origins]]: Robert Abbott's 1990 logic maze and our versions since
- [[core-rules]]: board, actors, turn, win/lose, scoring, strategy
- [[minotaur-ai]]: the horizontal-first greedy chase (identical everywhere)
- [[turn-resolution]]: phase order, feature hooks, undo, animation playback, input buffering
- [[rule-variants]]: where the implementations disagree; decisions needed

## Features (expanded game)

- [[feature-catalog]]: implementation matrix, actor interactions, state cost
- [[mechanic-ratings]]: every idea rated on interest × generator difficulty, with keep/cut verdicts
- [[feature-locks-and-limits]]: how locks and per-feature generator limits work, including the multi-tile design
- [[spike-trap]] · [[crumbling-floor]] · [[groove-box]] · [[pressure-plate]] ·
  [[locking-gate]] · [[auto-turnstile]] · [[manual-turnstile]] ·
  [[teleporter]] · [[moving-platform]] · [[medusa-wall]] · [[ice-tile]] ·
  [[conveyor]]

## Levels

- [[level-formats]]: theseustv `[Int]`, LevelGen, Adventure2025 flags, SDL JSON, proposed canonical format
- [[state-encoding]]: static/dynamic split, the 64-bit state idea
- [[level-generation-and-solving]]: BFS solvers, difficulty metrics, generators, scaling
- [[decision-interest]]: scoring levels by the player's real decisions (junctions, traps, lostness), not just the Minotaur's activity
- [[solver-scaling]]: benchmark showing the full-space solver wastes over 99% of its work; how to generate more complex levels

## Design

- [[art-direction]]: **current target look** (Nov 2026 watercolor and voxel-biome references)
- [[watercolor-rendering]]: how to build the watercolor look with shaders
- [[voxel-art-study]]: the voxel look (16 voxels per tile), decided 2026-11-27: scale rules, door and blocker decisions, 11 biomes, live study link
- [[biome-encroachment]]: procedural biome dressing that spills into the board
- [[visual-style]]: voxel diorama, camera, lighting, animation language (SDL era)
- [[concept-art]]: images from the ideas PDF
- [[biomes]]: themed worlds and their features
- [[the-climb]]: **current direction (2026-12-01)**, one vertically scrolling map of every level, zones that blend into each other, a single unlock window
- [[landscape-generator]], [[look-scorecard]]: **prototype (2026-12-02)**, the layered ground generator for the climb (regions, heights, WFC walls, set pieces, light); Stone first
- [[zoom-overworld]]: superseded by [[the-climb]]: three zoom tiers (Crete, biome map, level)
- [[progression-and-overworld]]: stars, overworld graph, tutorial, saves
- [[game-structure]]: title menu, three iCloud save slots, settings, resuming, and the campaign data and map engine (its Crete map and wreaths are superseded by [[the-climb]])
- [[ui-and-input]]: semantic actions, platform bindings, HUD, audio

## Ideas

- [[ideas-pdf]]: summary of `theseus.pdf` (features, enemies, gamification, graphics)
- [[enemy-ideas]]: snake, cyclops, harpies… and tools (whip, Icarus boots, keys)

## Codebases

- [[codebases-overview]]: side-by-side comparison and lineage
- [[theseustv]] (shipped 2015, SceneKit): [[theseustv-deep-dive]]
- [[theseus-adventure-2025]] (Obj-C state library + editor): [[theseus-adventure-2025-deep-dive]]
- [[sdl-prototype]] (C/OpenGL, all 12 features): [[sdl-prototype-deep-dive]]

## Planning

- [[apple-native-port]]: SceneKit vs RealityKit, proposed structure, port map
- [[editor-generator-plan]]: the Swift core, solver, editor and generator in phases (phases 1–4 built)
- Code architecture guide: `docs/engineering/ARCHITECTURE.md`
- [[level-tool]]: `bin/theseus-level`, the command-line tool to create, solve, edit and generate levels in bulk; `Levels/` subfolders
- [[mechanics-build-log]]: how the remaining mechanics were built (2026-11-27), and the calls awaiting review
- [[game-app]]: the iPhone game (RealityKit board, input, turn playback); tvOS later
- [[voxel-board]]: level → saved voxel scenery (build passes, biome hooks, `.voxels` files), baked-light rendering, shader and ambient motion
- [[open-questions]]: decisions made and pending
- [[glossary]]

## Sources

| Source | Location |
|---|---|
| Shipped game + LevelGen | `~/Development/theseustv` |
| Adventure2025 library + editor | `~/Development/TheseusAdventure2025` |
| SDL prototype + 14 design docs | `./SDL` (`SDL/design/`) |
| Ideas PDF | `~/Downloads/theseus.pdf` (images copied to `assets/concept-art/`) |

## Wiki conventions

See `docs/README.md`.
