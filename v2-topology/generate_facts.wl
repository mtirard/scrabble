(* Generate Clingo facts for the board-topology problem.
   Usage: wolframscript -file generate_topology_facts.wl [free turn IDs...]
   Example: wolframscript -file generate_topology_facts.wl 13 14

   Free turns: Clingo searches over word candidates.
   Fixed turns: pinned to the words from the JSON game.
   If no free turns specified, defaults to {13, 14}. *)

(* ---------- parse arguments ---------- *)
args = Rest[$ScriptCommandLine];  (* drop script path *)
freeTurns = If[Length[args] > 0,
  ToExpression /@ args,
  {13, 14}
];
Print["Free turns: ", freeTurns];

(* ---------- load game ---------- *)
projectRoot = DirectoryName[DirectoryName[$InputFileName]];

raw = Import[
  FileNameJoin[{DirectoryName[$InputFileName],
    "perfect-scrabble-games-2026-04-09.json"}],
  "JSON"
];
game = Association[raw];
turns = SortBy[Association /@ game["turns"], #["id"] &];

(* ---------- load & filter words ---------- *)
allWords = ReadList[
  FileNameJoin[{projectRoot, "CSW21.txt"}],
  String
];

tileBag = <|
  "A"->9,"B"->2,"C"->2,"D"->4,"E"->12,"F"->2,"G"->3,"H"->2,
  "I"->9,"J"->1,"K"->1,"L"->4,"M"->2,"N"->6,"O"->8,"P"->2,
  "Q"->1,"R"->6,"S"->4,"T"->6,"U"->4,"V"->2,"W"->2,"X"->1,
  "Y"->2,"Z"->1
|>;

fitsInBag[w_String] := AllTrue[
  Normal[Counts[Characters[w]]],
  tileBag[#[[1]]] >= #[[2]] &
];

(* Only load words of lengths needed by free turns *)
freeLengths = Union[StringLength[#["bingo"]] & /@ Select[turns, MemberQ[freeTurns, #["id"]] &]];
Print["Free turn word lengths needed: ", freeLengths];

wordsByLen = Association[
  Function[len, len -> Select[allWords, StringLength[#] == len && fitsInBag[#] &]] /@ freeLengths
];
Do[Print[len, "-letter words: ", Length[wordsByLen[len]]], {len, freeLengths}];

(* ---------- compute intersections ---------- *)
positions[t_] := Module[
  {r = t["row"], c = t["col"], d = t["direction"],
   len = StringLength[t["bingo"]]},
  If[d == "H",
    Table[{r, c + i - 1}, {i, len}],
    Table[{r + i - 1, c}, {i, len}]
  ]
];

intersections = Flatten[Table[
  Module[{p1 = positions[turns[[i]]], p2 = positions[turns[[j]]], shared},
    shared = Intersection[p1, p2];
    If[Length[shared] == 0, Nothing,
      Module[{pos = shared[[1]]},
        {turns[[i]]["id"], Position[p1, pos][[1, 1]],
         turns[[j]]["id"], Position[p2, pos][[1, 1]]}
      ]
    ]
  ],
  {i, Length[turns]}, {j, i + 1, Length[turns]}
], 1];

Print["Intersections: ", Length[intersections]];

(* ---------- determine which char_at positions are needed per word length ---------- *)
(* Only for free turns — fixed turns don't need char_at for word candidates *)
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
(* Also need char_at at overlap positions for free turns *)
Do[
  If[MemberQ[freeTurns, t["id"]] && t["overlap"] =!= Null,
    Module[{tid = t["id"], p = Association[t["overlap"]]["index"]},
      positionsNeeded[tid] = Union[Lookup[positionsNeeded, tid, {}], {p}];
    ]
  ],
  {t, turns}
];

(* Group needed positions by word length *)
charPosByLen = <||>;
Do[
  Module[{len = StringLength[Select[turns, #["id"] == tid &][[1]]["bingo"]]},
    charPosByLen[len] = Union[Lookup[charPosByLen, len, {}],
                              Lookup[positionsNeeded, tid, {}]];
  ],
  {tid, freeTurns}
];
Do[Print["char_at positions for ", len, "-letter words: ", charPosByLen[len]],
  {len, freeLengths}];

(* ---------- helper: generate facts for one word ---------- *)
wordFacts[w_String, tag_String, charPositions_List] :=
  Module[{chars = Characters[w], lc = Counts[Characters[w]]},
    Join[
      {tag <> "(\"" <> w <> "\")."},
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
  Module[{tid = t["id"], w = t["bingo"], chars, lc, overlapPos, overlapLetter},
    chars = Characters[w];
    lc = Counts[chars];
    overlapPos = If[t["overlap"] =!= Null, Association[t["overlap"]]["index"], None];
    overlapLetter = If[t["overlap"] =!= Null, Association[t["overlap"]]["tile"], None];
    Join[
      (* Pin this turn to this word *)
      {"play(" <> ToString[tid] <> ",\"" <> w <> "\")."},
      (* char_at for all positions (needed for intersection checks with free turns) *)
      Table[
        "char_at(\"" <> w <> "\"," <> ToString[p] <> "," <>
          ToLowerCase[chars[[p]]] <> ").",
        {p, Length[chars]}
      ],
      (* lcount for tile accounting *)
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

(* Generate word candidates — one set per word length, not per turn *)
allWordFacts = {};
Do[
  Module[{tag, words, charPos},
    tag = "word" <> ToString[len];
    words = wordsByLen[len];
    charPos = Lookup[charPosByLen, len, {}];
    Print["Generating ", tag, " facts (",
          Length[words], " candidates, char_at positions: ", charPos, ")..."];
    AppendTo[allWordFacts, {"% Word candidates: " <> tag}];
    AppendTo[allWordFacts,
      Flatten[Table[wordFacts[w, tag, charPos], {w, words}]]];
  ],
  {len, freeLengths}
];
allWordFacts = Flatten[allWordFacts];
Print["  total word fact lines: ", Length[allWordFacts]];

allLines = Join[header,
  {"% --- Fixed turns ---"}, fixedFacts, {""},
  {"% --- Word candidates for free turns ---"}, allWordFacts];

(* ---------- write ---------- *)
out = FileNameJoin[{DirectoryName[$InputFileName], "facts.lp"}];
Export[out, StringJoin[Riffle[allLines, "\n"]], "Text"];
Print["Written: ", out];
Print["Total lines: ", Length[allLines]];
