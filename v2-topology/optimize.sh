#!/bin/bash
# optimize.sh — Iterative score optimization loop.
#
# Usage: ./optimize.sh [rounds] [turns_to_free]
#   rounds:        number of optimization rounds (default: 10)
#   turns_to_free: how many turns to free per round (default: 4)
#
# Strategy: each round, pick the N lowest-scoring turns (excluding turn 1)
# to free, then run the optimizer. If the result improves, save it as the
# new best and repeat. Occasionally tries random turn selection to escape
# local optima.

set -euo pipefail
cd "$(dirname "$0")"

ROUNDS=${1:-10}
N_FREE=${2:-4}
BEST_GAME="best-game.json"
ORIGINAL_GAME="${3:-4L4OidxbYl09QWsaGaY3.json}"
CLINGO_OUT="/tmp/clingo_optimize.txt"
CANDIDATE="/tmp/candidate_game.json"
BLANK_FILE="blank.lp"

# Helper: run wolframscript -code and strip trailing whitespace/Null
wl() {
  wolframscript -code "$1" 2>/dev/null | sed 's/Null$//' | tr -d '\n'
}

# Initialize best game from original if not present
if [ ! -f "$BEST_GAME" ]; then
  echo "Initializing best game from original..."
  wolframscript -code "
    Get[\"helpers.wl\"];
    raw = Import[\"$ORIGINAL_GAME\", \"JSON\"];
    game = Association[raw];
    turns = SortBy[Association /@ game[\"turns\"], #[\"id\"] &];
    scores = Table[
      Module[{t = turns[[i]], blankPos},
        blankPos = If[t[\"blanks\"] =!= Null, Association[t[\"blanks\"]][\"indices\"], {}];
        computeTurnScore[t, t[\"bingo\"], blankPos]
      ],
      {i, Length[turns]}
    ];
    total = Total[scores];
    Export[\"$BEST_GAME\", <|game, \"total_score\" -> total|>, \"JSON\"];
    WriteString[\"stdout\", \"Original game total: \", total, \"\n\"];
  " 2>/dev/null
fi

best_score=$(wl "
  game = Association[Import[\"$BEST_GAME\", \"JSON\"]];
  WriteString[\"stdout\", game[\"total_score\"]];
")
echo "Starting best score: $best_score"
echo "Rounds: $ROUNDS, turns to free per round: $N_FREE"
echo "---"

for round in $(seq 1 "$ROUNDS"); do
  # Decide strategy: 70% lowest-scoring, 30% random
  strategy_roll=$((RANDOM % 10))

  if [ "$strategy_roll" -lt 7 ]; then
    strategy="lowest"
    free_turns=$(wl "
      game = Association[Import[\"$BEST_GAME\", \"JSON\"]];
      turns = SortBy[Association /@ game[\"turns\"], #[\"id\"] &];
      eligible = Select[turns, #[\"id\"] > 1 &];
      sorted = SortBy[eligible, #[\"score\"] &];
      picked = Take[sorted, Min[$N_FREE, Length[sorted]]];
      WriteString[\"stdout\", StringJoin[Riffle[ToString /@ Sort[#[\"id\"] & /@ picked], \" \"]]];
    ")
  else
    strategy="random"
    free_turns=$(wl "
      SeedRandom[];
      ids = RandomSample[Range[2, 14], Min[$N_FREE, 13]];
      WriteString[\"stdout\", StringJoin[Riffle[ToString /@ Sort[ids], \" \"]]];
    ")
  fi

  echo "Round $round/$ROUNDS [$strategy]: freeing turns $free_turns"

  # Generate facts
  wolframscript -file generate_facts.wl "$BEST_GAME" $free_turns > /dev/null 2>&1

  # Solve with optimization.
  # Clingo exits non-zero on SATISFIABLE/OPTIMUM, so we capture and check.
  set +e
  clingo facts.lp rules.lp "$BLANK_FILE" \
    --opt-mode=optN --models 0 --time-limit=300 > "$CLINGO_OUT" 2>&1
  clingo_exit=$?
  set -e

  if ! grep -q "OPTIMUM FOUND" "$CLINGO_OUT"; then
    echo "  No optimum found (exit=$clingo_exit), skipping"
    continue
  fi

  # Parse result
  wolframscript -file result_to_json.wl "$BEST_GAME" "$CLINGO_OUT" "$CANDIDATE" > /dev/null 2>&1

  # Compare scores
  new_score=$(wl "
    game = Association[Import[\"$CANDIDATE\", \"JSON\"]];
    WriteString[\"stdout\", game[\"total_score\"]];
  ")

  if [ -z "$new_score" ]; then
    echo "  Failed to parse candidate score, skipping"
    continue
  fi

  if [ "$new_score" -gt "$best_score" ]; then
    echo "  IMPROVED: $best_score -> $new_score (+$((new_score - best_score)))"
    cp "$CANDIDATE" "$BEST_GAME"
    best_score=$new_score
  else
    echo "  No improvement ($new_score <= $best_score)"
  fi
done

echo "---"
echo "Final best score: $best_score"
echo "Best game saved to: $BEST_GAME"

# Print final turn breakdown
wolframscript -code "
  game = Association[Import[\"$BEST_GAME\", \"JSON\"]];
  turns = SortBy[Association /@ game[\"turns\"], #[\"id\"] &];
  Do[
    Module[{t = turns[[i]]},
      WriteString[\"stdout\",
        \"  T\", t[\"id\"], \": \", t[\"bingo\"], \" = \", t[\"score\"],
        If[t[\"blanks\"] =!= Null,
          \" (blank at \" <> ToString[Association[t[\"blanks\"]][\"indices\"]] <> \")\",
          \"\"
        ],
        \"\n\"
      ];
    ],
    {i, Length[turns]}
  ];
" 2>/dev/null
