---
title: Ideas notebook (theseus.pdf)
tags: [ideas, source]
source: ~/Downloads/theseus.pdf (17 pages; not checked in)
---

# Ideas notebook (`theseus.pdf`)

Summary of Jason's "Theseus Ideas" PDF (17 pages: 3 pages of notes, then
concept renders). The images are extracted to
`docs/assets/concept-art/` and covered in [[concept-art]].

In the PDF, a ✅ marks a rule that **"works in the world of few fixed bits for
level gen"**: the rule's state can be packed into a small, fixed-size dynamic
state, so the [[level-generation-and-solving|solver/generator]] can search it.
The PDF sketches a **64-bit dynamic state**: 8 bits for Theseus (4-bit X,
4-bit Y), 8 bits for the Minotaur ("enemy #0"), and the remaining bits for
feature state. This matches the 16×16 grid limit and the state hashing in
[[theseus-adventure-2025]].

## Movement / environment rules

| Idea | ✅ | Notes from PDF | Where it went |
|------|----|----------------|---------------|
| Gates | ✅ | Stepping on a square opens or closes a wall, possibly several walls at once | [[pressure-plate]] |
| Bridge | ✅ | A switch toggles a bridge (a whole row of squares) over water, lava or a chasm | [[pressure-plate]] (tile targets) |
| Moving tiles | ✅ | Tiles move in a pattern each step; wait on one to ride it. Assumes a rotation pattern with a few states | [[moving-platform]], [[auto-turnstile]] |
| Moving walls | ✅ | Walls shift in a pattern | [[auto-turnstile]] (partly) |
| Medusa face on wall | ✅ | Moving *toward* the face in its line of sight kills you | [[medusa-wall]] |
| Spike trap | ✅ | Activates one turn after you step on it, stays up X turns. Margin note: "check for stays up 1 turn" | [[spike-trap]] |
| Falling stone / chasm open | ✅ | A switch makes a tile inaccessible, possibly killing or disabling what is on it | [[pressure-plate]] (tile targets) |
| Weak support | ✅ | Tile crumbles when you leave it (or the Minotaur does). You could lure the enemy onto it on purpose | [[crumbling-floor]] |
| Portals | ✅ | Enter one, come out the other. "Could be walls or tiles (I think walls makes more sense)" | [[teleporter]] (implemented as tiles) |
| Locked gates | ✅ | Key somewhere on the level? | [[locking-gate]] (one-way variant, no keys yet) |
| Turnstiles | ✅ | Walls around a post; walk into a wall and it rotates around the post | [[manual-turnstile]] |
| Sokoban boxes | ✅* | *Only if the boxes run in a fixed groove, like some Zelda puzzles.* Can block enemies, weigh down switches, fill holes | [[groove-box]] |
| Conveyor belts | — | Similar to moving floors | [[conveyor]] |
| Floor switches need weight | ✅ | Waiting on them re-activates them; or push a box onto them | [[pressure-plate]] |
| Multi-switch activation | — | Must hit several switches to activate something | Not implemented. See [[open-questions]] |
| Ice | ✅ | You keep slipping each turn until you hit a wall | [[ice-tile]] |

## Enemies (beyond the Minotaur)

None of these are implemented. The [[sdl-prototype]] design docs made **one
Minotaur per level, and no other enemies** an explicit rule. See
[[enemy-ideas]].

- **Minotaur**: as normal
- **Spitting snake** (in a vase?): spits venom if you stay in its line of sight for more than one turn
- **Cyclops**: wakes up when you come into its line of sight
- **Centaur**, **Basilisk**, **Manticore**, **Spiders**: no notes
- **Harpies**: can fly over walls?

## Gamification

- **Chests / stars**: optional pickups as an expert task, ideally making the
  level *harder*. Noted as "really hard to make effective with a level generator".
- **Multiple exits**: which exits you reach decides where you can go on the
  overworld map. See [[progression-and-overworld]].
- **Tools that interact with the environment**:
  - *Whip*: swing over chasms using a log above (the log may crumble after use)
  - *Icarus boots*: don't trigger spike traps

## Graphics

- Ambient occlusion for blocky worlds (0fps.net, "Ambient occlusion for
  Minecraft-like worlds", 2013). Implemented in the SDL `ao_baker`. See
  [[visual-style]].
- Bloom / soft glow (learnopengl.com Bloom tutorial)
- Voxel editor: Goxel
- Camera studies: non-orthogonal with slight offset, non-orthogonal at 90°, and
  orthographic. See [[concept-art]] and [[visual-style#Camera]].

Related: [[feature-catalog]] · [[enemy-ideas]] · [[concept-art]]
