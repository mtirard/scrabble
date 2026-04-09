projectRoot = DirectoryName[DirectoryName[$InputFileName]];

words7 = Select[
  ReadList[FileNameJoin[{projectRoot, "CSW21.txt"}], String],
  StringLength[#] == 7 &
];

tileBag = <|"A"->9,"B"->2,"C"->2,"D"->4,"E"->12,"F"->2,"G"->3,"H"->2,
            "I"->9,"J"->1,"K"->1,"L"->4,"M"->2,"N"->6,"O"->8,"P"->2,
            "Q"->1,"R"->6,"S"->4,"T"->6,"U"->4,"V"->2,"W"->2,"X"->1,
            "Y"->2,"Z"->1|>;

bagLines = KeyValueMap[
  "bag(" <> ToLowerCase[#1] <> "," <> ToString[#2] <> ")." &,
  tileBag
];

wordLines = Flatten @ Table[
  Module[{lc = Counts[Characters[w]]},
    Prepend[
      KeyValueMap[
        "uses(\"" <> w <> "\"," <> ToLowerCase[#1] <> "," <> ToString[#2] <> ")." &,
        lc
      ],
      "word(\"" <> w <> "\")."
    ]
  ],
  {w, words7}
];

out = FileNameJoin[{DirectoryName[$InputFileName], "facts.lp"}];
Export[out, StringJoin[Riffle[Join[bagLines, wordLines], "\n"]], "Text"];
Print["Written: ", out];
Print["Words: ", Length[words7]];
Print["Facts: ", Length[bagLines] + Length[wordLines]];
