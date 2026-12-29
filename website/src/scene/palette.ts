export const ink = {
  night: "#1b1b19",
  dusk: "#242421",
  stone: "#3a3a35",
  ash: "#6b6a65",
  fog: "#a6a49e",
  sand: "#f7f6f2",
  leaf: "#9ccf6b",
  moss: "#6d9a48",
  kelp: "#46602f",
  deep: "#2c3a22",
  abyss: "#20271b",
  ember: "#e8833a",
  rust: "#a65a26",
  coal: "#573316",
} as const;

export type Ink = keyof typeof ink;
