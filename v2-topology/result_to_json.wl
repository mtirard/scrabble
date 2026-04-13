(* result_to_json.wl — Parse Clingo output and produce a game JSON.
   Usage: wolframscript -file result_to_json.wl <game.json> <clingo_output_file> [output.json]

   Reads play/2 atoms from Clingo's output, combines with the game layout
   from the JSON file, computes scores (with blank handling), and writes
   a new JSON file. *)

Get[FileNameJoin[{DirectoryName[$InputFileName], "helpers.wl"}]];

(* ---------- parse arguments ---------- *)
args = Rest[$ScriptCommandLine];
If[Length[args] < 2,
  Print["Usage: wolframscript -file result_to_json.wl <game.json> <clingo_output> [output.json]"];
  Exit[1];
];
gameFile = args[[1]];
clingoFile = args[[2]];
outFileArg = If[Length[args] >= 3, args[[3]], None];

(* ---------- load game layout ---------- *)
raw = Import[gameFile, "JSON"];
game = Association[raw];
turns = SortBy[Association /@ game["turns"], #["id"] &];
turnMap = Association[#["id"] -> # & /@ turns];

(* ---------- read Clingo output from file ---------- *)
input = Import[clingoFile, "Text"];

(* Find the last Answer line — atoms are on the line immediately after *)
lines = StringSplit[input, "\n"];
answerIdxs = Flatten[Position[lines,
  s_String /; StringStartsQ[s, "Answer: "]]];
If[Length[answerIdxs] == 0,
  Print["ERROR: No Answer found in Clingo output."];
  Exit[1];
];
lastAnswer = lines[[Last[answerIdxs] + 1]];

(* Parse play(T,"W") atoms *)
plays = Association[
  StringCases[lastAnswer,
    "play(" ~~ t:DigitCharacter.. ~~ ",\"" ~~ w:LetterCharacter.. ~~ "\")" :>
      ToExpression[t] -> w
  ]
];
Print["Parsed ", Length[plays], " play atoms"];

(* ---------- read blank assignments from blank.lp ---------- *)
blankFile = Import[
  FileNameJoin[{DirectoryName[$InputFileName], "blank.lp"}],
  "Text"
];
blankAssignments = Association[
  StringCases[blankFile,
    "blank(" ~~ id:DigitCharacter.. ~~ "," ~~ WhitespaceCharacter... ~~ letter:LetterCharacter ~~ ")." :>
      ToExpression[id] -> ToUpperCase[letter]
  ]
];
Print["Blank assignments: ", Normal[blankAssignments]];

(* ---------- build output turns ---------- *)
(* For blanks: assign each blank to the turn where it saves the least points.
   A blank replacing letter L at position P saves tileValues[L] * letterMult(P)
   from the score. We want to minimize the penalty, so assign the blank to the
   position with the lowest such value. For now, we don't re-solve blank
   placement — we just note which turns use the blank letter and pick the
   cheapest slot. *)

outputTurns = Table[
  Module[{t = turnMap[tid], word},
    word = plays[tid];
    <|
      "id" -> tid,
      "bingo" -> word,
      "row" -> t["row"],
      "col" -> t["col"],
      "direction" -> t["direction"],
      "overlap" -> t["overlap"],
      "blanks" -> Null,  (* filled in below *)
      "score" -> Null     (* filled in below *)
    |>
  ],
  {tid, Sort[Keys[plays]]}
];

(* For each blank, find the cheapest position to place it across all turns.
   Track as list of {blankId, turnId, position, letter}. *)
usedSlots = {};  (* {tid, pos} pairs already taken by a blank *)
blankResults = {};
Do[
  Module[{letter = blankAssignments[blankId], bestTid, bestPos, bestCost = Infinity},
    Do[
      Module[{t = outputTurns[[i]], word, positions, chars, overlapIdx},
        word = t["bingo"];
        chars = Characters[word];
        positions = turnPositions[<|t, "bingo" -> word|>];
        overlapIdx = If[t["overlap"] =!= Null,
          Association[t["overlap"]]["index"], None];
        Do[
          If[chars[[p]] == letter && p =!= overlapIdx &&
             !MemberQ[usedSlots, {t["id"], p}],
            Module[{premium, lm, cost},
              premium = boardPremiums[positions[[p]]];
              lm = Switch[premium, "DL", 2, "TL", 3, _, 1];
              cost = tileValues[letter] * lm;
              If[cost < bestCost,
                bestCost = cost; bestTid = t["id"]; bestPos = p;
              ];
            ]
          ],
          {p, Length[chars]}
        ];
      ],
      {i, Length[outputTurns]}
    ];
    If[bestCost < Infinity,
      AppendTo[usedSlots, {bestTid, bestPos}];
      AppendTo[blankResults, <|"blankId" -> blankId, "turnId" -> bestTid,
                                "pos" -> bestPos, "letter" -> letter|>];
      Print["Blank ", blankId, " (", letter, "): turn ", bestTid,
            " pos ", bestPos, " (cost: ", bestCost, " pts)"];,
      Print["WARNING: Could not place blank ", blankId, " (", letter, ")"];
    ];
  ],
  {blankId, Sort[Keys[blankAssignments]]}
];

(* Build set of board cells that hold blank tiles *)
blankCells = Table[
  Module[{br = blankResults[[i]], t, pos},
    t = SelectFirst[outputTurns, #["id"] == br["turnId"] &];
    pos = turnPositions[<|t, "bingo" -> t["bingo"]|>];
    pos[[br["pos"]]]
  ],
  {i, Length[blankResults]}
];

(* Compute final scores with blank placements.
   If a turn's overlap cell holds a blank tile from a previous turn,
   the overlap position also scores 0. *)
outputTurns = Table[
  Module[{t = outputTurns[[i]], word, turnBlanks, blankPos, score, overlapIdx},
    word = t["bingo"];
    turnBlanks = Select[blankResults, #["turnId"] == t["id"] &];
    blankPos = #["pos"] & /@ turnBlanks;
    (* Check if overlap tile is a blank placed by another turn *)
    If[t["overlap"] =!= Null,
      overlapIdx = Association[t["overlap"]]["index"];
      Module[{overlapCell = turnPositions[<|t, "bingo" -> word|>][[overlapIdx]]},
        If[MemberQ[blankCells, overlapCell] && !MemberQ[blankPos, overlapIdx],
          AppendTo[blankPos, overlapIdx]];
      ];
    ];
    score = computeTurnScore[
      <|"row" -> t["row"], "col" -> t["col"],
        "direction" -> t["direction"], "bingo" -> word,
        "overlap" -> t["overlap"]|>,
      word, blankPos
    ];
    <|t,
      "blanks" -> If[Length[turnBlanks] > 0,
        <|"indices" -> #["pos"] & /@ turnBlanks,
          "tile" -> turnBlanks[[1]]["letter"]|>,
        Null
      ],
      "score" -> score
    |>
  ],
  {i, Length[outputTurns]}
];

totalScore = Total[#["score"] & /@ outputTurns];
Print["Total game score: ", totalScore];

(* ---------- write JSON ---------- *)
outputGame = <|
  "id" -> game["id"] <> "-optimized",
  "timestamp" -> DateString[Now, "ISODateTime"],
  "total_score" -> totalScore,
  "turns" -> Normal /@ outputTurns
|>;

outFile = If[outFileArg =!= None,
  outFileArg,
  FileNameJoin[{DirectoryName[$InputFileName],
    "result-" <> DateString[Now, {"Year","-","Month","-","Day"}] <> ".json"}]
];
Export[outFile, outputGame, "JSON"];
Print["Written: ", outFile];
