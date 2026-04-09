% Perfect Scrabble Game (no blanks)
%
% 14 bingos x 7 letters = 98 tiles = exactly the non-blank tile bag.
% So every letter must be used EXACTLY bag[L] times — exact cover.

14 { chosen(W) : word(W) } 14.

% Exact cover: each letter used exactly its bag count
:- bag(L, Cap),
   #sum { C, W : chosen(W), uses(W, L, C) } != Cap.

#show chosen/1.
