---
title: UI, input & audio
tags: [design, ui, input, audio]
sources: [SDL/design/05-ui-ux.md, SDL/design/06-input.md, SDL/design/07-audio.md, SDL/design/10-platform-targets.md]
---

# UI, input & audio

## Semantic actions

Game logic only ever sees **semantic actions**, never raw input events. This
abstraction should carry over unchanged to the [[apple-native-port]].

- **Puzzle:** `MOVE_N/S/E/W`, `WAIT`, `UNDO`, `RESET`, `PAUSE`
- **Menu:** `UI_UP/DOWN/LEFT/RIGHT`, `UI_CONFIRM`, `UI_BACK`
- **Overworld:** `OW_MOVE_*`, `OW_ENTER`, `OW_BACK`

## Bindings by platform

| Platform | Movement | Wait | Undo | Reset | Pause |
|---|---|---|---|---|---|
| Keyboard (Mac) | WASD / arrows | Space | Z / ⌘Z | R | Esc |
| Gamepad (`GCController`) | D-pad, or stick with digital threshold (flick, recenter to repeat) | A | B | Y | Start/Menu |
| iOS / iPadOS touch | **On-screen D-pad** (chosen over swipe for precision) | button | button | button | button |
| tvOS Siri Remote | clickpad directions | center click / Play-Pause | via menu | via menu | Menu |

The shipped [[theseustv]] used a custom `FakeDpad` view on iOS and the remote
clickpad on tvOS. See that page for how it handled them.

## Input buffering

Inputs pressed during animation are buffered: **last press wins**, held keys
are ignored, and a buffered action fast-forwards the remaining animation
(default 2×). Details are in [[turn-resolution#Input buffering]].

## Layout

- **iOS: portrait only.** A square game viewport at the top; D-pad (left) and
  Wait/Undo/Reset/Menu (right) below; turn counter, level name and stars in
  the controls area.
- **HUD is minimal**: turn counter and level name. **No Minotaur prediction
  hints**, since the rules are meant to be learnable.
- Death shows Undo / Reset / Quit. Undo from death plays the death animation
  in reverse.

## Audio (direction only; nothing final)

- Per-biome music that loops and crossfades between biomes. Candidate styles:
  ambient (Eno-like), Greek instrumentation (lyre, aulos, frame drum),
  minimalist puzzle, acoustic folk.
- SFX: light step (Theseus), heavier ominous step (Minotaur), thud when the
  Minotaur is blocked, per-feature mechanism sounds, win chime, loss stinger,
  rewind whoosh for undo.
- [[theseustv]] shipped with music tracks (credits in its `Audio/Music/Credits.txt`)
  and the Finch OpenAL wrapper. A port should use `AVAudioEngine`, or
  SceneKit's `SCNAudioSource` for positional sound.

## Platforms

- SDL plan: Steam first, Apple TV and iOS later; one-time purchase, no IAP or ads.
- **New direction:** Apple-only: iOS, iPadOS, tvOS, macOS (possibly visionOS).
  See [[apple-native-port]].

Related: [[progression-and-overworld]] · [[visual-style]]
