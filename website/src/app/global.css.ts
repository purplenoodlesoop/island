import { globalFontFace, globalStyle } from "@vanilla-extract/css";
import archivo from "../fonts/archivo-expanded-700.woff2";
import { ink } from "../scene/palette.ts";
import { font, heading } from "./theme.css.ts";

globalFontFace("Archivo Expanded", {
  src: `url("${archivo}") format("woff2")`,
  fontWeight: 700,
  fontDisplay: "swap",
});

globalStyle(":root", { colorScheme: "dark" });
globalStyle("*, *::before, *::after", { boxSizing: "border-box" });
globalStyle("html", {
  scrollBehavior: "smooth",
  "@media": { "(prefers-reduced-motion: reduce)": { scrollBehavior: "auto" } },
});

globalStyle("body", {
  margin: 0,
  background: ink.night,
  color: ink.sand,
  fontFamily: font.text,
  fontSize: "1.0625rem",
  lineHeight: 1.6,
  textRendering: "optimizeLegibility",
});

globalStyle("h1, h2, h3", {
  margin: 0,
  ...heading,
  lineHeight: 1.08,
  textWrap: "balance",
});

globalStyle("p", { margin: 0, textWrap: "pretty" });
globalStyle("a", {
  color: "inherit",
  textDecorationColor: ink.leaf,
  textUnderlineOffset: "0.25em",
});
globalStyle("a:hover", { textDecorationThickness: "0.16em" });
globalStyle(":focus-visible", { outline: `3px solid ${ink.leaf}`, outlineOffset: "3px" });
globalStyle("::selection", { background: ink.leaf, color: ink.night });

globalStyle("code", { fontFamily: font.code });

globalStyle(".code-box", {
  margin: 0,
  padding: "1rem 1.15rem",
  overflowX: "auto",
  background: "#141413",
  color: "#dcdad3",
  borderLeft: `0.35rem solid ${ink.kelp}`,
  fontSize: "0.84rem",
  lineHeight: 1.7,
  tabSize: 2,
});

globalStyle(".code-chip", {
  padding: "0.12em 0.4em",
  background: "#141413",
  color: "#dcdad3",
  fontSize: "0.86em",
  overflowWrap: "anywhere",
  boxDecorationBreak: "clone",
  WebkitBoxDecorationBreak: "clone",
});
