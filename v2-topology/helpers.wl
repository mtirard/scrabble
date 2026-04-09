(* helpers.wl — Shared helper functions for V2 topology fact generation.
   Loaded by generate_facts.wl; independently testable via helpers_test.wlt. *)

(* ---------- tile bag ---------- *)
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

(* ---------- board positions for a turn ---------- *)
turnPositions[t_Association] := Module[
  {r = t["row"], c = t["col"], d = t["direction"],
   len = StringLength[t["bingo"]]},
  If[d == "H",
    Table[{r, c + i - 1}, {i, len}],
    Table[{r + i - 1, c}, {i, len}]
  ]
];

(* ---------- compute all intersections between turns ---------- *)
(* Returns list of {turnId1, pos1, turnId2, pos2} *)
computeIntersections[turns_List] := Flatten[Table[
  Module[{p1 = turnPositions[turns[[i]]], p2 = turnPositions[turns[[j]]], shared},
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

(* ---------- classify an intersection ---------- *)
(* Returns "doubly-fixed", "semi-fixed", or "doubly-free" *)
classifyIntersection[ix_List, freeTurns_List] := Module[
  {t1 = ix[[1]], t2 = ix[[3]], f1, f2},
  f1 = MemberQ[freeTurns, t1];
  f2 = MemberQ[freeTurns, t2];
  Which[
    f1 && f2, "doubly-free",
    f1 || f2, "semi-fixed",
    True, "doubly-fixed"
  ]
];

(* ---------- compute per-turn fixed-letter constraints ---------- *)
(* For each free turn, returns an Association: turnId -> {pos -> letter, ...}
   where pos is the character position in the free turn's word that must be
   a specific letter due to a semi-fixed intersection with a fixed turn.
   Also includes overlap constraints when the overlap letter is determined
   by a fixed turn's word. *)
computeTurnConstraints[turns_List, intersections_List, freeTurns_List] := Module[
  {constraints = <||>, turnMap},

  (* Build a lookup from turn ID to turn association *)
  turnMap = Association[#["id"] -> # & /@ turns];

  (* Initialize empty constraint lists for each free turn *)
  Do[constraints[tid] = {}, {tid, freeTurns}];

  (* Process semi-fixed intersections *)
  Do[
    Module[{t1 = ix[[1]], p1 = ix[[2]], t2 = ix[[3]], p2 = ix[[4]],
            cls, fixedTid, fixedPos, freeTid, freePos, letter},
      cls = classifyIntersection[ix, freeTurns];
      If[cls == "semi-fixed",
        (* Determine which side is fixed and which is free *)
        If[MemberQ[freeTurns, t1],
          (* t1 is free, t2 is fixed *)
          {freeTid, freePos, fixedTid, fixedPos} = {t1, p1, t2, p2},
          (* t2 is free, t1 is fixed *)
          {freeTid, freePos, fixedTid, fixedPos} = {t2, p2, t1, p1}
        ];
        letter = Characters[turnMap[fixedTid]["bingo"]][[fixedPos]];
        AppendTo[constraints[freeTid], freePos -> letter];
      ];
    ],
    {ix, intersections}
  ];

  (* Process overlap constraints: if a free turn overlaps with a fixed turn's
     board position, the overlap letter is known *)
  Do[
    Module[{t = turnMap[tid], overlapIdx, overlapLetter, overlapPos,
            overlappingTurn, overlappingChars},
      If[t["overlap"] =!= Null,
        overlapIdx = Association[t["overlap"]]["index"];
        overlapLetter = ToUpperCase[Association[t["overlap"]]["tile"]];
        (* The overlap letter is determined by the board — it's always fixed
           because some prior turn placed that tile. Check if this constraint
           is already captured by a semi-fixed intersection. *)
        If[!MemberQ[constraints[tid][[All, 1]], overlapIdx],
          AppendTo[constraints[tid], overlapIdx -> overlapLetter];
        ];
      ];
    ],
    {tid, freeTurns}
  ];

  (* Sort constraints by position for consistency *)
  Association[# -> SortBy[constraints[#], First] & /@ freeTurns]
];

(* ---------- filter words by position->letter constraints ---------- *)
filterWordsByConstraints[words_List, constraints_List] :=
  If[Length[constraints] == 0,
    words,
    Select[words, Function[w,
      AllTrue[constraints, Characters[w][[#[[1]]]] == #[[2]] &]
    ]]
  ];

(* ---------- tile point values ---------- *)
tileValues = <|
  "A"->1,"B"->3,"C"->3,"D"->2,"E"->1,"F"->4,"G"->2,"H"->4,
  "I"->1,"J"->8,"K"->5,"L"->1,"M"->3,"N"->1,"O"->1,"P"->3,
  "Q"->10,"R"->1,"S"->1,"T"->1,"U"->1,"V"->4,"W"->4,"X"->8,
  "Y"->4,"Z"->10
|>;

(* ---------- board premium squares ---------- *)
(* 15x15 grid, 0-indexed rows and columns.
   "." = normal, "DL" = double letter, "TL" = triple letter,
   "DW" = double word, "TW" = triple word.
   The board is symmetric under 4-fold rotation. *)
boardPremiums = With[{
  row = {
    {"TW",".",".", "DL",".",".",".", "TW",".",".",".", "DL",".",".","TW"},
    {".","DW",".",".",".", "TL",".",".",".","TL",".",".",".", "DW","."},
    {".",".","DW",".",".",".", "DL",".","DL",".",".",".",  "DW",".","."},
    {"DL",".",".","DW",".",".",".", "DL",".",".",".", "DW",".",".", "DL"},
    {".",".",".",".","DW",".",".",".",".",".","DW",".",".",".","."},
    {".","TL",".",".",".", "TL",".",".",".","TL",".",".",".", "TL","."},
    {".",".","DL",".",".",".", "DL",".","DL",".",".",".", "DL",".","."},
    {"TW",".",".","DL",".",".",".", "DW",".",".",".", "DL",".",".", "TW"},
    {".",".","DL",".",".",".", "DL",".","DL",".",".",".", "DL",".","."},
    {".","TL",".",".",".", "TL",".",".",".","TL",".",".",".", "TL","."},
    {".",".",".",".","DW",".",".",".",".",".","DW",".",".",".","."},
    {"DL",".",".","DW",".",".",".", "DL",".",".",".", "DW",".",".", "DL"},
    {".",".","DW",".",".",".", "DL",".","DL",".",".",".", "DW",".","."},
    {".","DW",".",".",".", "TL",".",".",".","TL",".",".",".", "DW","."},
    {"TW",".",".", "DL",".",".",".", "TW",".",".",".", "DL",".",".","TW"}
  }},
  Association[
    Flatten[Table[{r, c} -> row[[r + 1, c + 1]], {r, 0, 14}, {c, 0, 14}]]
  ]
];

(* ---------- scoring ---------- *)
(* Compute the score for a word played on a given turn.
   turn: Association with keys "row", "col", "direction", "bingo", "overlap"
   word: the word string being played (same length as turn's bingo)
   blankPositions: list of 1-based positions in the word that are blanks (score 0).
                   Default {} — ignoring blanks for now. *)
computeTurnScore[turn_Association, word_String, blankPositions_List: {}] :=
  Module[{positions, chars, overlapIdx, letterMult, wordMult,
          isNew, baseSum, pos},
    positions = turnPositions[<|turn, "bingo" -> word|>];
    chars = Characters[word];
    overlapIdx = If[turn["overlap"] =!= Null,
      Association[turn["overlap"]]["index"], None];

    (* Determine which positions are newly placed tiles *)
    isNew = Table[i =!= overlapIdx, {i, Length[chars]}];

    (* Compute letter values with multipliers *)
    baseSum = Total[Table[
      Module[{val, premium},
        val = If[MemberQ[blankPositions, i], 0, tileValues[chars[[i]]]];
        If[isNew[[i]],
          premium = boardPremiums[positions[[i]]];
          letterMult = Switch[premium, "DL", 2, "TL", 3, _, 1];
          val * letterMult,
          (* Overlap tile: face value, no multiplier *)
          val
        ]
      ],
      {i, Length[chars]}
    ]];

    (* Word multipliers: only from newly placed tile positions *)
    wordMult = Times @@ Table[
      If[isNew[[i]],
        Switch[boardPremiums[positions[[i]]], "DW", 2, "TW", 3, _, 1],
        1
      ],
      {i, Length[chars]}
    ];

    baseSum * wordMult + 50  (* +50 bingo bonus always *)
  ];
