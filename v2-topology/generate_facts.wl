(* Generate Clingo facts for the board-topology problem.
   Usage: wolframscript -file generate_facts.wl <game.json> [free turn IDs...]
   Example: wolframscript -file generate_facts.wl game.json 13 14

   Free turns: Clingo searches over word candidates.
   Fixed turns: pinned to the words from the JSON game.
   If no free turns specified, defaults to {13, 14}. *)

(* ---------- load helpers ---------- *)
Get[FileNameJoin[{DirectoryName[$InputFileName], "helpers.wl"}]];

(* ---------- parse arguments ---------- *)
args = Rest[$ScriptCommandLine];  (* drop script path *)
If[Length[args] < 1,
  Print["Usage: wolframscript -file generate_facts.wl <game.json> [free turn IDs...]"];
  Exit[1];
];
gameFile = args[[1]];
freeTurns = If[Length[args] > 1,
  ToExpression /@ args[[2;;]],
  {13, 14}
];
Print["Game file: ", gameFile];
Print["Free turns: ", freeTurns];

(* ---------- load game ---------- *)
projectRoot = DirectoryName[DirectoryName[$InputFileName]];

raw = Import[gameFile, "JSON"];
game = Association[raw];
turns = SortBy[Association /@ game["turns"], #["id"] &];

(* ---------- load & filter words ---------- *)
allWords = ReadList[
  FileNameJoin[{projectRoot, "CSW21.txt"}],
  String
];

(* ---------- compute intersections ---------- *)
intersections = computeIntersections[turns];
Print["Intersections: ", Length[intersections]];

(* ---------- classify intersections and compute per-turn constraints ---------- *)
turnConstraints = computeTurnConstraints[turns, intersections, freeTurns];

Do[
  Module[{tid, constraints},
    tid = Keys[turnConstraints][[i]];
    constraints = turnConstraints[tid];
    Print["Turn ", tid, " constraints: ", constraints];
  ],
  {i, Length[turnConstraints]}
];

(* ---------- filter word candidates per turn ---------- *)
freeLengths = Union[StringLength[#["bingo"]] & /@ Select[turns, MemberQ[freeTurns, #["id"]] &]];
Print["Free turn word lengths needed: ", freeLengths];

wordsByLen = Association[
  Function[len, len -> Select[allWords, StringLength[#] == len && fitsInBag[#] &]] /@ freeLengths
];
Do[Print[len, "-letter words (unfiltered): ", Length[wordsByLen[len]]], {len, freeLengths}];

(* Per-turn candidates: filter by fixed-letter constraints *)
candidatesPerTurn = Association[Table[
  Module[{t, len, constraints, candidates},
    t = SelectFirst[turns, #["id"] == tid &];
    len = StringLength[t["bingo"]];
    constraints = Lookup[turnConstraints, tid, {}];
    candidates = filterWordsByConstraints[wordsByLen[len], constraints];
    Print["Turn ", tid, ": ", Length[candidates], " candidates (from ",
          Length[wordsByLen[len]], " words of length ", len, ")"];
    tid -> candidates
  ],
  {tid, freeTurns}
]];

(* Collect all unique candidate words and the positions needed for char_at *)
allCandidateWords = Union[Flatten[Values[candidatesPerTurn]]];
Print["Unique candidate words across all free turns: ", Length[allCandidateWords]];

(* ---------- determine which char_at positions are needed per word ---------- *)
(* We need char_at for intersection positions and overlap positions *)
positionsNeeded = <||>;
Do[
  Module[{t1 = ix[[1]], p1 = ix[[2]], t2 = ix[[3]], p2 = ix[[4]]},
    If[MemberQ[freeTurns, t1],
      positionsNeeded[t1] = Union[Lookup[positionsNeeded, t1, {}], {p1}]];
    If[MemberQ[freeTurns, t2],
      positionsNeeded[t2] = Union[Lookup[positionsNeeded, t2, {}], {p2}]];
  ],
  {ix, intersections}
];
Do[
  If[MemberQ[freeTurns, t["id"]] && t["overlap"] =!= Null,
    Module[{tid = t["id"], p = Association[t["overlap"]]["index"]},
      positionsNeeded[tid] = Union[Lookup[positionsNeeded, tid, {}], {p}];
    ]
  ],
  {t, turns}
];

(* Build a map from word -> set of char_at positions needed *)
wordCharPositions = Association[Table[
  Module[{turns4word, positions},
    turns4word = Select[freeTurns, MemberQ[candidatesPerTurn[#], w] &];
    positions = Union[Flatten[Lookup[positionsNeeded, #, {}] & /@ turns4word]];
    w -> positions
  ],
  {w, allCandidateWords}
]];

(* ---------- helper: generate facts for one candidate word ---------- *)
wordFacts[w_String, charPositions_List] :=
  Module[{chars = Characters[w], lc = Counts[Characters[w]]},
    Join[
      Table[
        "char_at(\"" <> w <> "\"," <> ToString[p] <> "," <>
          ToLowerCase[chars[[p]]] <> ").",
        {p, charPositions}
      ],
      KeyValueMap[
        "lcount(\"" <> w <> "\"," <> ToLowerCase[#1] <> "," <>
          ToString[#2] <> ")." &,
        lc
      ]
    ]
  ];

(* ---------- helper: generate facts for a fixed (known) word ---------- *)
fixedWordFacts[t_Association] :=
  Module[{tid = t["id"], w = t["bingo"], chars, lc},
    chars = Characters[w];
    lc = Counts[chars];
    Join[
      {"play(" <> ToString[tid] <> ",\"" <> w <> "\")."},
      Table[
        "char_at(\"" <> w <> "\"," <> ToString[p] <> "," <>
          ToLowerCase[chars[[p]]] <> ").",
        {p, Length[chars]}
      ],
      KeyValueMap[
        "lcount(\"" <> w <> "\"," <> ToLowerCase[#1] <> "," <>
          ToString[#2] <> ")." &,
        lc
      ]
    ]
  ];

(* ---------- build all output lines ---------- *)
fixedTurns = Select[turns, !MemberQ[freeTurns, #["id"]] &];

header = Join[
  {"% Turn lengths"},
  Table["turn_len(" <> ToString[t["id"]] <> "," <>
    ToString[StringLength[t["bingo"]]] <> ").", {t, turns}],
  {""},
  {"% Free turns (Clingo searches these)"},
  Table["free_turn(" <> ToString[tid] <> ").", {tid, freeTurns}],
  {""},
  {"% Tile bag"},
  KeyValueMap["bag(" <> ToLowerCase[#1] <> "," <> ToString[#2] <> ")." &, tileBag],
  {""},
  {"% Intersections"},
  Table["intersect(" <> StringJoin[Riffle[ToString /@ ix, ","]] <> ").",
    {ix, intersections}],
  {""},
  {"% Overlap positions"},
  Cases[turns,
    t_ /; t["overlap"] =!= Null :>
      "overlap_pos(" <> ToString[t["id"]] <> "," <>
        ToString[Association[t["overlap"]]["index"]] <> ")."
  ],
  {""}
];

Print["Generating fixed turn facts..."];
fixedFacts = Flatten[fixedWordFacts /@ fixedTurns];
Print["  done: ", Length[fixedFacts], " lines"];

(* Generate candidate facts — per-turn candidate/2 + score/3 + shared word data *)
Print["Generating candidate facts..."];
turnMap = Association[#["id"] -> # & /@ turns];
candidateFacts = Join[
  {"% Per-turn candidates and scores"},
  Flatten[Table[
    Module[{t = turnMap[tid]},
      Table[
        Module[{s = computeTurnScore[t, w]},
          {"candidate(" <> ToString[tid] <> ",\"" <> w <> "\").",
           "score(" <> ToString[tid] <> ",\"" <> w <> "\"," <> ToString[s] <> ")."}
        ],
        {w, candidatesPerTurn[tid]}
      ]
    ],
    {tid, freeTurns}
  ]],
  {""},
  {"% Word data (char_at, lcount) for all candidate words"},
  Flatten[Table[wordFacts[w, wordCharPositions[w]], {w, allCandidateWords}]]
];
Print["  done: ", Length[candidateFacts], " lines"];

allLines = Join[header,
  {"% --- Fixed turns ---"}, fixedFacts, {""},
  {"% --- Candidates for free turns ---"}, candidateFacts];

(* ---------- write ---------- *)
out = FileNameJoin[{DirectoryName[$InputFileName], "facts.lp"}];
Export[out, StringJoin[Riffle[allLines, "\n"]], "Text"];
Print["Written: ", out];
Print["Total lines: ", Length[allLines]];
