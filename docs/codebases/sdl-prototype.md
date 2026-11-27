---
title: SDL prototype (this repo, ./SDL)
tags: [codebase]
repo: ./SDL
era: 2026-03-12 → 2026-03-20
status: abandoned in favor of Apple-native; builds; kept as reference
---

# SDL prototype (`./SDL`)

A **C11 + SDL3 + OpenGL 3.3** engine that renders the game as a voxel
diorama. It is the most complete implementation of the expanded game: **all 12
environmental features work**, plus 14 detailed design docs. It was
abandoned in Nov 2026 in favor of an Apple-native rewrite
([[apple-native-port]]). Full code survey: [[sdl-prototype-deep-dive]].

> **History note:** the code was moved into `SDL/` in one commit
> (`03a872f`, 2026-11-27). Its real history (~108 commits, 2026-03-12 → 03-20)
> lives under the old root paths, so use `git log --follow`, or check out a
> commit from before `03a872f`.

## What to carry over

| Area | Port value | Notes |
|---|---|---|
| `src/game/` (grid, turn, Minotaur, undo, 12 features; ~4k lines, no SDL/GL) | **High. Port almost 1:1 to Swift** | The feature vtable becomes a Swift `protocol`. Undo becomes value-type state copies. |
| Level JSON format | **High** | See [[level-formats#SDL JSON]] |
| `TurnRecord` + `AnimEvent` | **High (pattern)** | Resolve instantly, record typed events, replay visually, play backwards for undo. See [[turn-resolution]]. |
| Animation timings, easing, deformation recipes | Medium | Tuned numbers. See [[visual-style]] and the deep dive §3.6 / §4.1. |
| Diorama generator, AO, lightmap, outline pass | Ideas only | SceneKit/RealityKit have equivalents |
| Reversible death voxels (keyframed physics) | Medium (idea) | |
| Input buffer rules | Design-relevant | See [[turn-resolution#Input buffering]] |

## Design docs (`SDL/design/`)

| Doc | Summarized in |
|---|---|
| 00 index, 01 core mechanics | [[core-rules]], [[turn-resolution]], [[minotaur-ai]] |
| 02 visual style, 12 shadows, 13 turnstile visuals | [[visual-style]] |
| 03 level design | [[feature-catalog]], [[biomes]] |
| 04 overworld | [[progression-and-overworld]] |
| 05 UI/UX, 06 input, 07 audio, 10 platforms | [[ui-and-input]] |
| 08 engine architecture | this page, plus [[apple-native-port]] |
| 09 content pipeline | [[level-formats]], [[biomes]] |
| 11 implementation plan | status below |

These are the most thorough design writing so far. **The code is the
authority on what was actually played**: several behaviors differ from the
docs (see [[rule-variants]]).

## Status when abandoned

**Done:** all 12 features (with caveats), turn loop, undo/reset with reverse
animation, deferred win with exit hop and celebration, 3D diorama for 4
biomes, actor squash/stretch and Minotaur roll, auto-turnstile platform with
gears, outline and cel shading, death-voxel framework (squish, walk-into),
dust puffs, camera shake, input buffering, title/save/settings/test-level menus.

**Not done:** Medusa/gate/platform/manual-turnstile 3D visuals; remaining
deaths (spike impale was in progress, then petrify, pit fall); victory
overlay; progress saving (save files are UI-only); overworld; audio; touch
and tvOS input; **real level content** (only 2 tutorial levels plus one test
room per feature).

Quirk: the puzzle scene opens in a **2D debug view**. Press `C` to switch to 3D.

## Build

```bash
cd SDL && cmake -B build && cmake --build build && ./build/theseus
```

SDL3 and SDL3_ttf are fetched from `main` **without a pinned version**, so
the build may break in the future. It builds cleanly as of 2026-11-27.

Related: [[codebases-overview]] · [[sdl-prototype-deep-dive]] · [[feature-catalog]]
