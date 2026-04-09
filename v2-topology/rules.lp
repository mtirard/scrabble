% Perfect Scrabble game — board topology variant.
%
% Fixed turns: play/2 facts are provided directly.
% Free turns: Clingo searches over word candidates.
%
% Blank tiles: fixed letter assignment in blank.lp
%   (e.g. blank(1,e). blank(2,s).)
%
% Tile accounting:
%   T1 (7-letter): 7 tiles drawn from bag
%   T2-T14 (8-letter): 7 new tiles drawn + 1 overlap reused from board
%   Total drawn: 7 + 13*7 = 98.  With 2 blanks → effective cap = bag + blanks.

% Effective bag = base + blanks assigned to that letter
effective_cap(L, Cap + BC) :- bag(L, Cap), BC = #count { ID : blank(ID, L) }.

% Choose one word per free turn (fixed turns already have play/2 facts)
% Candidates are pre-filtered per turn by the WL generator.
1 { play(T, W) : candidate(T, W) } 1 :- free_turn(T).

% Intersection: shared position must carry the same letter
:- play(T1, W1), play(T2, W2),
   intersect(T1, P1, T2, P2),
   char_at(W1, P1, L1),
   char_at(W2, P2, L2),
   L1 != L2.

% Per-turn letter contribution (new tiles drawn from bag).
% T1 (no overlap): full lcount.
% T2-T14: lcount minus 1 for the overlap letter.
contrib(T, L, C) :- play(T, W), lcount(W, L, C), not overlap_pos(T, _).
contrib(T, L, C) :- play(T, W), lcount(W, L, C), overlap_pos(T, P),
                    char_at(W, P, OL), L != OL.
contrib(T, L, C-1) :- play(T, W), lcount(W, L, C), overlap_pos(T, P),
                      char_at(W, P, L), C > 1.
% If overlap letter appears exactly once in the word, it contributes 0
% (C=1, C-1=0 → no contrib atom needed, absence = 0)

% Tile bag constraint: can't use more of a letter than the effective bag has.
% Not exact cover: 14×7=98 tiles drawn from 100-tile bag, so 2 tiles remain.
:- effective_cap(L, Cap),
   #sum { C, T : contrib(T, L, C) } > Cap.

% Maximize total score across free turns.
% score(T, W, S) facts are precomputed by the WL generator.
#maximize { S,T : play(T, W), score(T, W, S) }.

#show play/2.
