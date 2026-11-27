---
title: Origins of Theseus and the Minotaur
tags: [game, history]
---

# Origins of Theseus and the Minotaur

"Theseus" (short for **Theseus and the Minotaur**) is a *logic maze*: a maze
whose difficulty comes from movement rules, not from size. Its rules are
described in [[core-rules]].

## Lineage

| When | Who | What |
|------|-----|------|
| 1990 | Robert Abbott | First published the puzzle type in his book *Mad Mazes*. Abbott's original maze is usually cited as "Maze 14". |
| 1999 | Toby Nelson | Built a harder layout ("Maze 15"), wrote a Java applet that chained mazes together, and wrote a **maze generator** that produced most of the later layouts. |
| by 2008 | Nelson, Claude-Guy Quimper, Abbott | The public set grew to 87 layouts: 61 from Nelson's generator, 13 from Quimper's, 13 by Abbott. |
| ~2016–2019 | Jason Fieldman | **Theseus Infinity** for iOS / tvOS, with procedurally generated levels. See [[theseustv]]. |
| 2025 | Jason Fieldman | **Theseus Adventure 2025**: Objective-C level model with new environmental features, plus a level editor. See [[theseus-adventure-2025]]. |
| 2026-03 | Jason Fieldman | **SDL3 + OpenGL voxel diorama** prototype, the most complete feature set so far. See [[sdl-prototype]]. |
| 2026-11 | — | Decision to go Apple-native (SceneKit or RealityKit). This repo becomes the hub. See [[apple-native-port]]. |

## What this means for us

- The **core rule set is public and long-established**, so the
  [[core-rules|base mechanics]] are fair game. Abbott's and Nelson's specific
  layouts are not, so we use our own generated or hand-built levels (see
  [[level-generation-and-solving]]).
- Generators have been part of the genre from the start. Nelson's program
  produced most of the classic levels, which is the same approach the
  [[theseustv]] generator and solver take.

## Sources

- Wikipedia, *Theseus and the Minotaur* / *Logic maze*
- Robert Abbott, logicmazes.com: "Theseus and That Pesky Minotaur" and
  "Further Notes on the Theseus and the Minotaur Mazes"

Related: [[index]] · [[core-rules]] · [[glossary]]
