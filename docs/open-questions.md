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
| 2026-11-27 | ~~Overworld = **three zoom tiers**: Crete map → biome map (all levels on one screen, freeform) → level. Back/Menu zooms out one tier; a win pans to the next level. No neighbor peeking during play.~~ Superseded 2026-12-01 by [[the-climb]]. | [[zoom-overworld]] |
| 2026-11-27 | ~~**Fog-of-war unlocks with look-ahead**: solving can open several levels; never fully stuck; biomes gated by partial completion~~ Superseded 2026-12-01 by [[the-climb]]. | [[zoom-overworld#Unlocks & fog of war]] |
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
| 2026-11-27 | **RealityKit** renders the game (SceneKit is soft-deprecated); orthographic `OrthographicCameraComponent` through `RealityView` with `.virtual` camera | [[apple-native-port]], [[game-app]] |
| 2026-11-27 | **iPhone first** (iOS 26 floor, portrait). tvOS comes later; the code keeps it possible (no touch-only logic below the view layer, RealityKit and `GCController` both run on tvOS 26) | [[game-app]] |
| 2026-11-27 | Game modules register their own injections in the game's bootstrap, so the game never links the editor (the generated `Injection.swift` stays editor-only) | [[game-app]] |
| 2026-11-27 | iPhone input: on-screen D-pad plus Wait/Undo/Reset buttons, swipes on the board, hardware keyboard in the Simulator. Inputs during animation are buffered (last press wins, fast-forward) | [[game-app]], [[ui-and-input]] |
| 2026-11-27 | First slice plays levels bundled read-only from `Levels/`; progress storage comes later | [[game-app]] |
| 2026-11-27 | **Look: pure voxel (16 voxels per tile), replacing watercolor.** The game looks like the [[voxel-art-study]]; every level's scenery is generated once from its data and saved (`Levels/<id>.voxels`), so it looks the same for everyone. Blocked (never-walkable) tiles become biome scenery. Levels get ambient motion (shader channels and animated props). The research is a canvas of ideas: mechanics are ported as they're implemented | [[voxel-board]] |
| 2026-11-27 | ~~**Look: watercolor over cubic art.**~~ Superseded the same day by the voxel look. Everything is built from boxes (cubic, not uniform voxels), shaded as watercolor with dark pigment edges like the references. Walls are procedural (built from blocks, not one mesh) and their style can vary per biome. The game's actor motion follows the SDL prototype's squash, stretch and hop timing | [[art-direction]], [[game-app]] |
| 2026-11-28 | **Level subfolders**: `Levels/` may be organised into subfolders (biomes or anything else), shown in the editor's sidebar as collapsible sections. Ids stay unique across folders; `.voxels` boards sit beside their levels | [[level-tool#Level folders]] |
| 2026-11-28 | **A command-line level tool** (`bin/theseus-level`) for agent-driven level creation and curation, rather than an MCP server or flags on the Catalyst editor | [[level-tool]] |
| 2026-11-28 | **Manual turnstile: Theseus walks through.** Pushing a turnstile wall turns it 90° and Theseus moves himself one tile in the push direction, into the quarter the wall swept (revises "walls only, Theseus stays" from 2026-11-27). A wall sweeping in behind him doesn't block the push | [[manual-turnstile]] |
| 2026-11-28 | **Title menu: Continue, New Game, Settings.** New Game opens three slots (empty = new game, used = continue; Delete with confirmation). Continue resumes this device's last slot, or opens the picker if there is none. iOS skips the menu and resumes if the last session ended under 48 h ago; tvOS always starts at the menu | [[game-structure#Title menu]] |
| 2026-11-28 | **Resume exactly where the player quit**: Crete map, biome map, or mid-level at the same turn (the slot stores the level's action history) | [[game-structure#Resuming]] |
| 2026-11-28 | **Save slots are flexible JSON dictionaries**, three per campaign slug, in iCloud key-value storage with a local copy. Progress merges as a union; `location` comes from the most recent copy. Offline play warns, then merges | [[game-structure#Save data]] |
| 2026-11-28 | **Campaigns are raw data folders** (`Campaigns/<slug>/`: `campaign.json`, biome folders with `biome.json` and levels). All are bundled; Debug builds pick one in a debug menu. Crete and biome maps are hand-authored data rendered by the voxel engine; a biome map is its glue data plus the level boards, so zooming into a level is one scene | [[game-structure#Campaign data]] |
| 2026-11-28 | ~~**Progress: sliding window per biome; white star = solved, gold star = optimal; biomes open with wreaths**, earned by solving a set share of a biome's levels~~ Superseded 2026-12-01 by [[the-climb]]. | [[game-structure#Progress rules (decided 2026-11-28)]] |
| 2026-11-28 | **Settings per device**: music volume, SFX volume, handedness (iOS swaps D-pad and buttons). **tvOS has no pause menu**: Play/Pause opens Undo/Reset/Wait (stays open after Undo); Menu/Back zooms out | [[game-structure#Settings]] |
| 2026-11-28 | ~~**Two wreaths per biome**: white for solving a set share of its levels, gold for a gold star on every level~~ Superseded 2026-12-01 by [[the-climb]]. | [[game-structure#Progress rules (decided 2026-11-28)]] |
| 2026-11-28 | **Level boards mesh a square of scenery** big enough to fill any screen around the level: portrait iPhone and iPad, landscape Apple TV. The camera crops per device | [[game-structure#Level boards fill any screen]] |
| 2026-11-28 | **Biome maps show captured images of levels**, with live motion on top (ambient pieces, particles; a motion-mask trick for water and foliage) | [[game-structure#Biome maps: images plus live motion]] |
| 2026-11-28 | **tvOS action menu by controller**: on the Siri Remote, Play/Pause opens Undo/Reset/Wait, which stays open after Undo and Wait and closes after Reset; gamepads get dedicated Undo and Wait buttons | [[game-structure#Controls outside the board]] |
| 2026-11-28 | **Maps scroll vertically, no pinch or zoom by the player.** The Crete map and each biome map are tall maps the player scrolls up and down: earlier biomes and levels at the top, later ones below. The game zooms and pans by itself when travelling between levels in a biome. Beating a biome's last level zooms out to its map (to show the finished biome) rather than moving to the next biome. Crete ↔ biome map is a fade out and in | [[game-structure#Maps (decided 2026-11-28)]] |
| 2026-11-28 | **Map ground is generated, then frozen.** The ground between levels is generated from the biome's terrain and props, with tools to iterate (props, parameters) and regenerate from the raw level data; once it looks right it's saved to a data file and used as is until regenerated | [[game-structure#Maps (decided 2026-11-28)]] |
| 2026-11-28 | **Map paths are decorative**; the cursor (tvOS, gamepads) jumps between selectable levels | [[game-structure#Maps (decided 2026-11-28)]] |
| 2026-12-01 | **The biome map and the level are one RealityKit scene.** Playing a level is the map's camera holding at the level with the level's game logic driving its pieces and actors on the map; the HUD is an overlay. A level's surroundings while playing are the real biome map. Replaces the two-view hand-off (crossfades, readiness probe, hidden loading) | [[game-structure#Maps (decided 2026-11-28)]] |
| 2026-12-01 | **One scrolling climb replaces the overworld.** Every level is on one vertically scrolling map, first at the bottom, progress upward. Biomes become **zones** (a look, mechanic pacing) whose ground **blends** across a transition band. No Crete map, no separate biome maps, **no wreaths or gates**: one sliding window over the whole list (zones may override it; tutorial linear). Stars, saves, resume and the one-scene zoom stay. The map opens on the current level, with a jump-to-current button | [[the-climb]] |
| 2026-12-01 | **Browse the climb on baked images.** At browsing zoom the climb is drawn from strips rendered once on the Mac (`make climb-images`) through the game's own scene; real voxel meshes load only around the level being zoomed into or played. Motion at browsing zoom comes from effects chosen to look right over a still picture (glows, wind, birds) | [[the-climb#Images at browsing zoom]] |
| 2026-12-02 | **Lay out zones automatically along a winding line.** A zone with no positions in `zone.json` gets them from `ZoneLayout`: seeded, uneven swings across the climb, jitter, uneven gaps, no columns. Paths between levels are routed around boards (A*, smoothed) instead of drawn as elbows. Hand positions still work (all or none per zone) | [[the-climb#Level layout]] |
| 2026-12-02 | **Landscapes sit on the levels' tile grid, in every biome.** `LandscapePlan` cells are one tile (16 voxels), aligned with the boards; wave function collapse runs on the tile corners, so landscape walls follow the tile lines like the levels' walls. The ground is mostly filled (halls, courts, rubble); chasms are rare and small, so the map doesn't look like it floats in space | [[landscape-generator#Tile grid]] |
| 2026-12-02 | **Paths are tiles of the landscape.** Paths are routed first on the tile grid, strongly pulled to straight runs (right-angle turns are fine: the blocky look is the point), then pinned in the wave function collapse, which grows walls around them, never across. Each biome draws its own path tile (`Biome.pathTile`) | [[landscape-generator#Paths]] |
| 2026-12-02 | **Blend zones tile by tile.** In the band between two zones each tile belongs to one biome (a seeded field ramping across the band plus three rows, in blobs); each biome's landscape (its own wave function collapse) fills its tiles, the other's are wildcards, so structure never crosses; ground cover spills a little across the boundary; the rows where two zones' frames meet get plain ground. Shore and Forest get landscape kits | [[landscape-generator#Blending]] |
| 2026-12-02 | **Tune the look by measurement.** `make look` scores the climb (ten image statistics) against bands measured on the artist mockups; the climb's baked strips now undo RealityKit's second tone mapping (`untone` in `climbStrip`) | [[look-scorecard]] |
| 2026-12-02 | **Stone is built of rooms.** Rectangular rooms with one theme each; the wave function collapse may only wall room boundaries and favors whole walls; set pieces are centered in their rooms | [[landscape-generator#Stone: rooms (2026-12-02, tuned with the scorecard)]] |
| 2026-11-27 | **Doors are flat**: entrance and exit corridors at floor height running off screen, no stairs. The entrance **portcullis rises behind Theseus** once he is on the board | [[voxel-art-study#Decisions from the rounds]] |
| 2026-11-27 | **The finish line is outside the exit door**: a subtle checkerboard on the tile-sized patch of corridor Theseus steps out onto (he wins by leaving the board), plus gold lanterns on the gateposts; the exit tile itself is plain floor (revised the same day from a checkerboard on the exit tile). Theseus steps out, then scoots off | [[voxel-art-study]] |
| 2026-11-27 | **Blocked tiles become biome scenery**; neighbors merge and edge tiles open the boundary into the biome. Prefer pits cut into the floor over mounds | [[voxel-art-study]] |
| 2026-11-27 | Spike trap = **X of five spikes**; groove as wide as its box; hairline flush grout; no bumps at wall joints | [[voxel-art-study#Scale rules]] |
| 2026-11-27 | **Props: many, unique per biome where possible**, loosening the generic-kit rule | [[voxel-art-study]], [[biomes#Generic prop kit]] |
| 2026-11-27 | **The world fills the screen**: the voxel scene runs edge to edge, the HUD and controls float over it, and it fades into the biome's sky at the top and bottom. Board files carry margins sized for the tallest portrait phone | [[voxel-board#Full-screen framing (2026-11-27)]] |
| 2026-11-27 | **Remaining mechanics backlog**: toggle plates, groove box, manual turnstile, crumbling floor, conveyor, ice, teleporter, clockwork (auto-turnstile, moving platform), locking gate, pits. **Multiple exits are dropped.** No new mechanic ideas for now. Toggle plates come **alone or in colour-coded pairs** (one plate raises the linked walls, the other lowers them). **Crumbling floor is Theseus-only**; waiting on one drops him into the chasm (a loss). Groove box, turnstiles, ice, conveyor and teleporter start from the SDL rules | [[mechanic-ratings]], [[pressure-plate]], [[crumbling-floor]] |
| 2026-11-27 | **Rules agreed for the remaining mechanics**: [[toggle-plate]] (one direction per plate, lone plate is one-touch, both actors press, edges only), [[groove-box]] (no pushing into a box or the Minotaur, grooves never cross, holds weight plates, blocks gaze), [[manual-turnstile]] (Theseus carried, Minotaur can't push), [[auto-turnstile]] (carries actors only), [[moving-platform]] (moving floor tiles on loop or reversible paths over pits), clockwork in the environment phase on one global phase, [[pit]] (blocks like a wall; editor-placed or from crumbled floor), [[crumbling-floor]] (Theseus only, collapses as he leaves), [[conveyor]], [[ice-tile]] and [[teleporter]] as SDL (actors pushed, slid or teleported together: Theseus dies), [[locking-gate]] (any actor locks it). Moving walls not planned | per-feature pages |
| 2026-11-27 | **Rule follow-ups**: toggle plates are groups of one or two plates over the same edges, state = last plate pressed, pressed on any arrival. **Manual turnstile moves walls only** (no actor moves; blocked if a wall would push the Minotaur). **Walking onto raised spikes kills Theseus** (revised; was a free block). Moving floors: step off unless walled, never into an empty chasm, several per level if they never share a tile. Locking gates lock immediately. Environment order: spikes, auto-turnstiles, moving floors, conveyors | [[turn-resolution#Swift engine order with every planned mechanic (decided 2026-11-27)]], [[spike-trap]], [[manual-turnstile]], [[toggle-plate]], [[moving-platform]] |
| 2026-11-27 | **All remaining mechanics implemented** (engine, forward solver, generator support, editor tools and drawing). Implementation calls awaiting review are listed in [[mechanics-build-log#Decisions for the user to review]] | [[mechanics-build-log]] |
| 2026-11-27 | This repo is the **main hub**; `docs/` is the research wiki | see `CLAUDE.md` |
| (all versions) | Minotaur rule: horizontal first, greedy, 2 steps, never harmed | [[minotaur-ai]] |
| (all versions) | Win is deferred until after the Minotaur's reply | [[core-rules]] |

## Open: platform & tech

- [x] ~~SceneKit vs RealityKit~~: RealityKit (decided 2026-11-27).
- [ ] Target platforms beyond iPhone: iPadOS, tvOS (planned), macOS? visionOS?
- [x] ~~Minimum OS versions~~: iOS 26 (and tvOS 26 when it arrives), matching the package floor.

## Open: rules

- [x] ~~Resolve each row of [[rule-variants]]~~: feature rows decided 2026-11-27.
- [ ] Is a wait ignored when it can't change the state?
- [ ] Feature model: flexible hooks (SDL) vs pure bit-field updates
  (Adventure2025)? See [[turn-resolution]].
- [ ] Additional enemies? They conflict with the "one Minotaur" rule
  ([[enemy-ideas]]).
- [ ] Items and tools (keys, whip, Icarus boots), multi-switch puzzles.

## Open: content & progression

- [ ] The climb: window size, transition band height, climb width, zone names while scrolling, a zone-complete flourish ([[the-climb#Open questions]]).


- [x] ~~Unlock window and biome gates~~: sliding window per biome, biomes opened by wreaths (decided 2026-11-28, [[game-structure#Progress rules (decided 2026-11-28)]]).
- [ ] Reuse the 191 theseustv levels? **Check the IP of the 100 "Original"
  levels**: they may derive from Abbott/Nelson mazes ([[origins]],
  [[level-formats]]).
- [ ] Final biome list and feature-to-biome assignment ([[biomes]]).
- [ ] Optional pickups ([[ideas-pdf#Gamification]]). Multiple exits were
  dropped (2026-11-27).
- [ ] Carry over theseustv save data (SHA1 IDs)? Probably not, since it's a
  new app.

## Open: visuals

- [x] ~~Pure voxel (16 voxels per tile) vs the watercolor build~~: pure voxel (decided 2026-11-27, [[voxel-board]]).
- [ ] An explicit "inaccessible tile" mark in levels (today a tile walled on all four sides counts as blocked).
- [x] ~~Which biome each level uses~~: the `style` in its biome folder's `biome.json` (decided 2026-11-28, [[game-structure]]).
- [x] ~~Watercolor vs voxel biome vs a blend~~: both. Cubic, block-built art rendered as watercolor with dark edges (decided 2026-11-27).
- [ ] Camera pitch: the Nov 2026 references are 70–90° (near top-down); the SDL docs said 30–40° and the SDL code 65°. The game uses the voxel study's 66°.

- [ ] Camera: fixed ortho (SDL decision) vs gently following perspective
  (theseustv)? See [[visual-style#Camera]] and [[concept-art]].
- [ ] Toon outline style (theseustv) vs matte voxel diorama (SDL) vs a blend.
- [ ] Actor faces (theseustv) in the new style?

Related: [[index]]
