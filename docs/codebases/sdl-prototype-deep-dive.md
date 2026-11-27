---
title: SDL prototype deep dive
tags: [codebase, reference]
repo: ./SDL
surveyed: 2026-11-27 at 03a872f
---

> Detailed survey notes on the C code. Summary page: [[sdl-prototype]]. The design docs live in `SDL/design/`.

# SDL/C Prototype — Code Notes (for SceneKit port)

Source: `/Users/jasonfieldman/Development/TheseusAndTheMinotaur/SDL` (read-only survey, Nov 2026).
All paths below are relative to `SDL/` unless noted. Line numbers refer to the tree at commit `03a872f`.

~23k lines of C11. Breakdown of the biggest files: `scene/puzzle_scene.c` 4381, `engine/anim_queue.c` 1992,
`render/diorama_gen.c` 1584, `render/renderer.c` 1171 (embedded GLSL), `render/voxel_mesh.c` 1147,
`render/death_anim.c` 985. Game logic (`src/game/**`) is ~4k lines and is the cleanest, most portable part.

---

## 0. TL;DR — what is worth carrying over

| Area | Value for SceneKit port | Notes |
|---|---|---|
| `src/game/` (grid, turn, minotaur, undo, features) | **High — port nearly 1:1 to Swift** | Pure, deterministic, no SDL/GL. Feature vtable → Swift protocol. |
| Level JSON format | **High — keep as-is** | Simple, already used by 16 level files. A few semantic gotchas (below). |
| `TurnRecord` + `AnimEvent` | **High (pattern)** | "Resolve instantly, record events, replay visually; replay in reverse for undo." Maps directly onto SCNAction sequences. |
| anim_queue timings/easings, deformation recipes | Medium (reference numbers) | Durations, easing choices, squash/stretch params are tuned values. |
| Voxel diorama generator / AO / lightmap | Low–medium (ideas only) | Hand-rolled GL pipeline; SceneKit has built-in equivalents (SSAO, lightMap, shader modifiers, SCNTechnique). |
| Death voxel scatter with reversible keyframes | Medium (idea) | Neat: physics recorded as keyframes so undo can rewind the explosion. |
| Engine (state stack, input buffer) | Low–medium | Input-buffer rules are design-relevant; the rest is replaced by UIKit/SpriteKit/SceneKit plumbing. |

---

## 1. Game logic (`src/game/`)

### 1.1 Grid model — `game/grid.h`, `game/grid.c`

- **Coordinates:** `col` increases W→E, `row` increases S→N; row 0 is the bottom / camera-facing row (`grid.h:11-13`). Direction deltas in `feature.h:51-56` (`NORTH = row+1`, `EAST = col+1`).
- **Direction enum:** `DIR_NORTH=0, DIR_SOUTH, DIR_EAST, DIR_WEST, DIR_COUNT, DIR_NONE=-1` (`feature.h:30-37`). Note the order N,S,E,W (not clockwise).
- **Size limit:** 1..16 in each dimension (`grid.c:9`). Boundary walls are set automatically on creation (`grid.c:25-33`).
- **Cell** (`grid.h:27-32`): `bool walls[4]`, `bool impassable`, up to 8 linked `Feature*`.
- **Walls are per-edge but stored on both cells**; `grid_set_wall` mirrors to the neighbour (`grid.c:66-80`). Out-of-bounds sides always report walled (`grid_has_wall`, `grid.c:83-87`).
- **Grid** also holds: Theseus/Minotaur positions, entrance (col,row,side), exit (col,row,side), flat feature array (max 128), metadata (`level_id`, `level_name`, `biome`, `optimal_turns`), `turn_count`, `level_won`, `level_lost`, `theseus_on_exit` (deferred win flag), and `active_record` (the TurnRecord features push events into during resolution).
- **`grid_can_move(grid, who, col, row, dir)`** (`grid.c:91-132`), in order:
  1. wall on the source edge → blocked
  2. target out of bounds → blocked
  3. target `impassable` → blocked (**this runs before any feature hook**, which matters for pits — see features)
  4. any `blocks_movement` hook on a feature in the TARGET cell
  5. any `blocks_movement` hook on a feature in the SOURCE cell
  - It does **not** consider the other actor — walking into the Minotaur is legal and is a loss, not a block.
