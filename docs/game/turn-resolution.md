---
title: Turn resolution & animation playback
tags: [game, rules, architecture]
---

# Turn resolution & animation playback

How one turn is computed (logic), then shown (animation). The core rules are
in [[core-rules]].

## Reference order: SDL `turn_resolve`

This is the most complete implementation (`SDL/src/game/turn.c:225-497`).

```
turn_resolve(grid, dir | WAIT, record):
  theseus_on_exit = false

  ── Phase 1: Theseus ──
  if dir != WAIT:
    pre = run on_pre_move hooks on ALL features      // KILL > SLIDE > OK
    if pre == KILL → LOSS_HAZARD (turn_count++)       // Medusa
    if move blocked:
       if some feature's on_push consumes it → "pushed", turn continues
                                                      // groove box, manual turnstile
       else → BLOCKED: turn_count unchanged, undo snapshot popped, nothing else runs
    else:
       if pre == SLIDE → ice slide (collision + hazard checked at each tile)
       collide? → LOSS_COLLISION
       on hazard? → LOSS_HAZARD
  if Theseus on exit tile → theseus_on_exit = true   // deferred win

  ── Phase 2: Environment ──
  for f in features (level-file order): f.on_environment_phase()
  hazard? → LOSS_HAZARD ; collide? → LOSS_COLLISION

  ── Phase 3: Minotaur ──
  step 1 → collide? → LOSS_COLLISION
  step 2 → collide? → LOSS_COLLISION
  turn_count++

next input:
  if theseus_on_exit and alive → forced hop through the exit door,
                                  door locks behind him, WIN
                                  (no env/Minotaur phase, no turn_count++)
```

### Feature hook surface (SDL `FeatureVTable`)

| Hook | When | Triggered by |
|---|---|---|
| `blocks_movement(who, from, to)` | inside `grid_can_move`, source and target cell | both actors |
| `on_pre_move(from, to, dir)` → OK/KILL/SLIDE | before Theseus moves; all features | Theseus |
| `on_enter` / `on_leave` | after an actor changes cell | both (each feature filters) |
| `on_push(from, dir)` → consumed? | when Theseus's move is blocked; first consumer wins | Theseus |
| `on_environment_phase` | Phase 2, array order | — |
| `is_hazardous(col,row)` | after Theseus's move and after the environment phase | Theseus only |
| `snapshot_save/restore` | undo | — |

A Swift port can turn this into a `protocol Feature` with default no-op
methods.

## Swift engine order with every planned mechanic (decided 2026-11-27)

The user left the environment order to Claude's judgement; this is the
order. Mechanics not yet implemented are marked *(planned)*.

```
── Phase 1: Theseus (move or wait) ──
  Medusa: moving toward a face in its sight → petrified (loss)
  push?   groove box (planned): box moves along its groove, Theseus steps in
          manual turnstile (planned): walls rotate, Theseus stays; blocked
            if a sweeping wall would push the Minotaur
  blocked by a wall, pit/chasm or immovable box → free no-op, nothing runs
  leave:  crumbling floor (planned) collapses into a pit at once
          locking gate (planned) locks at once as he crosses it
  land:   ice (planned) slides him on; raised spikes or the Minotaur → loss
          teleporter (planned) moves him to its pair
          toggle plate (planned) pressed; weight plates follow positions
  wait on a crumbling floor (planned) → falls (loss)

── Phase 2: Environment, fixed order ──
  1. spikes: last turn's raised spike drops; the tile Theseus left (or
     waited on) rises (waited on → loss)
  2. auto-turnstiles rotate, carrying actors (planned)
  3. moving floors advance one tile, carrying riders (planned)
  4. conveyors push Theseus, then the Minotaur, once each (planned);
     arrival effects fire (teleporter, plates)
  after any carry or push: the two actors together → loss

── Phase 3: Minotaur, 2 steps ──
  each step reads live walls (weight and toggle plates); pits, chasms,
  boxes and raised spikes block; he may cross intact crumbling floors,
  teleports, locks gates, presses plates
  reaches Theseus → loss
```

