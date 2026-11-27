# Theseus and the Minotaur

A turn-based logic-maze game for Apple platforms, and the tools to build its
levels.

- [Research wiki](docs/index.md): rules, mechanics, art direction, plans
- [Architecture](docs/engineering/ARCHITECTURE.md): how the code is organized

## Getting started

Requires Xcode with the iOS 26 SDK, and Homebrew.

```bash
make bootstrap
```

This installs Mint and the pinned tools, sets up the git hooks, pulls
dependencies, and generates `Theseus.xcodeproj`. Afterwards, run `make` after
every pull or branch switch, and `make modules && make project` after adding
or removing a module.

Open `Theseus.xcodeproj`, choose the **LevelEditor** scheme and **My Mac
(Mac Catalyst)**, and run. Levels are read from and saved to `Levels/`.

```bash
make test    # all module tests (Mac Catalyst)
make bench   # engine benchmarks (Release)
```

`SDL/` holds the earlier SDL/OpenGL prototype, kept for reference.
