---
title: Look scorecard
tags: [design, art, climb, tooling]
---

# Look scorecard

Decided 2026-12-02: we tune the climb's look against the artist mockups
by measuring, not only by eye. `make look` prints ten image statistics
and checks each against a band measured on the mockups.

## Use

- `make look SIM=<simulator id>`: screenshots the running game (open the
  climb first) and scores it, below the header. This is what the player
  sees, after every post effect.
- `make look`: scores the baked strips (`STRIPS=...`, default the test
  campaign's stone zone, `CAMPAIGN=test`). Faster, but before the game's
  own display.
- The tool: `research/look-score/look.swift`. The reference:
  `research/look-score/reference/stone-mockups.webp` (three stone
  mockups).

A loop: change the generator, `bin/theseus-level maps Campaigns/test
--force`, `make climb-images FORCE=1`, rebuild, open the climb, `make look
SIM=...`. About two minutes.

## Metrics and bands

Pooled over the three stone mockups (tile size 52 px; the game 60 px),
each band a little wider than the mockups' spread.

| Metric | What it catches | Band |
|---|---|---|
| Luminance p50 | overall key | 0.17–0.28 |
| Luminance p90 | highlights (lit tops, boards, fire) | 0.45–0.52 |
| Bright pixels (> 0.6) | sparkle | 4–8% |
| Dark pixels (< 0.12) | depth, shadow | 9–40% |
| Tile-scale luminance std | pools of light and shadow, not even light | 0.073–0.13 |
| Edge density | built detail (mortar, block edges) | 0.14–0.20 |
| Busy tiles (> 0.2 edges) | detail spread | 25–45% |
| Mean saturation | neutral stone, color only in accents | 0.22–0.31 |
| Warm accent pixels | firelight | 1.5–4.5% |
| Green pixels | moss kept to accents | 0–3% |

The statistics can't judge composition (large set pieces, height,
stairs); check those side by side.

## Findings (2026-12-02)

- **The browsing strips were tone-mapped twice.** They are pictures of
  the already tone-mapped scene, shown through a custom material, which
  RealityKit tone-maps again (only `UnlitMaterial` can opt out). The board
  read median 0.307 on the climb but 0.375 live (the mockup's: 0.376), and
  highlights vanished (bright pixels 0.005% vs 7%). Fixed in the
  `climbStrip` shader (`untone`, a measured inverse of that curve, from
  pixel-aligned screenshots of the strips shown both ways); strips now
  match within a couple of levels.
- Stone, the old landscape: 2/10 (dull highlights, even light, muddy
  saturated color, moss everywhere, speckle instead of built detail).
  After the room rework ([[landscape-generator#Stone: rooms (2026-12-02, tuned with the scorecard)]]),
  the strip fix and tuning: 9/10 (bright pixels 3.5%, just under the
  band).

Related: [[landscape-generator]], [[the-climb]].
