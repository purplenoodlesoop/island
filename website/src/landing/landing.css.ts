import { globalStyle, style, styleVariants } from "@vanilla-extract/css";
import { heading, small, wide } from "../app/theme.css.ts";
import { ink } from "../scene/palette.ts";

const spray = [
  [0, 0],
  [4, 0],
  [2, 1],
  [6, 1],
  [0, 2],
  [3, 2],
  [5, 2],
  [1, 3],
  [2, 3],
  [4, 3],
  [6, 3],
  [7, 3],
] as const;

const surf = (upper: string, lower: string): string => {
  const drops = spray
    .map(([x, y]) => `<rect x="${x}" y="${y}" width="1" height="1" fill="${lower}"/>`)
    .join("");
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 4" width="56" height="28" shape-rendering="crispEdges"><rect width="8" height="4" fill="${upper}"/>${drops}</svg>`;
  return `url("data:image/svg+xml,${encodeURIComponent(svg)}")`;
};

const edged = { backgroundRepeat: "repeat-x", backgroundPosition: "top left" } as const;

export const band = styleVariants({
  water: { backgroundColor: ink.abyss },
  bed: { ...edged, backgroundColor: ink.night, backgroundImage: surf(ink.abyss, ink.night) },
  beach: {
    ...edged,
    backgroundColor: ink.sand,
    backgroundImage: surf(ink.night, ink.sand),
    color: ink.night,
  },
});

export const inner = style({
  maxWidth: "72rem",
  marginInline: "auto",
  padding: "clamp(4rem, 9vw, 7rem) clamp(1.25rem, 4vw, 3.5rem)",
});

globalStyle(`${band.water} + ${band.water} > ${inner}`, { paddingTop: 0 });

export const title = style({
  maxWidth: "46rem",
  marginBottom: "1.6rem",
  fontSize: "clamp(1.75rem, 3.9vw, 2.9rem)",
});

export const intro = style({ maxWidth: "38rem", marginBottom: "2.4rem", fontSize: "1.15rem" });

export const cast = style({
  display: "grid",
  gap: "3rem",
  marginTop: "3rem",
  "@media": { [wide]: { gridTemplateColumns: "repeat(3, 1fr)" } },
});

export const member = style({ display: "grid", justifyItems: "start", alignContent: "start" });

export const figure = style({
  display: "flex",
  alignItems: "end",
  minHeight: "5.5rem",
  marginBottom: "1.4rem",
});

export const name = style({
  color: ink.leaf,
  ...heading,
  fontSize: "1.25rem",
  lineHeight: 1.1,
  selectors: { [`${band.beach} &`]: { color: ink.night } },
});

export const also = style({ marginBottom: "0.7rem", color: ink.fog, fontSize: "0.95rem" });
export const body = style({ color: "#cfcdc6" });
globalStyle(`${name} + ${body}`, { marginTop: "0.4rem" });

export const tricks = style({ margin: 0 });

export const trick = style({
  display: "grid",
  gap: "0.35rem 3rem",
  padding: "1.25rem 0",
  borderTop: `2px solid ${ink.deep}`,
  "@media": { [wide]: { gridTemplateColumns: "2fr 3fr" } },
});

export const tries = style({
  color: ink.ember,
  ...heading,
  fontSize: "1.05rem",
  lineHeight: 1.25,
});

export const fails = style({ margin: 0, color: "#dcdad3" });

export const honest = style({
  display: "grid",
  gap: "1rem",
  marginTop: "2.5rem",
  padding: "clamp(1.4rem, 3vw, 2.2rem)",
  background: ink.night,
});

export const honestTitle = style({ fontSize: "1.25rem" });

export const honestList = style({
  display: "grid",
  gap: "0.5rem",
  margin: 0,
  paddingLeft: "1.2rem",
  color: "#cfcdc6",
  listStyle: "square",
});

globalStyle(`${honestList} li::marker`, { color: ink.ember });

export const routes = style({
  display: "grid",
  gap: "3rem 2.5rem",
  marginTop: "3rem",
  "@media": { [wide]: { gridTemplateColumns: "repeat(3, 1fr)", alignItems: "start" } },
});

export const route = style({ display: "grid", gap: "1.3rem", margin: 0 });
export const chart = style({ width: "100%", maxWidth: "20rem", height: "auto" });
export const after = style({ marginTop: "3rem", maxWidth: "44rem", color: "#cfcdc6" });

export const sealed = style({
  display: "grid",
  gap: "3rem",
  alignItems: "end",
  "@media": { [wide]: { gridTemplateColumns: "3fr 2fr" } },
});

export const locks = style({
  display: "grid",
  gap: "2rem 2.5rem",
  margin: "2.4rem 0 0",
  "@media": { "(min-width: 40rem)": { gridTemplateColumns: "1fr 1fr" } },
});

export const lockText = style({ margin: "0.4rem 0 0", color: "#cfcdc6" });

export const chest = style({
  width: "100%",
  maxWidth: "23rem",
  height: "auto",
  justifySelf: "center",
  "@media": { [small]: { maxWidth: "15rem" } },
});

export const setup = style({
  display: "grid",
  gap: "2rem",
  "@media": { [wide]: { gridTemplateColumns: "1fr 1fr" } },
});

globalStyle(`${setup} > div`, {
  display: "grid",
  alignContent: "start",
  gap: "0.8rem",
  minWidth: 0,
});

export const next = style({
  display: "flex",
  flexWrap: "wrap",
  alignItems: "center",
  gap: "1rem 1.6rem",
  marginTop: "2.4rem",
});

globalStyle(`${next} > span`, { flex: "1 1 18rem" });

export const go = style({
  padding: "0.85rem 1.4rem",
  background: ink.night,
  color: ink.sand,
  ...heading,
  fontSize: "1.05rem",
  lineHeight: 1.1,
  textDecoration: "none",
  selectors: {
    "&:hover": { background: "#2c5a1e" },
  },
});

export const young = style({ maxWidth: "44rem", marginTop: "2.2rem", color: "#4a4944" });

export const footer = style({
  display: "flex",
  flexWrap: "wrap",
  alignItems: "center",
  justifyContent: "space-between",
  gap: "1.5rem",
  padding: "2.4rem clamp(1.25rem, 4vw, 3.5rem)",
});

export const footerLinks = style({
  display: "flex",
  flexWrap: "wrap",
  gap: "0.6rem 1.6rem",
  color: "#cfcdc6",
});
