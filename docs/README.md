# docs/ — Theseus research wiki

An Obsidian-style wiki. **Start at [index.md](index.md).** You can open this
folder as an Obsidian vault.

## Conventions

- **Links:** `[[page-name]]`, `[[page-name|label]]` and
  `[[page-name#Heading]]`. Links resolve by **file name**, so every page
  name must be unique across all folders. Images use `![[file.jpg]]`.
- **Front matter:** every page starts with YAML containing at least `title`
  and `tags`. Add `sources`, `status` or `implemented` where useful.
- **One topic per page.** Prefer adding a new page and linking it from a hub
  (`index`, `feature-catalog`, `codebases-overview`) over growing a giant
  page.
- **Cite sources** by path (`SDL/src/game/turn.c:225`,
  `~/Development/theseustv/...`) so claims can be re-checked.
- **Separate fact from proposal.** Describe what code *does* and what docs
  *say*. Put recommendations under a clearly labelled heading. Put
  decisions in `open-questions.md` → *Decided*.
- **Deep dives** (`*-deep-dive.md`) are raw survey notes. Summary pages link
  to them. Update the summary when a deep dive changes.

## Layout

| Folder | Contents |
|---|---|
| `game/` | rules, Minotaur AI, turn resolution, rule variants, origins |
| `features/` | feature catalog + one page per environmental feature |
| `levels/` | formats, state encoding, solving and generation |
| `design/` | visual style, biomes, progression, UI/input/audio |
| `ideas/` | the ideas PDF, concept art, enemy and tool ideas |
| `codebases/` | one summary + one deep dive per prior codebase |
| `tech/` | Apple-native port plan |
| `assets/` | images (concept art from `theseus.pdf`) |
| top level | `index`, `open-questions`, `glossary` |
