# Perfect Scrabble Games

Combinatorial analysis of "perfect" Scrabble games — games where every turn is a bingo (all 7 rack tiles played).

## Problem

A standard Scrabble bag has 100 tiles (98 letter tiles + 2 blanks). A bingo uses 7 tiles from the rack. In a perfect game of 14 turns, players draw 14 × 7 = 98 tiles total, leaving 2 tiles in the bag.

Two sub-problems:

1. **V1 — Pure combinatorial** (`v1-combinatorial/`): Find sets of 14 seven-letter words whose combined letter usage exactly covers the 98 letter tiles (no blanks). This is an exact cover problem.

2. **V2 — Board topology** (`v2-topology/`): Given a real game's board layout (from JSON), find alternative word assignments that satisfy intersection constraints and tile bag constraints. Turn 1 is 7 letters; turns 2–14 are 8 letters (7 new + 1 reused from the board via overlap). Blanks are accounted for via fixed letter assignments.

## Dependencies

- **Clingo** (Answer Set Programming solver): `brew install clingo`
- **Wolfram Language** (`wolframscript`): used for data prep / fact generation

## Word list

CSW21 (Collins Scrabble Words 2021). Download via `wolframscript -file download-words.wl`. The file `CSW21.txt` is gitignored.

## How to run

### V1 — Pure combinatorial (no board, no blanks)
```bash
wolframscript -file v1-combinatorial/generate_facts.wl   # generates v1-combinatorial/facts.lp
clingo v1-combinatorial/facts.lp v1-combinatorial/rules.lp --models 1
```

### V2 — Board topology
```bash
# Edit v2-topology/blank.lp to set blank tile letters (e.g. blank(1,r). blank(2,u).)
wolframscript -file v2-topology/generate_facts.wl 13 14   # free turns 13 & 14, fix rest to JSON game
clingo v2-topology/facts.lp v2-topology/rules.lp v2-topology/blank.lp --models 1
```

The generate_facts.wl script takes free turn IDs as arguments (defaults to `13 14`). Fixed turns are pinned to the words from the JSON game data; free turns are searched by Clingo. More free turns = larger search space = slower grounding.

## Project structure

```
.
├── download-words.wl                       # Downloads CSW21.txt word list
├── v1-combinatorial/
│   ├── generate_facts.wl                   # WL: generates facts.lp (7-letter words, letter counts)
│   └── rules.lp                            # Clingo rules: exact cover, choose 14 words
└── v2-topology/
    ├── helpers.wl                          # WL: shared helper functions (intersection classification, filtering)
    ├── helpers_test.wlt                    # WL: unit tests for helpers (run with TestReport)
    ├── generate_facts.wl                   # WL: generates facts.lp (game topology, per-turn candidates)
    ├── rules.lp                            # Clingo rules: intersections + tile bag constraint
    ├── blank.lp                            # Blank tile letter assignments (edit to change)
    └── perfect-scrabble-games-*.json       # Game data from Joseph's website
```

## Key findings

- 33,756 valid 7-letter words, 41,469 valid 8-letter words (filtered to fit within tile bag)
- V1 exact cover finds solutions in ~1.7s; solution space is vast (572 found in 60s)
- V2 with 2 free turns solves in ~0.6s; with 4 free turns, grounding takes ~47s but solving is instant
- Per-turn candidate pre-filtering via semi-fixed intersection constraints reduces candidate pools by 65–94% (e.g. 41K → 2.3K–14.6K per turn)
- The grounding bottleneck is proportional to (number of free turns × word candidates); pre-filtering and the "free turns" approach keep this tractable
- Tile bag constraint is `<=` (not exact cover) because 2 tiles remain in the bag after 14 turns

## Future work

- **Score optimization**: add Scrabble tile values and use Clingo's `#maximize` to find highest-scoring word assignments for free turns
- **Intersection letter decomposition**: introduce explicit `cross(Intersection, Letter)` choice variables to decouple word-vs-word constraints into word-vs-letter constraints, improving constraint propagation
- **Blank letter search**: try different blank letter assignments (especially high-value letters like J, Q, X, Z) to maximize score potential. Could script a loop over promising assignments
- **Full board solve**: with enough pre-filtering + intersection decomposition, potentially free all 14 turns
