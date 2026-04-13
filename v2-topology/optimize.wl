(* optimize.wl — Iterative score optimization loop.
   Single WL kernel, shells out to clingo only.

   Usage: wolframscript -file optimize.wl [rounds] [workers] [turns_to_free] [game.json]
   Example: wolframscript -file optimize.wl 10 8 4 4L4OidxbYl09QWsaGaY3.json

   Each round launches `workers` parallel clingo solves, each trying a
   different random set of free turns. Best improvement is kept. *)

Get[FileNameJoin[{DirectoryName[$InputFileName], "helpers.wl"}]];

(* ---------- parse arguments ---------- *)
args = Rest[$ScriptCommandLine];
rounds = If[Length[args] >= 1, ToExpression[args[[1]]], 10];
workers = If[Length[args] >= 2, ToExpression[args[[2]]], 8];
nFree = If[Length[args] >= 3, ToExpression[args[[3]]], 4];
originalGameFile = If[Length[args] >= 4, args[[4]],
  FileNameJoin[{DirectoryName[$InputFileName], "4L4OidxbYl09QWsaGaY3.json"}]];
bestGameFile = FileNameJoin[{DirectoryName[$InputFileName], "best-game.json"}];
blankFile = FileNameJoin[{DirectoryName[$InputFileName], "blank.lp"}];
rulesFile = FileNameJoin[{DirectoryName[$InputFileName], "rules.lp"}];
scriptDir = DirectoryName[$InputFileName];
projectRoot = DirectoryName[scriptDir];

(* ---------- load and pre-filter word list once ---------- *)
allWords = ReadList[FileNameJoin[{projectRoot, "CSW21.txt"}], String];
WriteString["stdout", "Loaded ", Length[allWords], " words\n"];

