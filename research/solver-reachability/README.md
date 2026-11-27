# solver-reachability benchmark

A throwaway harness, written 2026-11-27, that compares the TheseusAdventure2025
full-state-space solver with a **reachable-states-only** solver. Both use the
same `Level` library transition functions. Write-up:
`docs/levels/solver-scaling.md`.

```bash
L=~/Development/TheseusAdventure2025/Level/Sources/Level
clang -O2 -fobjc-arc -framework Foundation -I$L/public -I$L/private $L/private/*.m main.m -o reach
./reach <W> <spikes> <weakFloors> <grooves(len 4)> <runOldSolver 0|1> <seed>
./reach 16 8 0 0 1 3
```

Levels are random: about 30% interior walls, the exit at the top-right
corner, and features at random positions. Starting states are every (Theseus,
Minotaur) pair with all features in their initial state.