Why this order: spikes first because they only react to Theseus's own
move. The carriers (turnstiles, then floors) never share tiles with other
features, so their relative order only fixes what the player sees. Conveyors
go last so an actor carried onto a belt this turn isn't also pushed; it is
pushed next turn. All environment changes happen before the Minotaur, so he
always replies to what the player can see.

## Alternative: Adventure2025 (folded environment)

`stateAfterMovingTheseus` moves Theseus, then calls **every feature's
update with (from, to, movement)**. Each feature writes only its **own bit
field**, so the environment step is order-independent by construction. The
Minotaur's moves never touch feature bits. That makes the whole turn a pure
function `Int64 → Int64`, which suits the solver well
([[state-encoding]]).

The trade-off: features can only react to *Theseus's* movement, not to the
Minotaur's, and the order-dependent interactions SDL allows (a conveyor
pushing onto a teleporter that arms a spike) are harder to express.

> **Open design decision:** keep SDL's flexible hook model, or constrain
> features to a "pure function of Theseus's move plus own state" model so
> the solver stays tractable? Most likely answer: the hook model in a value-type
> `GameState` that is still hashable, so the solver can run on it. See
> [[open-questions]].

## Undo

| | theseustv | Adventure2025 | SDL |
|---|---|---|---|
| Storage | linked list of dynamic snapshots, one per Theseus step and one per Minotaur step | client-side (the state is a single `int64`) | stack of full snapshots: positions, **all walls + impassable flags**, feature positions and state blobs (cap 512) |
| Animation | each Minotaur step reversed, then the Theseus step | — | the recorded `TurnRecord` played **in reverse** at 2× |
| After death | allowed | — | allowed; the death animation reverses first |
| After win | not allowed | — | allowed |

With a value-type `GameState`, undo is just a `[GameState]` stack.

## Animation playback

**Logic resolves instantly. The view replays a typed event log.** SDL's
`TurnRecord` holds Theseus from/to, Minotaur start/after1/after2, teleport
flags, and up to 32 `AnimEvent`s:

| Phase | Events |
|---|---|
| Theseus | `THESEUS_HOP`, `THESEUS_ICE_SLIDE` (waypoints, hit_wall), `THESEUS_TELEPORT`, `THESEUS_PUSH_MOVE` + `BOX_SLIDE`, `TURNSTILE_ROTATE` (manual) |
| Theseus effects | `FLOOR_CRUMBLE`, `GATE_LOCK`, `PLATE_TOGGLE` |
| Environment | `SPIKE_CHANGE`, `AUTO_TURNSTILE_ROTATE`, `PLATFORM_MOVE`, `CONVEYOR_PUSH` |
| Minotaur | step 1, step 2 (+ `MINOTAUR_TELEPORT`) |
| Win | exit hop → gate slam → celebration loop |

Durations (seconds): hop 0.15, Minotaur step 0.15, ice 0.06/tile, teleport
0.10 + 0.10, push 0.15, crumble 0.15, gate 0.12, plate 0.10, spike 0.25,
auto-turnstile 0.25, platform 0.20, conveyor 0.15. theseustv used 0.16 s for
Theseus and 0.272 s per Minotaur step.

In SceneKit, `TurnRecord` → `[SCNAction]` sequence (or an async timeline).

## Input buffering

From SDL `input_buffer.c` and design doc 01 §10. This is a feel rule worth keeping:

- While an animation plays, a **fresh** press is stored. **Last press wins.**
  Held keys are ignored.
- Move, Wait, Undo and Reset can be buffered. Pause acts immediately.
- Once something is buffered, the rest of the animation **fast-forwards**
  (user setting 1–4×, default 2×; stacks with the 2× undo speed).
- When the animation ends, the buffered action runs. If nothing is buffered,
  a direction held since before the window repeats.
- Buffered input is not validated in advance: buffering a move into the
  Minotaur kills you.
- After death, only Undo and Reset are accepted.

theseustv had a simpler single-slot queue (last input wins), replayed after
the Minotaur finished.

Related: [[core-rules]] · [[feature-catalog]] · [[state-encoding]] · [[sdl-prototype-deep-dive]]