(* Pre-filter by length and tile bag compatibility — the expensive step *)
filteredByLen = Association[Table[
  len -> Select[allWords, StringLength[#] == len && fitsInBag[#] &],
  {len, {7, 8}}
]];
WriteString["stdout", "Pre-filtered: ",
  Length[filteredByLen[7]], " 7-letter, ",
  Length[filteredByLen[8]], " 8-letter\n"];

(* ---------- initialize best game ---------- *)
If[!FileExistsQ[bestGameFile],
  WriteString["stdout", "Initializing best game from ", originalGameFile, "\n"];
  raw = Import[originalGameFile, "JSON"];
  game = Association[raw];
  turns = SortBy[Association /@ game["turns"], #["id"] &];
  total = Total[Table[
    Module[{t = turns[[i]], bp},
      bp = If[t["blanks"] =!= Null, Association[t["blanks"]]["indices"], {}];
      computeTurnScore[t, t["bingo"], bp]
    ], {i, Length[turns]}
  ]];
  Export[bestGameFile, <|game, "total_score" -> total|>, "JSON"];
  WriteString["stdout", "Original total: ", total, "\n"];
];

loadGame[file_] := Module[{raw, game, turns},
  raw = Import[file, "JSON"];
  game = Association[raw];
  turns = SortBy[Association /@ game["turns"], #["id"] &];
  <|"game" -> game, "turns" -> turns|>
];

bestData = loadGame[bestGameFile];
bestScore = bestData["game"]["total_score"];
WriteString["stdout", "Starting score: ", bestScore, "\n"];
WriteString["stdout", "Rounds: ", rounds, ", workers: ", workers,
  ", free turns: ", nFree, "\n---\n"];

(* ---------- generate facts for a given game + free turns ---------- *)
(* Returns the facts file path *)
generateFacts[turns_List, freeTurns_List, factsFile_String] := Module[
  {intersections, turnConstraints, freeLengths, wordsByLen,
   candidatesPerTurn, allCandidateWords, positionsNeeded,
   wordCharPositions, fixedTurns, header, fixedFacts, candidateFacts,
   allLines, turnMap},

  intersections = computeIntersections[turns];
  turnConstraints = computeTurnConstraints[turns, intersections, freeTurns];

  freeLengths = Union[StringLength[#["bingo"]] & /@
    Select[turns, MemberQ[freeTurns, #["id"]] &]];
  wordsByLen = Association[Function[len, len -> filteredByLen[len]] /@ freeLengths];

  candidatesPerTurn = Association[Table[
    Module[{t, len, constraints, candidates},
      t = SelectFirst[turns, #["id"] == tid &];
      len = StringLength[t["bingo"]];
      constraints = Lookup[turnConstraints, tid, {}];
      candidates = filterWordsByConstraints[wordsByLen[len], constraints];
      tid -> candidates
    ], {tid, freeTurns}
  ]];

  allCandidateWords = Union[Flatten[Values[candidatesPerTurn]]];

  positionsNeeded = <||>;
  Do[Module[{t1 = ix[[1]], p1 = ix[[2]], t2 = ix[[3]], p2 = ix[[4]]},
    If[MemberQ[freeTurns, t1],
      positionsNeeded[t1] = Union[Lookup[positionsNeeded, t1, {}], {p1}]];
    If[MemberQ[freeTurns, t2],
      positionsNeeded[t2] = Union[Lookup[positionsNeeded, t2, {}], {p2}]];
  ], {ix, intersections}];
  Do[If[MemberQ[freeTurns, t["id"]] && t["overlap"] =!= Null,
    Module[{tid = t["id"], p = Association[t["overlap"]]["index"]},
      positionsNeeded[tid] = Union[Lookup[positionsNeeded, tid, {}], {p}];
    ]], {t, turns}];

  wordCharPositions = Association[Table[
    Module[{t4w, pos},
      t4w = Select[freeTurns, MemberQ[candidatesPerTurn[#], w] &];
      pos = Union[Flatten[Lookup[positionsNeeded, #, {}] & /@ t4w]];
      w -> pos
    ], {w, allCandidateWords}
  ]];

  wordFacts[w_String, charPos_List] :=
    Module[{chars = Characters[w], lc = Counts[Characters[w]]},
      Join[
        Table["char_at(\"" <> w <> "\"," <> ToString[p] <> "," <>
          ToLowerCase[chars[[p]]] <> ").", {p, charPos}],
        KeyValueMap["lcount(\"" <> w <> "\"," <> ToLowerCase[#1] <> "," <>
          ToString[#2] <> ")." &, lc]
      ]
    ];

  fixedWordFacts[t_Association] :=
    Module[{tid = t["id"], w = t["bingo"], chars, lc},
      chars = Characters[w]; lc = Counts[chars];
      Join[
        {"play(" <> ToString[tid] <> ",\"" <> w <> "\")."},
        Table["char_at(\"" <> w <> "\"," <> ToString[p] <> "," <>
          ToLowerCase[chars[[p]]] <> ").", {p, Length[chars]}],
        KeyValueMap["lcount(\"" <> w <> "\"," <> ToLowerCase[#1] <> "," <>
          ToString[#2] <> ")." &, lc]
      ]
    ];

  fixedTurns = Select[turns, !MemberQ[freeTurns, #["id"]] &];
  turnMap = Association[#["id"] -> # & /@ turns];

  header = Join[
    {"% Turn lengths"},
    Table["turn_len(" <> ToString[t["id"]] <> "," <>
      ToString[StringLength[t["bingo"]]] <> ").", {t, turns}],
    {""},
    {"% Free turns"},
    Table["free_turn(" <> ToString[tid] <> ").", {tid, freeTurns}],
    {""},
    {"% Tile bag"},
    KeyValueMap["bag(" <> ToLowerCase[#1] <> "," <> ToString[#2] <> ")." &,
      tileBag],
    {""},
    {"% Intersections"},
    Table["intersect(" <> StringJoin[Riffle[ToString /@ ix, ","]] <> ").",
      {ix, intersections}],
    {""},
    {"% Overlap positions"},
    Cases[turns, t_ /; t["overlap"] =!= Null :>
      "overlap_pos(" <> ToString[t["id"]] <> "," <>
        ToString[Association[t["overlap"]]["index"]] <> ")."],
    {""}
  ];

  fixedFacts = Flatten[fixedWordFacts /@ fixedTurns];

  candidateFacts = Join[
    {"% Per-turn candidates and scores"},
    Flatten[Table[
      Module[{t = turnMap[tid]},
        Table[Module[{s = computeTurnScore[t, w]},
          {"candidate(" <> ToString[tid] <> ",\"" <> w <> "\").",
           "score(" <> ToString[tid] <> ",\"" <> w <> "\"," <> ToString[s] <> ")."}
        ], {w, candidatesPerTurn[tid]}]
      ], {tid, freeTurns}
    ]],
    {""},
    {"% Word data"},
    Flatten[Table[wordFacts[w, wordCharPositions[w]], {w, allCandidateWords}]]
  ];

  allLines = Join[header,
    {"% --- Fixed turns ---"}, fixedFacts, {""},
    {"% --- Candidates ---"}, candidateFacts];

  Export[factsFile, StringJoin[Riffle[allLines, "\n"]], "Text"];
  Length[allCandidateWords]
];

(* ---------- parse clingo output ---------- *)
parseClingoResult[output_String] := Module[{lines, answerIdxs, lastAnswer, plays},
  If[!StringContainsQ[output, "OPTIMUM FOUND"], Return[$Failed]];
  lines = StringSplit[output, "\n"];
  answerIdxs = Flatten[Position[lines,
    s_String /; StringStartsQ[s, "Answer: "]]];
  If[Length[answerIdxs] == 0, Return[$Failed]];
  lastAnswer = lines[[Last[answerIdxs] + 1]];
  plays = Association[StringCases[lastAnswer,
    "play(" ~~ t:DigitCharacter.. ~~ ",\"" ~~ w:LetterCharacter.. ~~ "\")" :>
      ToExpression[t] -> w
  ]];
  plays
];

(* ---------- compute game score from plays ---------- *)
scoreGame[turns_List, plays_Association] := Module[
  {blankText, blankAssignments, outputTurns, usedSlots, blankResults, totalScore},

  blankText = Import[blankFile, "Text"];
  blankAssignments = Association[StringCases[blankText,
    "blank(" ~~ id:DigitCharacter.. ~~ "," ~~ WhitespaceCharacter... ~~
      letter:LetterCharacter ~~ ")." :>
      ToExpression[id] -> ToUpperCase[letter]
  ]];

  outputTurns = Table[
    <|turns[[i]], "bingo" -> plays[turns[[i]]["id"]]|>,
    {i, Length[turns]}
  ];

  (* Assign blanks to cheapest positions *)
  usedSlots = {};
  blankResults = {};
  Do[Module[{letter = blankAssignments[blankId],
             bestTid, bestPos, bestCost = Infinity},
    Do[Module[{t = outputTurns[[i]], word, positions, chars, overlapIdx},
      word = t["bingo"];
      chars = Characters[word];
      positions = turnPositions[<|t, "bingo" -> word|>];
      overlapIdx = If[t["overlap"] =!= Null,
        Association[t["overlap"]]["index"], None];
      Do[If[chars[[p]] == letter && p =!= overlapIdx &&
            !MemberQ[usedSlots, {t["id"], p}],
        Module[{premium, lm, cost},
          premium = boardPremiums[positions[[p]]];
          lm = Switch[premium, "DL", 2, "TL", 3, _, 1];
          cost = tileValues[letter] * lm;
          If[cost < bestCost, bestCost = cost;
            bestTid = t["id"]; bestPos = p];
        ]], {p, Length[chars]}];
    ], {i, Length[outputTurns]}];
    If[bestCost < Infinity,
      AppendTo[usedSlots, {bestTid, bestPos}];
      AppendTo[blankResults, <|"turnId" -> bestTid, "pos" -> bestPos,
                                "letter" -> letter|>];
    ];
  ], {blankId, Sort[Keys[blankAssignments]]}];

  (* Build set of board cells that hold blank tiles *)
  blankCells = Table[
    Module[{br = blankResults[[j]], t, pos},
      t = SelectFirst[outputTurns, #["id"] == br["turnId"] &];
      pos = turnPositions[<|t, "bingo" -> t["bingo"]|>];
      pos[[br["pos"]]]
    ], {j, Length[blankResults]}
  ];

  (* Compute scores — if overlap cell holds a blank, that position scores 0 *)
  totalScore = Total[Table[
    Module[{t = outputTurns[[i]], blankPos, overlapIdx},
      blankPos = #["pos"] & /@ Select[blankResults, #["turnId"] == t["id"] &];
      If[t["overlap"] =!= Null,
        overlapIdx = Association[t["overlap"]]["index"];
        Module[{overlapCell = turnPositions[<|t, "bingo" -> t["bingo"]|>][[overlapIdx]]},
          If[MemberQ[blankCells, overlapCell] && !MemberQ[blankPos, overlapIdx],
            AppendTo[blankPos, overlapIdx]];
        ];
      ];
      computeTurnScore[
        <|"row" -> t["row"], "col" -> t["col"],
          "direction" -> t["direction"], "bingo" -> t["bingo"],
          "overlap" -> t["overlap"]|>,
        t["bingo"], blankPos
      ]
    ], {i, Length[outputTurns]}
  ]];

  <|"total" -> totalScore, "plays" -> plays, "blanks" -> blankResults|>
];

(* ---------- save game JSON ---------- *)
saveGame[turns_List, scored_Association, file_String] := Module[
  {outputTurns, blankCells},

  (* Build blank cell map for overlap scoring *)
  blankCells = Table[
    Module[{br = scored["blanks"][[j]], t, pos},
      t = SelectFirst[turns, #["id"] == br["turnId"] &];
      pos = turnPositions[<|t, "bingo" -> scored["plays"][t["id"]]|>];
      pos[[br["pos"]]]
    ], {j, Length[scored["blanks"]]}
  ];

  outputTurns = Table[
    Module[{t = turns[[i]], word, turnBlanks, blankPos, score, overlapIdx},
      word = scored["plays"][t["id"]];
      turnBlanks = Select[scored["blanks"], #["turnId"] == t["id"] &];
      blankPos = #["pos"] & /@ turnBlanks;
      (* Check if overlap tile is a blank from another turn *)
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
      <|"id" -> t["id"], "bingo" -> word,
        "row" -> t["row"], "col" -> t["col"],
        "direction" -> t["direction"],
        "overlap" -> t["overlap"],
        "blanks" -> If[Length[turnBlanks] > 0,
          <|"indices" -> #["pos"] & /@ turnBlanks,
            "tile" -> turnBlanks[[1]]["letter"]|>, Null],
        "score" -> score
      |>
    ], {i, Length[turns]}
  ];
  Export[file, <|
    "id" -> "optimized",
    "timestamp" -> DateString[Now, "ISODateTime"],
    "total_score" -> Total[#["score"] & /@ outputTurns],
    "turns" -> Normal /@ outputTurns
  |>, "JSON"];
];

(* ---------- run one worker: generate facts + solve ---------- *)
(* Returns result association. Facts generation is sequential (CPU-bound WL),
   but clingo runs are launched in parallel via StartProcess. *)
runWorker[turns_List, freeTurns_List, workerId_Integer] := Module[
  {factsFile, outFile, nCandidates},
  factsFile = FileNameJoin[{scriptDir, "facts-w" <> ToString[workerId] <> ".lp"}];
  outFile = FileNameJoin[{$TemporaryDirectory, "clingo-w" <> ToString[workerId] <> ".txt"}];

  nCandidates = generateFacts[turns, freeTurns, factsFile];

  <|"freeTurns" -> freeTurns, "factsFile" -> factsFile,
    "outFile" -> outFile, "candidates" -> nCandidates|>
];

(* ---------- main loop ---------- *)
SeedRandom[];

Do[
  Module[{turnSets, workerData, procs, results, improved = False},
    turnSets = Table[Sort[RandomSample[Range[2, 14], nFree]], {workers}];

    WriteString["stdout", "Round ", round, "/", rounds, "\n"];

    (* Step 1: generate all facts files sequentially *)
    WriteString["stdout", "  Generating facts..."];
    workerData = Table[
      Module[{wd},
        wd = runWorker[bestData["turns"], turnSets[[i]], i];
        WriteString["stdout", " ", i];
        wd
      ],
      {i, workers}
    ];
    WriteString["stdout", " done\n  Solving..."];

    (* Step 2: launch all clingo processes in parallel *)
    procs = Table[
      Module[{wd = workerData[[i]]},
        StartProcess[{"/bin/sh", "-c",
          "clingo " <> wd["factsFile"] <> " " <> rulesFile <> " " <> blankFile <>
          " --opt-mode=optN --models=0 --time-limit=120 > " <> wd["outFile"] <> " 2>&1"}]
      ],
      {i, workers}
    ];

    (* Step 3: wait for all to finish *)
    While[AnyTrue[procs, ProcessStatus[#] === "Running" &],
      Pause[0.5]];
    WriteString["stdout", " done\n"];

    (* Step 4: parse results *)
    Do[
      Module[{wd = workerData[[i]], output, plays, scored},
        output = Import[wd["outFile"], "Text"];
        plays = parseClingoResult[output];

        WriteString["stdout", "  [",
          StringJoin[Riffle[ToString /@ wd["freeTurns"], ","]], "]",
          " cands=", wd["candidates"]];

        If[plays === $Failed,
          WriteString["stdout", " FAIL\n"],
          (* else *)
          scored = scoreGame[bestData["turns"], plays];
          WriteString["stdout", " score=", scored["total"]];
          If[scored["total"] > bestScore,
            WriteString["stdout", " >>> +", scored["total"] - bestScore, "\n"];
            bestScore = scored["total"];
            saveGame[bestData["turns"], scored, bestGameFile];
            bestData = loadGame[bestGameFile];
            improved = True,
            WriteString["stdout", "\n"]
          ];
        ];
      ],
      {i, workers}
    ];

    If[!improved, WriteString["stdout", "  No improvement\n"]];
  ],
  {round, rounds}
];

(* ---------- cleanup worker files ---------- *)
Do[Quiet[DeleteFile[f]], {f, FileNames["facts-w*.lp", scriptDir]}];

(* ---------- final summary ---------- *)
WriteString["stdout", "---\nFinal best score: ", bestScore, "\n"];
finalData = loadGame[bestGameFile];
Do[Module[{t = finalData["turns"][[i]]},
  WriteString["stdout", "  T", t["id"], ": ", t["bingo"], " = ", t["score"],
    If[t["blanks"] =!= Null,
      " (blank at " <> ToString[Association[t["blanks"]]["indices"]] <> ")", ""],
    "\n"];
], {i, Length[finalData["turns"]]}];
