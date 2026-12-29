import type { Ink } from "./palette.ts";

export type Sprite = readonly string[];

export const inks: { readonly [key: string]: Ink } = {
  S: "sand",
  F: "fog",
  A: "ash",
  D: "stone",
  N: "night",
  G: "leaf",
  M: "moss",
  K: "kelp",
  O: "ember",
  R: "rust",
  C: "coal",
};

export const mark: Sprite = [
  "...GGG..GGG...",
  ".GG...GGG..GG.",
  "G....GGSG....G",
  "G.....GS.....G",
  ".......S......",
  ".......S......",
  "......S.......",
  "......S.......",
  "......S.......",
  "..SSSSSSSSSS..",
  ".SSSSSSSSSSSS.",
  "..............",
  "GG..GG..GG..GG",
];

export const phone: Sprite = [
  "......SSSS.....",
  "......SGGS.....",
  "......SGGS.....",
  "......SGGS.....",
  "......SSSS.....",
  ".SSSSSSSSSSSSS.",
  "..FSSSSSSSSSF..",
  "...FFFFFFFFF...",
];

export const laptop: Sprite = [
  "....SSSSSSSSS....",
  "....SGGGGGGGS....",
  "....SGGGGGGGS....",
  "....SGGGGGGGS....",
  "...SSSSSSSSSSS...",
  ".SSSSSSSSSSSSSSS.",
  "..FSSSSSSSSSSSF..",
  "...FFFFFFFFFFF...",
];

export const server: Sprite = [
  "......SSSSSSS......",
  "......SGFFFFS......",
  "......SSSSSSS......",
  "......SGFFFFS......",
  "......SSSSSSS......",
  "......SGFFFFS......",
  ".SSSSSSSSSSSSSSSSS.",
  "..FSSSSSSSSSSSSSF..",
  "...FFFFFFFFFFFFF...",
];

export const raft: Sprite = [
  "......OO.....",
  "......O.O....",
  "......OO.....",
  "......O......",
  ".OOOOOOOOOOO.",
  "..RROOOOORR..",
  "...RRRRRRR...",
];

export const lighthouse: Sprite = [
  ".......S.......",
  "......SSS......",
  ".....SSSSS.....",
  "....SSSSSSS....",
  "....S.LLL.S....",
  "....S.LLL.S....",
  "....S.LLL.S....",
  "...SSSSSSSSS...",
  "....F.F.F.F....",
  "....SSSSSSS....",
  "....SSSSSSS....",
  "....SSSSSSS....",
  "....GGGGGGG....",
  "....GGGGGGG....",
  "....GGGGGGG....",
  "....SSSSSSF....",
  "...SSSSSSSSF...",
  "...SSSSSSSSF...",
  "...GGGGGGGGM...",
  "...GGGGGGGGM...",
  "...GGGGGGGGM...",
  "...SSSSSSSSF...",
  "...SSSDDDSSF...",
  "..SSSSDDDSSSF..",
  "..SSSSDDDSSSF..",
  ".AAAAAAAAAAAAA.",
  "AAADAAAADAAAADA",
  "DADDDADDDDADDDD",
];

export const wickedLighthouse: Sprite = [
  ".......O.......",
  "......OOO......",
  ".....OOOOO.....",
  "....OOOOOOO....",
  "....O.LLL.O....",
  "....O.LLL.O....",
  "....O.LLL.O....",
  "...OOOOOOOOO...",
  "....R.R.R.R....",
  "....SSSSSSS....",
  "....NSSSSSN....",
  "....NNSSSNN....",
  "....SONSNOS....",
  "....SOOSOOS....",
  "....SSSSSSS....",
  "....SSSSSSF....",
  "...SNSSSSSNF...",
  "...SNNNNNNNF...",
  "...SSNONONSF...",
  "...SSSNNNSSF...",
  "...OOOOOOOOR...",
  "...OOOOOOOOR...",
  "...SSSDDDSSF...",
  "..SSSSDDDSSSF..",
  "..SSSSDDDSSSF..",
  ".AAAAAAAAAAAAA.",
  "AAADAAAADAAAADA",
  "DADDDADDDDADDDD",
];

export const hut: Sprite = [
  "..........FF...",
  "....SSSSSSSS...",
  "...SSSSSSSSSS..",
  "..SSSSSSSSSSSS.",
  ".SSSSSSSSSSSSSS",
  "..FFFFFFFFFFFF.",
  "..FLLLFFFFDDDF.",
  "..FLLLFFFFDDDF.",
  "..FLLLFFFFDDDF.",
  "..FFFFFFFFDDDF.",
];

export const crate: Sprite = ["GGGGGGG", "GSGGGSG", "GGNNNGG", "GGNNNGG", "GSGGGSG", "GGGGGGG"];

export const letter: Sprite = ["SSSSSSS", "SFSSSFS", "SSFSFSS", "SSSFSSS", "SSSSSSS"];

export const lock: Sprite = [
  "..GGGG..",
  ".GG..GG.",
  ".G....G.",
  "GGGGGGGG",
  "GGGNNGGG",
  "GGGNNGGG",
  "GGGGGGGG",
];

export const chest: Sprite = [
  "....SSSSSSSSSSSSSSSSSS....",
  "..SSSFFFFFFFFFFFFFFFFSSS..",
  ".SSFFFFFFFFFFFFFFFFFFFFSS.",
  ".SFFFFFFFFFFFFFFFFFFFFFFS.",
  "SSFFFFFFFFFFFFFFFFFFFFFFSS",
  "SFFFFFFFFGGGGGGGGFFFFFFFFS",
  "SSSSSSSSGGGGGGGGGGSSSSSSSS",
  "SFFFFFFFGGGNNNNGGGFFFFFFFS",
  "SFFFFFFFGGGNNNNGGGFFFFFFFS",
  "SFFFFFFFGGGGNNGGGGFFFFFFFS",
  "SFFFFFFFGGGGNNGGGGFFFFFFFS",
  "SFFFFFFFGGGGGGGGGGFFFFFFFS",
  "SFFFFFFFFGGGGGGGGFFFFFFFFS",
  "SFFFFFFFFFFFFFFFFFFFFFFFFS",
  "SSSSSSSSSSSSSSSSSSSSSSSSSS",
];
