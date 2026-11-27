---
title: Glossary
tags: [hub]
---

# Glossary

| Term | Meaning |
|---|---|
| **Theseus** | the player's actor; a small blue cube. Also shorthand for the whole game |
| **Minotaur** | the AI enemy; a bigger red cube with horns. See [[minotaur-ai]] |
| **Turn** | Theseus phase → environment phase → Minotaur's 2 steps ([[turn-resolution]]) |
| **Wait** | Theseus stays put; the turn still advances |
| **Forfeited step** | a Minotaur step with no legal closing move |
| **Deferred win** | reaching the exit only wins if Theseus survives that turn's Minotaur steps |
| **Optimal / best moves** | minimum number of turns to win, from the solver. Gives 2 stars |
| **Transit / congruent step** | a solution step where the Minotaur *doesn't* move. Good levels have few ([[level-generation-and-solving]]) |
| **Interest** | Adventure2025's heuristic score of how eventful a solution is |
| **Static / dynamic state** | level geometry vs. the small per-turn state (actors + features) ([[state-encoding]]) |
| **Feature** | an environmental mechanic beyond walls ([[feature-catalog]]) |
| **Junction** | the lattice vertex shared by 4 tiles; turnstiles pivot on it |
| **Groove** | a fixed track that a box slides along ([[groove-box]]) |
| **Weak floor / trip tile** | names for [[crumbling-floor]] |
| **Gorgon** | LevelGen's name for [[medusa-wall]] |
| **Biome** | a themed world with its own palette and features ([[biomes]]) |
| **Diorama** | the visual presentation: the puzzle as a miniature on a raised platform ([[visual-style]]) |
| **Overworld** | the level-select map made of per-biome dioramas ([[progression-and-overworld]]) |
| **Virtual exit tile** | the floor just outside the exit door (SDL design) |
| **TurnRecord / AnimEvent** | SDL's log of one turn's events, replayed by the animation system |
| **theseustv / Theseus Infinity** | the shipped 2015 tvOS + iOS game ([[theseustv]]) |
| **Adventure2025** | the 2025 Obj-C library + editor ([[theseus-adventure-2025]]) |
| **SDL prototype** | the 2026 C/OpenGL voxel engine in `./SDL` ([[sdl-prototype]]) |
