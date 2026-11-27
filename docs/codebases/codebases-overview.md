---
title: Codebases overview
tags: [codebase, hub]
---

# Codebases overview

Three earlier attempts exist, plus this hub. Each one solved different parts
of the problem.

| | [[theseustv]] | [[theseus-adventure-2025]] | [[sdl-prototype]] |
|---|---|---|---|
| Location | `~/Development/theseustv` | `~/Development/TheseusAdventure2025` | `./SDL` (this repo) |
| Era | 2015 (game), 2020 (LevelGen) | Jan 2025 + Mar 2026 | Mar 2026 |
| Language | Swift 2 (+ Obj-C deps) | Obj-C library, Swift UIKit editor | C11 |
| Rendering | **SceneKit** (GLES2, toon shaders) | 2D Core Graphics (editor only) | OpenGL 3.3 voxel diorama |
| Platforms | tvOS, iOS (shipped) | iPad (editor) | macOS desktop (Steam was the plan) |
| Features | walls only; LevelGen adds gorgon, trip tile, sokoban | spikes, weak floor, groove box | **all 12** |
| Solver | ✅ retrograde BFS over (T, M), plus generator | ✅ full-state backward BFS with "interest" | ❌ none |
| Level editor | LevelGen (macOS, keyboard-driven) | iPad, 2 boards, painting | ❌ (levels are JSON) |
| Level content | **191 levels** | none saved | 2 tutorial + test rooms |
| Doors / deferred win | win checked after Minotaur turn; no doors | implicit in the solver; no doors | ✅ doors, deferred win, exit hop |
| Best thing to steal | game feel, Minotaur juice, level set, BFS solver | `int64` state packing, interest metric, mutate-and-solve loop | game logic + features, turn records, design docs |

## Lineage of ideas

```mermaid
flowchart LR
  A[Abbott / Nelson<br/>logic mazes] --> T[theseustv 2015<br/>SceneKit, solver, generator]
  T --> G[LevelGen 2020<br/>gorgon, trip tile, sokoban]
  G --> P[theseus.pdf<br/>feature brainstorm, 64-bit state]
  P --> A25[Adventure2025<br/>int64 state, spikes, weak floor, groove]
  A25 --> S[SDL 2026<br/>12 features, voxel diorama]
  S --> N[Apple-native<br/>this hub]
  T --> N
```

## Convention clash to watch

Coordinate and wall-bit conventions differ between every pair of codebases.
[[level-formats]] has the conversion table. Pick one convention for the new
project and write converters for importing legacy levels.

Related: [[index]] · [[rule-variants]] · [[apple-native-port]]
