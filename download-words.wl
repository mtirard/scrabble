downloadWords[] := Module[
    {source = "https://raw.githubusercontent.com/jwbrennan/wolfram-scrabble-paclet/refs/heads/main/CSW21.txt",
     dest = FileNameJoin[{DirectoryName[$InputFileName], "CSW21.txt"}]},
    Export[dest, Import[source, "Text"], "Text"];
    Print["Saved to: ", dest] (* wl-disable-line SuspiciousSessionSymbol *)
]

downloadWords[]