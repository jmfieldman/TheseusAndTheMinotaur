---
title: Open questions & decisions
tags: [hub, decisions]
---

# Open questions & decisions

A running list. When something is decided, move it to **Decided** with the
date and reasoning.

## Decided

| Date | Decision | Notes |
|---|---|---|
| 2026-11-27 | Go **Apple-native**; stop the SDL/OpenGL engine | SDL kept in `./SDL` as reference |
| 2026-11-27 | Prefer **orthographic 3D** (over pure 2D or perspective); confirmed feasible in RealityKit | [[apple-native-port#Orthographic camera in RealityKit]] |
| 2026-11-27 | Biomes use only **generic parametric props**, with no bespoke sculptures | [[biomes#Generic prop kit]] |
| 2026-11-27 | Mechanics are **unlocked** by biomes, then shared across all biomes (affinity-weighted); one look per mechanic | [[biomes#Mechanic unlocks & affinity]] |
| 2026-11-27 | Overworld = **three zoom tiers**: Crete map → biome map (all levels on one screen, freeform) → level. Back/Menu zooms out one tier; a win pans to the next level. No neighbor peeking during play. | [[zoom-overworld]] |
| 2026-11-27 | **Fog-of-war unlocks with look-ahead**: solving can open several levels; never fully stuck; biomes gated by partial completion | [[zoom-overworld#Unlocks & fog of war]] |
| 2026-11-27 | **Start and exit are always edge tiles with doors**. Win = step out through the exit door after surviving on the exit tile | [[core-rules#Entrance and exit]] |
| 2026-11-27 | The exit step-out **counts as a move**; **no legacy level import**. Doors on **any edge**, including the bottom (revised); entrance and exit chosen by the designer, may share a side, never moved by the generator | [[core-rules#Entrance and exit]] |
| 2026-11-27 | No-op actions are ignored and not counted | [[rule-variants]] |
| 2026-11-27 | **WeatherShmeather architecture** (Velocity modules, XcodeGen, Inject, UIKit-hosted SwiftUI) for the editor, and as much as possible for the iOS and tvOS games (RealityKit display). The editor is a **Mac Catalyst** app. Milestone 1 = walls + doors only | [[editor-generator-plan]] |
| 2026-11-27 | Engine core in **pure Swift** (no C), written with C-like semantics: flat value types, integer states, lookup tables, unsafe buffers in hot loops, no existentials or ARC there | [[editor-generator-plan]] |
| 2026-11-27 | **Spike rules** decided; spikes are the first mechanic | [[spike-trap]] |
| 2026-11-27 | Features may overlap in the data model; **the generator never stacks them** | [[feature-catalog#Feature overlap (decided 2026-11-27)]] |
| 2026-11-27 | **Feature locks** (per tile, including locked-empty) and **per-kind generator limits** (min…max of unlocked features, default 0…0); multi-tile features move to instances when groove boxes arrive | [[feature-locks-and-limits]] |
| 2026-11-27 | **Medusa faces**: on either side of a wall, gaze straight out until a wall (live plate doors count, the Minotaur's body blocks it); moving toward a face in its sight petrifies Theseus (a loss, stone-crumble effect); sideways, away and waiting are safe | [[medusa-wall]] |
| 2026-11-27 | **Unused elements are penalized**: a spike that never blocks the Minotaur, a plate whose doors no one passes and that never changes a Minotaur step | [[decision-interest#Unused elements (added 2026-11-27)]] |
| 2026-11-27 | **Weight plates**: down while occupied (Theseus or Minotaur); link interior edges whose wall bit is the rest state (door/gate); doors react before every movement; one plate per edge; never the entrance/exit door. Locked plate locks all its links; a locked linked edge locks that link; the generator manages unlocked plates, links and door/gate states | [[weight-plate]] |
| 2026-11-27 | Interest also scores **the player's decisions**: decision turns, trap options, lostness, plus a minimum decision share; every term is a Generator-panel dial, defaults tuned by feel | [[decision-interest]] |
| 2026-11-27 | This repo is the **main hub**; `docs/` is the research wiki | see `CLAUDE.md` |
| (all versions) | Minotaur rule: horizontal first, greedy, 2 steps, never harmed | [[minotaur-ai]] |
| (all versions) | Win is deferred until after the Minotaur's reply | [[core-rules]] |

## Open: platform & tech

- [ ] **SceneKit vs RealityKit.** SceneKit is soft-deprecated (WWDC25).
  See [[apple-native-port#⚠️ SceneKit status]].
- [ ] Target platforms: iOS, iPadOS, tvOS, macOS? visionOS?
- [ ] Minimum OS versions.

## Open: rules

- [ ] Resolve each row of [[rule-variants]] (crumbling floor timing, pit =
  block or death, manual turnstile carries Theseus?, spike timing, gate
  trigger).
- [ ] Is a wait ignored when it can't change the state?
- [ ] Feature model: flexible hooks (SDL) vs pure bit-field updates
  (Adventure2025)? See [[turn-resolution]].
- [ ] Additional enemies? They conflict with the "one Minotaur" rule
  ([[enemy-ideas]]).
- [ ] Items and tools (keys, whip, Icarus boots), multi-switch puzzles.

## Open: content & progression

- [ ] Unlock window size W and biome gate thresholds K ([[zoom-overworld#Unlocks & fog of war]]).
- [ ] Reuse the 191 theseustv levels? **Check the IP of the 100 "Original"
  levels**: they may derive from Abbott/Nelson mazes ([[origins]],
  [[level-formats]]).
- [ ] Final biome list and feature-to-biome assignment ([[biomes]]).
- [ ] Optional pickups / multiple exits ([[ideas-pdf#Gamification]]).
- [ ] Carry over theseustv save data (SHA1 IDs)? Probably not, since it's a
  new app.

## Open: visuals

- [ ] **Watercolor vs voxel biome vs a blend** ([[art-direction#The tension between them]]). Prototype both with a toggleable watercolor pass.
- [ ] Camera pitch: the Nov 2026 references are 70–90° (near top-down); the SDL docs said 30–40° and the SDL code 65°.

- [ ] Camera: fixed ortho (SDL decision) vs gently following perspective
  (theseustv)? See [[visual-style#Camera]] and [[concept-art]].
- [ ] Toon outline style (theseustv) vs matte voxel diorama (SDL) vs a blend.
- [ ] Actor faces (theseustv) in the new style?

Related: [[index]]