- **`grid_move_entity`** (`grid.c:134-167`): sets new position first, then fires `on_leave` for features in the old cell, then `on_enter` for features in the new cell (so hooks see the actor already at the new location).
- Features are stored in a flat array (evaluation order = level-file order) and linked per-cell; after anything moves a feature, `grid_rebuild_feature_links()` re-links (`grid.c:215-230`).
- Win/loss helpers: `grid_entities_collide` (same tile), `grid_theseus_on_hazard` (any `is_hazardous` feature linked to Theseus's cell).

### 1.2 Feature plug-in interface — `game/feature.h`

`FeatureVTable` (`feature.h:71-172`) — every hook optional:

| Hook | Called | Who triggers |
|---|---|---|
| `blocks_movement(self, grid, who, from, to)` | inside `grid_can_move` (source and target cell features) | both actors (and pushes) |
| `on_pre_move(self, grid, from, to, dir)` → `PREMOVE_OK / KILL / SLIDE` | before Theseus's move, for **all** features in the grid | Theseus only |
| `on_enter(self, grid, who, col,row)` | after an actor enters the feature's cell | both |
| `on_leave(self, grid, who, col,row)` | after an actor leaves the feature's cell | both |
| `on_push(self, grid, from, dir)` → bool consumed | when Theseus's move is blocked, for **all** features in the grid, first consumer wins | Theseus only |
| `on_environment_phase(self, grid)` | environment phase, every feature in array order | — |
| `is_hazardous(self, grid, col,row)` | after Theseus's step(s) and after environment phase | affects Theseus only |
| `snapshot_size/save/restore` | undo | — |
| `destroy` | teardown | — |

Factories are registered by string name: `feature_registry.c` calls `level_loader_register_feature("spike_trap", spike_trap_create)` etc. for 12 types. Factory signature: `Feature* create(int col, int row, const cJSON* config)`.

**Swift mapping:** a `protocol Feature` with default no-op implementations, value-type state where possible (makes undo a struct copy instead of blob serialization).

### 1.3 Turn resolution — `game/turn.c` (`turn_resolve`, lines 225-497)

Fixed order per turn. `record` (TurnRecord) is optional and only feeds animation.

```
turn_resolve(grid, dir /*DIR_NONE = wait*/, record):
  grid->active_record = record
  grid->theseus_on_exit = false

  ── Phase 1: Theseus ──
  if dir != NONE:
     pre = run_pre_move_hooks(all features)        // KILL beats SLIDE beats OK (turn.c:98-116)
     if pre == KILL: lost, turn_count++, result LOSS_HAZARD → done   (Medusa)
     if !grid_move_entity(THESEUS, dir):
         if try_push(all features, first consumer wins)  → "pushed", continue turn
         else → TURN_RESULT_BLOCKED → done (turn_count NOT incremented; caller pops the undo snapshot)
     else:
         if pre == SLIDE: ice_slide_with_waypoints()  (collision/hazard checked at every slid tile)
         else push HOP event
         if collide(Theseus, Minotaur) → LOSS_COLLISION
         if theseus_on_hazard → LOSS_HAZARD
  (wait: nothing)

  check_exit_deferred(): if Theseus is ON the exit tile → theseus_on_exit = true   (turn.c:203-210)

  ── Phase 2: Environment ──
  for f in features (array order): f.on_environment_phase()
  if theseus_on_hazard → LOSS_HAZARD
  if collide → LOSS_COLLISION

  ── Phase 3: Minotaur ── (two calls to minotaur_step, each followed by collision check)
  step1; record after1 + teleport info; collide? → LOSS_COLLISION
  step2; record after2 + teleport info; collide? → LOSS_COLLISION
  turn_count++ → CONTINUE
done:
  if lost: theseus_on_exit = false
  grid->active_record = NULL
```

Key semantics:
- **Blocked moves are free.** `TURN_RESULT_BLOCKED` aborts before env/Minotaur; the scene pops the undo snapshot it pushed (`puzzle_scene.c:525-529`). Only "push" interactions consume a blocked move.
- **Hazards are checked for Theseus only at: after his move (or each ice-slide tile), and after the environment phase.** There is no hazard check after Minotaur moves (Minotaur is immune; Theseus doesn't move in that phase).
- **Push success skips the post-move collision/hazard checks** in phase 1; a push that puts Theseus on a bad tile is caught after the environment phase instead.
- **Deferred win** (`turn_check_deferred_win`, `turn.c:8-78`): reaching the exit *tile* (not stepping through the door) sets `theseus_on_exit`. Env + Minotaur still run that turn. At the start of the *next* input, if still alive and still on the exit tile, the scene calls `turn_check_deferred_win`, which synthesizes a TurnRecord: hop to a virtual tile outside the grid (exit + exit_side delta) and a `GATE_LOCK` event; it then seals the exit with a wall. `turn_count` is not incremented for this forced step. So the player must *survive* one Minotaur phase on the exit tile.
- **turn_count** increments on every completed or losing turn (not on blocked turns, not on the forced exit hop). Stars: 2 if `turn_count <= optimal_turns`, else 1 (`puzzle_scene.c:997-1001`).

### 1.4 Minotaur AI — `game/minotaur.c` (84 lines, complete)

Classic rule, exactly:

```c
bool minotaur_step(Grid* g):
  h = (mino.col < th.col) ? EAST : (mino.col > th.col) ? WEST : NONE
  v = (mino.row < th.row) ? NORTH : (mino.row > th.row) ? SOUTH : NONE
  if h != NONE && !is_exit_move(h) && grid_can_move(MINOTAUR, h): move h; return true
  if v != NONE && !is_exit_move(v) && grid_can_move(MINOTAUR, v): move v; return true
  return false   // forfeit this step (stays put)
```

- **Horizontal priority, always.** No pathfinding, no lookahead, no randomness, no other tie-break. If horizontal is blocked (or already aligned) try vertical; if both fail the step is wasted.
- Two steps per turn; each step recomputes h/v against Theseus's current position (Theseus doesn't move during the Minotaur phase, but the Minotaur's own position changes).
- `is_exit_move` (`minotaur.c:28-38`): Minotaur may not move from the exit tile in the exit direction. (Redundant in practice since leaving the grid is out-of-bounds anyway, but documents intent.)
- Minotaur goes through `grid_can_move`, so walls, impassable tiles and feature `blocks_movement` hooks apply; and through `grid_move_entity`, so `on_enter`/`on_leave` hooks fire for it (teleporters, locking gates, conveyors-by-position, etc.). Features individually decide whether to ignore the Minotaur (spikes, plates, crumbling floor do).
- Note: `turn.c` calls `minotaur_step` twice directly (to record per-step positions); `minotaur_take_turn` (`minotaur.c:68-84`) is an equivalent unused convenience.

### 1.5 Undo — `game/undo.h`, `game/undo.c`

- Snapshot per turn, pushed **before** `turn_resolve`; the TurnRecord produced by the turn is attached afterwards (`undo_store_turn_record`) so undo can play the animation **in reverse** before restoring.
- `UndoSnapshot` (`undo.h`) captures: actor positions, `turn_count`, `level_won/lost`, `theseus_on_exit`, **all cell walls + impassable flags** (needed because plates/gates/turnstiles/crumbling/platforms mutate the grid), every feature's `col,row`, and a packed blob of per-feature state from `snapshot_save`.
- Separate `initial` snapshot for Reset.
- Depth is fixed `UNDO_MAX_DEPTH 512`; when full the oldest is dropped via `memmove` (`undo.c:185-190`) — header comment says "unlimited" but it is capped.
- After restore, `grid_rebuild_feature_links()` re-links features by position.
- **Known gap:** conveyor anti-chaining uses file-static globals (`conveyor.c:20-21`) that are *not* snapshotted. After undo, replaying the same `turn_count` can skip a conveyor push. Port should make this per-turn transient state.
- Undo/reset are allowed from the win/loss result screen (`puzzle_scene.c:403-462`); a death animation is reversed first, then the turn animation reversed, then the grid restored.

### 1.6 `tile_physics` — `game/tile_physics.c`

Render-support query (lives in game/ but only used by death-voxel physics). `tile_physics_query(grid, biome, col,row)` → `{surface_y, is_pit, is_impassable}`:
- OOB → pit; impassable cell → pit if any feature on it reports `is_hazardous` (collapsed floor), else a solid block.
- Conveyor cell and all four cells of an auto-turnstile → `surface_y = 0.10` (raised platform).
- Any groove-track cell → `surface_y = -biome.groove_trench.trench_depth`.
- `tile_physics_has_wall` treats solid impassable neighbours as walls (pits are not walls); `tile_physics_wall_coord` returns inner wall face using `WALL_THICKNESS 0.20`.
- Duplicates render constants (`CONVEYOR_HEIGHT`, `WALL_THICKNESS`) — a smell, flagged in the file itself.

### 1.7 Animation events — `game/anim_event.h`

`AnimEvent` is a tagged union recorded into `TurnRecord.events[32]`:

| Type | Phase | Payload |
|---|---|---|
| `THESEUS_HOP` | THESEUS | from/to |
| `THESEUS_ICE_SLIDE` | THESEUS | up to 16 waypoints, `hit_wall` (slide ended on ice against a wall vs slid off onto normal floor) |
| `THESEUS_TELEPORT`, `MINOTAUR_TELEPORT` | THESEUS (mino's phase field is unused; it's matched by type) | from tile → to tile |
| `THESEUS_PUSH_MOVE`, `BOX_SLIDE` | THESEUS | Theseus step + box from/to |
| `TURNSTILE_ROTATE` (manual) | THESEUS | junction, cw, actor moves |
| `FLOOR_CRUMBLE`, `GATE_LOCK`, `PLATE_TOGGLE` | THESEUS_EFFECT | tile, gate side, toggled |
| `SPIKE_CHANGE` | ENVIRONMENT | extended bool |
| `AUTO_TURNSTILE_ROTATE` | ENVIRONMENT | junction, cw, actor from/to for both actors |
| `PLATFORM_MOVE` | ENVIRONMENT | platform from/to, which actors ride |
| `CONVEYOR_PUSH` | ENVIRONMENT | actor, direction |

`TurnRecord` (`turn.h:46-71`) additionally stores Theseus from/to/moved/pushed, Minotaur start/after1/after2/steps, per-step teleport flags/tiles, and the result. This is a very good shape for a SceneKit port: the model returns a `TurnRecord`, the view layer builds an `SCNAction` sequence from it.

### 1.8 Level loader and file format — `game/level_loader.c`

cJSON parse (1 MB limit). Unknown feature `type` → warning, skipped. Missing keys default to 0 / NONE.

**Schema** (all levels in `assets/levels/{tutorial,test}/*.json`, 16 files):

```jsonc
{
  "id": "test-pressure-plate",          // string, also seeds diorama RNG (djb2)
  "name": "Pressure Plate Test",
  "biome": "mechanical_halls",          // → assets/biomes/<biome>.json (visual only)
  "difficulty": 1,                       // present in files, NOT read by loader
  "optimal_turns": 99,                   // star threshold
  "grid": { "width": 8, "height": 8 },   // required; 1..16
  "entrance": { "col": 0, "row": 0, "side": "south" },  // metadata only (no wall removed)
  "exit":     { "col": 7, "row": 0, "side": "east" },   // boundary wall on that side is removed
  "theseus":  { "col": 0, "row": 0 },
  "minotaur": { "col": 7, "row": 7 },
  "walls": [ { "col": 3, "row": 3, "side": "east" } ],  // each sets + mirrors one edge
  "impassable": [ { "col": 6, "row": 3 } ],             // solid / pit cells
  "features": [
    { "type": "pressure_plate",
      "position": { "col": 2, "row": 3 },
      "config": { ...type-specific... } }
  ]
}
```

Sides are the strings `"north" | "south" | "east" | "west"`.

**Per-feature `config` keys (as parsed by code):**

| type | config | defaults |
|---|---|---|
| `spike_trap` | `initial_active: bool`, `up_turns: int>=1` | false, 1 |
| `pressure_plate` | `color: str`, `action: "toggle"/"set"/"clear"`, `targets: [{type:"wall"/"tile", col,row, side?, initial_active: bool}]` | "blue", toggle |
| `locking_gate` | `side: dir` | east |
| `auto_turnstile` | `junction_col, junction_row`, `direction: "cw"/"ccw"` | position, cw |
| `manual_turnstile` | `junction_col, junction_row` | position |
| `teleporter` | `pair_id: str` (exactly two features share an id) | "default" |
| `crumbling_floor` | none | — |
| `moving_platform` | `path: [{col,row}...]` (≤32), `mode: "pingpong"/"loop"`, `initial_index` | pingpong, 0 |
| `medusa_wall` | `side: dir` (wall it's mounted on — visual only), `facing: dir` (LOS direction) | north / south |
| `ice_tile` | none | — |
| `groove_box` | `groove: [{col,row}...]` (≤32), `initial_pos: {col,row}` | position |
| `conveyor` | `direction: dir` | east |

Example — moving platform (`assets/levels/test/test-moving-platform.json`): path tiles are *also* listed in the top-level `impassable` array (they are pits; the platform makes its current tile passable).

**Format gotchas a port must respect (or fix):**
1. Junction convention for turnstiles: junction `(jc, jr)` is the lattice vertex shared by tiles NW=`(jc-1,jr)`, NE=`(jc,jr)`, SE=`(jc,jr-1)`, SW=`(jc-1,jr-1)`. `position` is ignored once `junction_*` is given.
2. Pressure-plate targets are **not applied at load**. The level's `walls`/`impassable` arrays must already match each target's `initial_active`. (In the test level, the wall `(3,3,east)` is listed in `walls` and has `initial_active: true`.)
3. Moving-platform start tile is listed as impassable and only becomes passable after the first environment phase (`make_current_passable` is only called in `mp_on_environment_phase`) — a bug: the platform's starting tile is unenterable on turn 1.
4. `difficulty` and `entrance` are effectively unused by logic.
5. Several test levels reference biomes that have no JSON (`sunken_ruins`, `overgrown_temple`, `palace_of_knossos`, `celestial_observatory`) → fallback defaults are used.

Levels shipped: `tutorial/tutorial-01.json` (4×4, walls only), `tutorial-02.json` (spikes), and one `test/test-<feature>.json` per feature plus `test-biome-stone/forest`. No real puzzle content exists; most `optimal_turns` are 99.

---

## 2. Features (`src/game/features/`) — rules as implemented

Status legend: **Working** = logic complete and exercised by a test level; caveats listed.

### spike_trap — Working (`spike_trap.c`)
State: `up_turns`, `active_remaining` (>0 = spikes up), `arm_turn` (-1 = not armed).
- `on_enter` (Theseus only): if retracted and not armed, `arm_turn = turn_count`.
- `on_environment_phase`: if up → `active_remaining--`, emit retract event at 0. Else if armed and `turn_count > arm_turn` → fire: `active_remaining = up_turns`, emit extend event.
  - Net effect: step on in turn T (safe). In turn T+1 the spikes fire during the env phase, killing Theseus if he waited there. They stay up through env phases until `up_turns` decrements finish (with `up_turns=1`, they're up during T+1's Minotaur phase and T+2's Theseus phase, then retract in T+2's env phase).
- `is_hazardous` while up; `blocks_movement` for the **Minotaur only** while up (Theseus may walk onto active spikes and dies).
- Minotaur never arms it. `initial_active: true` starts it up for `up_turns`.

### pressure_plate — Working (`pressure_plate.c`)
- `on_enter` (Theseus only): `toggle` flips `toggled`; `set` forces `toggled=false`; `clear` forces `toggled=true`. Then for every target: `active = initial_active XOR toggled` → wall present / tile impassable.
- Fires every time Theseus enters (re-stepping toggles again). Minotaur does not trigger. Emits `PLATE_TOGGLE` (THESEUS_EFFECT). `color` is visual association only.
- Can toggle any wall/tile anywhere (not limited to adjacency). See gotcha 2 above.

### locking_gate — Working (`locking_gate.c`)
- Unlocked: no effect on movement. `on_leave` (**any actor**, Minotaur included): if the actor left the gate cell through `gate_side`, lock: set a real wall on that edge (mirrored) and emit `GATE_LOCK`.
- Locked: wall blocks both directions; `blocks_movement` additionally blocks leaving through that side.
- Only *leaving the gate's own cell outward* locks it; entering the cell through that edge does not. (Not truly "one-way" before locking — both directions pass.)
- The exit door reuses the same visual/event when Theseus wins.

### auto_turnstile — Working (`auto_turnstile.c`)
- Each env phase rotates the 2×2 block around the junction 90° (cw: NW→NE→SE→SW→NW).
- Rotation copies **all four walls of each of the 4 tiles** (including the block's outer perimeter edges, which are shared with neighbours) to the destination tile with the direction rotated; everything is cleared first, then re-applied.
- Actors on the 4 tiles are carried (positions snapshotted first, no cascade); no `on_enter`/`on_leave` fire.
- **Other features on the 4 tiles are carried too** (their `col,row` updated, links rebuilt).
- No collision check inside; the env-phase collision/hazard check catches outcomes.
- Stateless for undo (walls/positions are snapshotted by undo generically).
- Rendered as a separate rotating platform mesh with gears (see §3).

### manual_turnstile — Working, diverges from README (`manual_turnstile.c`)
- `on_push` only: Theseus must be on one of the 4 junction tiles, there must be a wall on his push side, and the push direction must be one of the two "junction-facing" directions for that tile (table at `manual_turnstile.c:113-123`):
  - NW: East→CW, South→CCW; NE: South→CW, West→CCW; SE: West→CW, North→CCW; SW: North→CW, East→CCW.
- Rotates the walls exactly like auto_turnstile, then **moves Theseus to the destination tile** (README says he doesn't move — code is authoritative). Minotaur on those tiles is **not** carried, and other features are not carried (unlike auto).
- Consumes the turn (env + Minotaur still run). Minotaur cannot trigger.

### teleporter — Working (`teleporter.c`)
- `on_enter` (both actors): find the other teleporter with the same `pair_id`, move the actor there instantly, emit `THESEUS_TELEPORT` or `MINOTAUR_TELEPORT`, fire `on_enter` of other features at destination (e.g. arm a spike) but not the paired teleporter (re-entrancy flag → no chaining).
- Exception: if the Minotaur lands on a teleporter that Theseus occupies, it does not teleport (squash takes precedence).
- No destination occupancy check: Theseus teleporting onto the Minotaur → collision loss after the move; Minotaur teleporting onto Theseus → collision loss after that step.
- Also triggered by conveyor pushes and by the Minotaur's AI steps; a Minotaur teleport can occur on step 1 or 2 (recorded per step in TurnRecord).

### crumbling_floor — Working, diverges from design (`crumbling_floor.c`)
- States: INTACT → STEPPED (`on_enter`, Theseus only) → COLLAPSED (`on_leave`, Theseus only). Collapse happens **immediately on leave** (THESEUS_EFFECT, not env phase); sets `cell.impassable = true`, emits `FLOOR_CRUMBLE`.
- COLLAPSED: `is_hazardous` true; `blocks_movement` true for Minotaur. Because `impassable` is checked first in `grid_can_move`, Theseus is simply **blocked** (free move), not killed — the "let Theseus enter and die" branch is dead code.
- **Not implemented:** design says waiting on a crumbling tile collapses it and kills Theseus. Currently waiting is safe forever.
- Minotaur walking over it has no effect.

### moving_platform — Working with bugs (`moving_platform.c`)
- Path of up to 32 tiles; all path tiles are pits (must be listed `impassable` in the level). `current_index` tile is passable.
- Env phase: mark current tile impassable, advance (`pingpong` reverses at the ends; `loop` wraps), mark new tile passable, move the feature, **carry any actor on the old tile** (no hooks fire), emit `PLATFORM_MOVE`.
- `blocks_movement`: Minotaur blocked from non-platform path tiles; `is_hazardous`: path tile without platform. In practice Theseus is also blocked from pits by `impassable`, so stepping into a gap is a free blocked move, not a death (design says death).
- Bug: start tile impassable until first env phase (gotcha 3).
- Not handled: carrying an actor into the other actor (caught by env collision check), platform paths crossing other features.

### medusa_wall — Working (`medusa_wall.c`)
- `on_pre_move` (Theseus only): if the move direction is **opposite** the Medusa's `facing` (i.e. moving toward the face) and Theseus's *current* tile is in line of sight → `PREMOVE_KILL` before moving.
- LOS: starts at the feature's own cell, walks in `facing` until a wall or the grid edge (`medusa_wall.c:29-60`). Impassable tiles and actors do **not** block LOS — only walls.
- Moving sideways or away is safe; standing still is safe. `side` is unused in logic (only for where the face is drawn). Minotaur immune.
- Only checked at the start of Theseus's move (not along an ice slide, not when carried by turnstile/platform/conveyor).
- No 3D visual yet (2D marker only) — death animation `DEATH_PETRIFY` falls back to generic scatter.

### ice_tile — Working (`ice_tile.c` + `turn.c:145-193`)
- `on_pre_move` returns `PREMOVE_SLIDE` iff Theseus is moving **onto** this tile. Turn then performs the normal step and continues stepping in the same direction while the current tile is ice and the next move is allowed; it stops on the first non-ice tile (slides off by one) or against a blocker while on ice (`hit_wall`).
- Collision and hazard are checked at every slid-to tile (slide into active spikes = death).
- Moving from ice onto normal floor is a normal hop. Minotaur, conveyors, platforms do not slide. Pushes are not attempted when the slide is stopped.
- Waypoints capped at 16 for animation.

### groove_box — Working (`groove_box.c`)
- Box occupies one tile on a fixed track (`groove`). `blocks_movement` → blocks **both actors** from entering the box tile.
- `on_push` (Theseus): the pushed-into tile is the box; destination = box + dir must be on the groove, no wall between, not impassable, not another groove box. Then box moves one tile, Theseus steps into the vacated tile (fires `on_leave`/`on_enter` manually), emits `BOX_SLIDE` + `THESEUS_PUSH_MOVE`.
- Gaps: destination occupancy by the **Minotaur** is not checked (box can be pushed onto the Minotaur's tile); other blocking features at the destination are not checked. Minotaur cannot push.
- Groove tiles render as recessed trenches (`tile_physics`, diorama). Failed push into a box plays a "bump" animation in the scene (no state change).

### conveyor — Working with undo bug (`conveyor.c`)
- Env phase: if Theseus (then Minotaur) stands on this conveyor and wasn't already conveyed this turn, and `grid_can_move` allows, move one step via `grid_move_entity` (hooks fire — can arm spikes, teleport, lock gates, collapse crumbling floor). Emits `CONVEYOR_PUSH`.
- Anti-chaining: each actor at most one conveyor push per env phase, tracked by static `s_*_conveyed_turn` globals (not undo-safe; see 1.5). Note features are evaluated in array order, so whether an actor pushed onto a later-in-array conveyor gets pushed again is blocked only by this guard.
- Blocked conveyor = actor stays. Being pushed into the other actor → collision loss after env phase.
- Raised 0.10 platform with scrolling belt shader in 3D.

### Cross-feature interactions worth preserving
- Auto-turnstile carries other features (e.g. a spike on a turnstile tile moves with it).
- Conveyor/teleporter/gate/spike/plate hooks all fire on conveyor-driven moves because conveyors use `grid_move_entity`; turnstile/platform carries do not fire hooks.
- Ice slide into hazard kills mid-slide; Medusa doesn't re-check during slides.
- Feature evaluation order = level file order (matters for multiple env-phase features touching the same actors).

---

## 3. Rendering (`src/render/`) — techniques and SceneKit mapping

Pipeline overview: on level load `build_diorama()` (`puzzle_scene.c:1801`) loads the biome JSON, generates one big static voxel mesh plus separate dynamic meshes (each auto-turnstile platform + gears, groove box, spikes, actors), bakes AO/lightmaps, and builds actor shadow textures. Per frame: render to an FBO (color + encoded normals + depth), then an outline post-process composites black edges.

**Important:** the scene starts in the 2D debug view — `ps->render_3d = false` (`puzzle_scene.c:3570`); `C` toggles 3D. Debug keys: `V` ortho/perspective, `I/K` pitch, `O/L` FOV, `B` cel shading.

### 3.1 Camera — `render/camera.c`
- Default orthographic, `yaw = 0` (south edge at screen bottom), `pitch = 65°` (mostly top-down, wall faces visible), target = grid centre at y=0, `ortho_size = max(cols,rows) * 0.7`, near 0.1 / far 100 (`camera.c:130-155`). Pitch clamped 5–85°.
- Optional perspective mode with FOV 5–90° calibrated to match the ortho framing at z=0.
- Camera shake on Minotaur landing: target offset, damped sine (`DEATH_SHAKE_DURATION 0.25`, amplitude 0.05 for deaths; ~0.015 for stomps).
- **SceneKit:** `SCNCamera.usesOrthographicProjection = true`, `orthographicScale ≈ max(cols,rows)*0.7`, camera node pitched −65° about X. Shake = small `SCNAction.moveBy` sequence on a camera rig node.

### 3.2 Voxel mesh builder — `render/voxel_mesh.c/.h`
- Accumulates up to 8192 arbitrary axis-aligned boxes (`VoxelBox`: pos, size, rgba, `no_cull`, `occluder_only`, `ao_mode`, `wall_orient`, `subdivisions`), then builds one VBO: rasterize to a coarse occupancy grid (`occupancy_grid.c`, cell = tile/16 = 0.0625), cull fully hidden faces, assign per-face AO atlas UVs, bake AO, upload. Vertex = pos3 + normal3 + rgba4 + uv2 + ao_mode1 = 13 floats.
- Per-box `ao_mode` selects a material path in the shader: 0 wall heuristic, 1 raytraced atlas, 2 floor lightmap, 3 actor shadow, 4 conveyor belt (scrolling ridges), 5 hazard stripes, 6 metal rail, 7 diamond-plate turnstile.
- Face subdivision (N×N quads per face) to allow smooth vertex-shader deformation of actors.
- Also supports raw prism vertices (turnstile polygon platform, gear teeth).
- **SceneKit:** merge boxes into a custom `SCNGeometry` (or `SCNBox` nodes flattened via `flattenedClone()`); choose material per "mode" rather than branching in one shader.

### 3.3 AO — three tiers (`ao_baker.c`, `floor_lightmap.c`, wall heuristic in shader)
1. **Raytraced AO atlas** (`ao_baker.c`): per visible face a 32×32 R8 tile; 24 Fibonacci-hemisphere rays per texel, fixed-step march (12 steps) through the occupancy grid; then edge darkening + grain noise. Used for decorations/complex geometry. Actors use an *analytical* ground-proximity gradient instead (avoids banding).
2. **Floor shadow lightmap** (`floor_lightmap.c`): project wall/obstacle XZ footprints top-down into a small R8 texture (per-biome `shadow_resolution` texels per tile, scale/offset/padding), separable Gaussian blur (`shadow_blur_radius`), multiply intensity, plus per-tile edge darkening (12%) and grain (6%). Sampled by world XZ in the shader.
3. **Wall vertex heuristic**: darker at the floor seam (smoothstep over 30% of wall height) and a slight lip at the top, baked into vertex colour.
- Actor contact shadows: pre-blurred radial textures drawn as quads at the floor height under each actor, multi-plane aware (groove trench / conveyor height), with a separate "pit" vignette for turnstile gear wells (`puzzle_scene.c:1112-1700`). AO intensity fades with hop height.
- **SceneKit:** SSAO on the camera (`screenSpaceAmbientOcclusionIntensity`) or bake into vertex colours offline; floor footprint shadows → a generated grayscale texture assigned to the floor material's `multiply` (or `ambientOcclusion`) slot; actor blob shadows → transparent plane with radial gradient, or a directional light with soft shadows (`shadowMode = .deferred`, `shadowRadius`).

### 3.4 Procedural diorama generator — `render/diorama_gen.c`
Deterministic (xorshift32 seeded by djb2 of `level_id`, `diorama_gen.c:29-60`). Steps (`diorama_gen.h`): platform base, checkerboard floor tiles (subdivided paving with mortar/jitter from `floor_style`), walls, back wall, entrance/exit door frames, impassable blocks, feature markers, floor decorations, wall decorations, lantern pillars (+ point lights), exit light, edge border.
- Dimensions: `WALL_HEIGHT 0.30`, `WALL_THICKNESS 0.20` (centred on tile edges), `FLOOR_THICKNESS 0.15`, tiles are 1×1 world units; conveyor/turnstile platforms raised 0.10.
- Walls are emitted per lattice edge plus corner blocks at vertices where walls meet (`is_wall_corner`); stone detail is **procedural in the fragment shader** (fitted slab layout: N = round(len/avg width) slabs so no slivers, mortar, bevel, per-slab hash tint, FBM grain, wear) driven by biome `wall_style` uniforms (`renderer.c:196-330`).
- Static feature markers (`gen_features`, `diorama_gen.c:832+`): spike recessed panel with 5 holes in a quincunx; pressure plate; teleporter; ice; crumbling floor; conveyor (belt, rails, rollers, hazard-striped sides). Groove trenches are recessed channels.
- Auto-turnstile: walls of its 4 tiles are excluded from the static mesh (`DioramaExcludeSet`) and generated into a separate mesh with a 12-gon raised diamond-plate platform (`diorama_generate_turnstile`), plus gear meshes below floor level that spin at different ratios while the platform rotates.
- Exit/lantern point lights returned in `DioramaGenResult` (max 8).
- **Not rendered in 3D:** medusa wall, locking gate, moving platform, manual turnstile, plate-driven wall changes, collapsed crumbling pits (static mesh is not regenerated on state change; only turnstile meshes are regenerated after rotation, `puzzle_scene.c:3857, 4153`).
- **SceneKit:** same generator idea in Swift building `SCNNode`s; procedural stone via a fragment `SCNShaderModifier` or pre-made textures. Keep the deterministic seeded RNG so a level always looks the same.

### 3.5 Lighting & shading — `render/lighting.c`, voxel shader in `renderer.c`
- One directional light `dir = normalize(-0.4, 0.8, 0.5)`, colour (0.9, 0.85, 0.75); ambient (0.25, 0.27, 0.30); up to 8 point lights with `atten = (1 - d/radius)^2`.
- Half-Lambert diffuse (`ndl*0.5+0.5`) for a soft look.
- Optional cel shading (`settings.cel_shading`): diffuse quantized to 3 bands, point lights to 2, binary AO, small rim term (`renderer.c:595-630`).
- **Outline post-process** (`renderer.c:643-736`): scene rendered into an FBO with colour, encoded normals (alpha marks conveyor material) and depth; full-screen pass detects edges from Sobel-like linearized depth gradient + normal discontinuity + material-id discontinuity and mixes in near-black `(0.02,0.02,0.04)`.
- **SceneKit:** `SCNLight(.directional)` + `.ambient` + `.omni` with attenuation; half-Lambert/cel via `lightingModel = .constant/.lambert` + shader modifier; outline via an `SCNTechnique` (depth+normal edge pass) — straightforward translation of this shader.

### 3.6 Actors — `render/actor_render.c` + per-frame logic in `puzzle_scene.c`
- **Theseus:** beveled blue cube, ~45% tile, RGB(80,168,251). **Minotaur:** red true cube, ~65% tile, RGB(239,34,34), separate rigid white horn nubs.
- Bodies subdivided (N=4) for **vertex-shader "jelly" deformation**: uniforms `squash` (Y scale with volume-preserving XZ), `flare` (bottom bulge tapering up), `lean` (height-proportional XZ shear), directional `squish`, normals corrected via finite-difference Jacobian cofactor (`DeformState`, `actor_render.h:50-60`).
- **Theseus hop recipe** (plan Step 6.3): anticipation squat (t 0–0.1: squash 0.85, flare 0.15) → elongation (to 1.15 at apex) → lean ±0.12 toward motion then −0.06 at landing → landing flare (t 0.85–1: squash 0.82, flare 0.25) → damped wobble ~0.2 s (`1 + 0.12·sin(35t)·e^{−12t}`). Hop height 0.3, `ease_out_cubic` for XZ, parabolic arc for Y.
- **Minotaur roll** (Step 6.4): 90° rotation about the leading bottom edge, slight parabolic lift (~0.08), anticipation squash 0.92, horns retract during the roll and pop back, landing squash 0.88/flare 0.15 + heavier wobble (amp 0.08, freq 25, damping 15), ground shake + **dust puffs** on each landing. Facing angle tracked separately and pushed onto a stack for undo.
- Contextual deformations: push into groove box, turnstile push, teleport beam (squash 2.5 column → 1.0), ice-slide squat + wall bump bounce, win celebration bounce loop (height 1.0, 0.70 s hop + 0.35 s rest; extra flair if optimal), pit-fall elongation, failed-push bump.
- **SceneKit:** `SCNGeometry` with a `.geometry` shader modifier implementing the same deform math (uniforms via `setValue(_:forKey:)`), or skip the shader and approximate with node scale/shear animations; roll = pivot node at the leading bottom edge + `rotate(by: .pi/2)`.

### 3.7 Death animations — `render/death_anim.c`
- Actor body decomposed into 4×4×4 = 64 rigid sub-cubes. Per-type initial velocities: `SQUISH` (biased by Minotaur approach direction, + squash phase to Y 0.2 over 0.15 s), `WALK_INTO`, `SPIKE` (reduced burst), `SPIKE_WALK` (crumble down), `PETRIFY` / `PIT_FALL` / `GENERIC` (generic burst placeholder).
- Physics: gravity −9.8, floor elasticity 0.35, wall elasticity 0.5, angular damping 0.7, rest after 0.3 s below 0.08 speed; floor height and pit/wall queries from `tile_physics` (voxels fall through pits and shrink to vanish below y −0.5).
- **Reversibility:** each voxel records keyframes at init, every collision, and every 0.1 s (max 32); undo walks keyframes backward (with physics replay between keyframes) at 0.5× duration so the explosion visibly rewinds and Theseus reassembles.
- Death type chosen in `puzzle_scene.c:3885-3930` from the TurnRecord (Minotaur steps 0 → walk-into, else squish; spike under/onto; generic otherwise).
- **SceneKit:** 64 small `SCNBox` nodes; either SceneKit physics (not deterministic/reversible) or port this tiny custom integrator and keep keyframe recording for undo — the latter matches the design better.

### 3.8 Dust puffs — `render/dust_puff.c`
- Pool of 64 instanced camera-facing billboards; 8 per Minotaur landing; lifetime 0.35–0.55 s; radial speed 2.5, rise 0.8, size 0.06→0.22, spin 1.5–4 rad/s, fade after 30% life; spawn ring radius 0.15. Fragment draws an SDF filled circle with a thick dark outline (cel look).
- **SceneKit:** `SCNParticleSystem` with a circle-with-outline image, birth rate burst of 8, matching speeds/sizes.

### 3.9 Other render bits
`shader.c` (compile/link helpers), `ui_draw.c` (rects/rounded rects), `text_render.c` (SDL_ttf → GL textures, 5 sizes, 128-entry LRU) — not relevant to SceneKit.

---

## 4. Engine, scenes, data

### 4.1 Engine (`src/engine/`)
- `engine.c`: SDL3 window + GL context, fixed timestep accumulator at 60 Hz (`engine.c:73, 157-168`).
- `state_manager.c`: stack (max 8) of `State` vtables (`on_enter/on_exit/on_pause/on_resume/handle_action/update/render/destroy`), `transparent` flag renders states below (overlays like Settings).
- `tween.c`: easing set — linear, in/out/in-out quad, in/out/in-out cubic, `parabolic_arc` (`4t(1−t)` for hop height), out-back.
- `anim_queue.c` (1992 lines): turns a TurnRecord into phases `THESEUS → THESEUS_EFFECTS → ENVIRONMENT (events played one at a time, each with its own duration) → MINOTAUR_STEP1 → MINOTAUR_STEP2`, plus `WIN_EXIT → WIN_GATE → WIN_CELEBRATE`. Sub-phases for Theseus (hop, ice slide, ice exit hop, ice wall bump, teleport out/in, push) and Minotaur (roll, teleport out/in). Reverse playback for undo at 2× speed with phases in reverse order. Fast-forward multiplier `settings.anim_speed` (1–4×) when an input is buffered.
  - Durations (`anim_queue.h:63-90`): Theseus hop 0.15, Minotaur step 0.15, env default 0.10, ice 0.06/tile, ice exit hop 0.10, ice wall bump 0.40, teleport 0.10 per half, push 0.15, crumble 0.15, gate 0.12, plate 0.10, spike 0.25, auto turnstile 0.25 (with a 0.85/0.15 overshoot-and-settle oscillation of ±4% in the renderer), platform 0.20, conveyor 0.15, manual turnstile 0.20, win exit 0.15, win gate 0.30.
  - Easing: hop XZ `ease_out_cubic`, Y `parabolic_arc`; turnstile `ease_in_out_quad`; ice/push linear.
- `input_buffer.c`: single-slot buffer. Window open during animations; only fresh key-downs; last press wins; bufferable = Move/Wait/Undo/Reset (not Pause). On animation end: consume buffered action, else poll held direction keys (hold-to-repeat). While a buffered action is pending the rest of the animation fast-forwards. **This is a gameplay-feel rule worth keeping in the iOS version.**

### 4.2 Input (`src/input/`)
Semantic actions only reach scenes. Keyboard: WASD/arrows move, Space = wait, Z undo, R reset, Esc pause/back; debug keys C/V/I/K/O/L/B. Gamepad: d-pad move, South = confirm/wait, East = back/undo, hot-plug up to 4. No touch adapter yet.

### 4.3 Scenes (`src/scene/`)
- `title_scene` (Play / Continue / Settings / Test / Quit), `save_select_scene` (3 slots, delete confirm), `settings_scene` (overlay; music/SFX sliders, fullscreen; saves YAML), `test_level_scene` (scans `assets/levels/*/` and lists them), `puzzle_scene` (everything: 2D debug view, 3D diorama, HUD, result overlay, animation-driven rendering).
- `scene/README.md` still calls the puzzle scene a "text-mode prototype" — stale; it has the full 3D path.
- No overworld, pause menu, or zoom transition scenes exist.

### 4.4 Data (`src/data/`, `assets/`)
- **Biomes** (`assets/biomes/*.json`, loader `biome_config.c`, 4 files: stone_labyrinth, dark_forest, crystal_caverns, mechanical_halls). Schema: `id, name, palette{floor_a, floor_b, wall, wall_jitter, accent, impassable, platform_side, back_wall}`, `wall_style{stone_height, stone_width_min/max, mortar_width, mortar_darkness, bevel_width, bevel_darkness, color_variation, grain_intensity, grain_scale, wear, gap_color}`, `floor_style{subdivisions, regularity, edge_inset, inner_gap, height_variation, color_jitter, size_jitter}`, `floor_decorations{density, max_per_tile, prefabs[]}`, `wall_decorations{…}`, `lantern_pillars{glow_color, density, place_at_corners, place_at_wall_endpoints}`, `platform{depth_blocks}`, `back_wall{height_multiplier, decoration_density}`, `edge_border{depth}`, `doors{frame_height_blocks}`, `floor_shadow{shadow_softness, shadow_padding, shadow_offset_x/z, shadow_blur_radius, shadow_intensity, shadow_resolution}`, `actor_shadow{…same…, shadow_scale}`, optional groove trench config, `prefabs[{name, boxes[{dx,dy,dz,sx,sy,sz,color}]}]` (≤24 boxes each). Colours are linear-ish float RGB 0–1.
- **Settings** (`settings.c`, YAML via libyaml at `{save_dir}/settings.yml`): music_volume, sfx_volume, anim_speed (1–4), fullscreen, resolution, camera_perspective, camera_fov, cel_shading, shake_intensity.
- **Save data** (`save_data.c`, `save_N.yml`, 3 slots): play time, current biome/node, per-biome `{unlocked, levels[{id, completed, best_turns, stars 0–2}]}`. Written with `fprintf`, read with an ad-hoc line parser. **Nothing in the puzzle scene writes progress** — saves are effectively UI-only.
- **Strings** (`assets/strings/en.json`, 28 keys; hash table, key fallback; placeholder formatting not implemented).
- Platform (`platform.c`): `SDL_GetPrefPath` / `SDL_GetBasePath`; `platform_is_mobile()` hides Quit.
- Font placeholder `assets/fonts/theseus.ttf` (Inter Regular).

---

## 5. Build status, completeness, last activity

**Build:** configured and built successfully in a scratch dir (`cmake` + `make -j8`, Debug, macOS, Apple clang). 0 warnings from project sources (all 42 warning lines come from vendored HarfBuzz inside SDL3_ttf). Binary links (`theseus`, ~13 MB). Not launched (GUI app). Dependencies via FetchContent: SDL3 and SDL3_ttf from `main` (**unpinned** — future breakage risk), cJSON v1.7.18, libyaml 0.2.5; glad and stb_image vendored in `third_party/`. Uses OpenGL 3.3 core (deprecated on macOS).

**Completeness:**
- Done: all 12 feature mechanics (with the caveats above), turn loop, Minotaur AI, undo/reset with reverse animation, deferred win + exit hop + celebration loop, full 3D diorama for 4 biomes, actor deformation/roll, auto-turnstile platform+gears, conveyor/spike/groove dynamic visuals, outline + cel shading, death voxel framework with squish and walk-into deaths, dust puffs, camera shake, input buffering, title/save/settings/test-level menus.
- Not done (per code + `design/11-implementation-plan.md`): Step 6.8c victory overlay/camera transition; 6.12 spike-impale death (scatter functions exist, in progress); 6.13 Medusa petrify; 6.14 pit-fall death; 3D visuals for medusa / locking gate / moving platform / manual turnstile / dynamic wall changes / collapsed floors; HUD polish, results & star persistence, overworld (Step 11), zoom transitions, audio, touch / Apple TV input, real level content (only 2 tutorial levels + feature test rooms), platform builds.
- 3D view is not the default (`render_3d = false` on enter).

**History:** the code was moved into `SDL/` in a single commit (`03a872f`, 2026-11-27 "move to sdl"), so `git log -- SDL` shows one commit; the real history is under the old root paths (~108 commits, 2026-03-12 → 2026-03-20). Last code commits (all 2026-03-17): `e295ca7` "6.9a" (death anim + tile_physics), `8f12e99` "death", `d7cf6f9`/`a1f8e39`/`66dec39` (death anim, squish/walk-into, mesh tweaks), `580ae11` (adds `DEATH_SPIKE` / `DEATH_SPIKE_WALK` scatters — **the last code change**, i.e. work stopped partway through Step 6.12). The final two commits (`30ba159`, `82c3c60`, 2026-03-20) only edited design docs (visual style, overworld, engine architecture, content pipeline, implementation plan).

---

## 6. Divergences / bugs to resolve when porting (summary)

1. Crumbling floor: collapses on leave (not env phase); waiting on it does nothing (design: collapses + death).
2. Pits (collapsed floor, platform gaps) block Theseus instead of killing him (design: death).
3. Manual turnstile moves Theseus with the rotation (README says he stays).
4. Locking gate locks for either actor and only when leaving its cell outward.
5. Pressure-plate targets aren't applied at load — level must pre-author initial walls/tiles consistently.
6. Moving platform starting tile impassable until first env phase.
7. Conveyor anti-chain globals not part of undo state.
8. Groove box can be pushed onto the Minotaur's tile; destination feature blockers ignored.
9. Medusa LOS ignores impassable tiles; only checked at move start.
10. Undo depth capped at 512 (header claims unlimited).
11. `src/game/README.md` / `features/README.md` describe some behaviours differently from code (crumbling timing, manual turnstile); treat code as the source of truth for what was actually played.
