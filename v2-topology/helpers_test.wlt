(* helpers_test.wlt — Tests for v2-topology/helpers.wl *)

Get[FileNameJoin[{DirectoryName[$TestFileName], "helpers.wl"}]];

(* ===== turnPositions ===== *)

VerificationTest[
  turnPositions[<|"row" -> 7, "col" -> 1, "direction" -> "H", "bingo" -> "TACKERS"|>],
  {{7,1},{7,2},{7,3},{7,4},{7,5},{7,6},{7,7}},
  TestID -> "turnPositions-horizontal"
]

VerificationTest[
  turnPositions[<|"row" -> 0, "col" -> 3, "direction" -> "V", "bingo" -> "VANILLIC"|>],
  {{0,3},{1,3},{2,3},{3,3},{4,3},{5,3},{6,3},{7,3}},
  TestID -> "turnPositions-vertical"
]

(* ===== fitsInBag ===== *)

VerificationTest[
  fitsInBag["TACKERS"],
  True,
  TestID -> "fitsInBag-valid-word"
]

VerificationTest[
  fitsInBag["ZZZZZZZ"],
  False,
  TestID -> "fitsInBag-exceeds-bag"
]

(* ===== computeIntersections ===== *)

(* Two perpendicular words sharing one cell *)
VerificationTest[
  computeIntersections[{
    <|"id" -> 1, "row" -> 0, "col" -> 0, "direction" -> "H", "bingo" -> "ABC"|>,
    <|"id" -> 2, "row" -> 0, "col" -> 2, "direction" -> "V", "bingo" -> "CDE"|>
  }],
  {{1, 3, 2, 1}},  (* Turn 1 pos 3 intersects Turn 2 pos 1 *)
  TestID -> "computeIntersections-simple-cross"
]

(* Parallel words that don't cross *)
VerificationTest[
  computeIntersections[{
    <|"id" -> 1, "row" -> 0, "col" -> 0, "direction" -> "H", "bingo" -> "ABC"|>,
    <|"id" -> 2, "row" -> 1, "col" -> 0, "direction" -> "H", "bingo" -> "DEF"|>
  }],
  {},
  TestID -> "computeIntersections-no-intersection"
]

(* ===== classifyIntersection ===== *)

VerificationTest[
  classifyIntersection[{1, 3, 2, 1}, {1, 2}],
  "doubly-free",
  TestID -> "classifyIntersection-doubly-free"
]

VerificationTest[
  classifyIntersection[{1, 3, 2, 1}, {2}],
  "semi-fixed",
  TestID -> "classifyIntersection-semi-fixed-t2-free"
]

VerificationTest[
  classifyIntersection[{1, 3, 2, 1}, {1}],
  "semi-fixed",
  TestID -> "classifyIntersection-semi-fixed-t1-free"
]

VerificationTest[
  classifyIntersection[{1, 3, 2, 1}, {4, 5}],
  "doubly-fixed",
  TestID -> "classifyIntersection-doubly-fixed"
]

(* ===== computeTurnConstraints ===== *)

(* Setup: Turn 1 (fixed, H) = "TACKERS" at (7,1), Turn 2 (free, V) at (7,2).
   They intersect at (7,2): Turn 1 pos 2 = "A", Turn 2 pos 1.
   So Turn 2 must have "A" at position 1. *)
VerificationTest[
  Module[{
    turns = {
      <|"id" -> 1, "row" -> 7, "col" -> 1, "direction" -> "H",
        "bingo" -> "TACKERS", "overlap" -> Null|>,
      <|"id" -> 2, "row" -> 7, "col" -> 2, "direction" -> "V",
        "bingo" -> "AURICLED", "overlap" -> <|"index" -> 1, "tile" -> "A"|>|>
    },
    ixs, result},
    ixs = computeIntersections[turns];
    result = computeTurnConstraints[turns, ixs, {2}];
    result[2]
  ],
  {1 -> "A"},
  TestID -> "computeTurnConstraints-semi-fixed-basic"
]

(* No constraints when the free turn has no semi-fixed intersections *)
VerificationTest[
  Module[{
    turns = {
      <|"id" -> 1, "row" -> 0, "col" -> 0, "direction" -> "H",
        "bingo" -> "ABC", "overlap" -> Null|>,
      <|"id" -> 2, "row" -> 5, "col" -> 5, "direction" -> "V",
        "bingo" -> "DEF", "overlap" -> Null|>
    },
    ixs, result},
    ixs = computeIntersections[turns];
    result = computeTurnConstraints[turns, ixs, {2}];
    result[2]
  ],
  {},
  TestID -> "computeTurnConstraints-no-intersections"
]

(* Overlap constraint added when not covered by intersection *)
VerificationTest[
  Module[{
    turns = {
      <|"id" -> 1, "row" -> 0, "col" -> 0, "direction" -> "H",
        "bingo" -> "ABC", "overlap" -> Null|>,
      <|"id" -> 2, "row" -> 5, "col" -> 0, "direction" -> "V",
        "bingo" -> "DEFG", "overlap" -> <|"index" -> 3, "tile" -> "F"|>|>
    },
    ixs, result},
    ixs = computeIntersections[turns];
    result = computeTurnConstraints[turns, ixs, {2}];
    result[2]
  ],
  {3 -> "F"},
  TestID -> "computeTurnConstraints-overlap-adds-constraint"
]

(* ===== filterWordsByConstraints ===== *)

VerificationTest[
  filterWordsByConstraints[{"APPLE", "ARROW", "AXION", "BEACH"}, {1 -> "A"}],
  {"APPLE", "ARROW", "AXION"},
  TestID -> "filterWordsByConstraints-single-constraint"
]

VerificationTest[
  filterWordsByConstraints[{"APPLE", "ARROW", "AXION", "BEACH"}, {1 -> "A", 2 -> "P"}],
  {"APPLE"},
  TestID -> "filterWordsByConstraints-multiple-constraints"
]

VerificationTest[
  filterWordsByConstraints[{"APPLE", "ARROW", "BEACH"}, {}],
  {"APPLE", "ARROW", "BEACH"},
  TestID -> "filterWordsByConstraints-no-constraints"
]

VerificationTest[
  filterWordsByConstraints[{"APPLE", "ARROW", "BEACH"}, {1 -> "Z"}],
  {},
  TestID -> "filterWordsByConstraints-no-match"
]
