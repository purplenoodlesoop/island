import { globalStyle, style } from "@vanilla-extract/css";
import { font, heading } from "../app/theme.css.ts";
import { ink } from "./palette.ts";

const narrow = "(max-width: 43.75rem)";
const low = "(max-height: 40rem)";

export const scene = style({
  position: "relative",
  height: "100svh",
  minHeight: "39rem",
  overflow: "hidden",
  background: `linear-gradient(${ink.night} 65%, ${ink.abyss} 65%)`,
});

export const canvas = style({
  position: "absolute",
  inset: 0,
  width: "100%",
  height: "100%",
  imageRendering: "pixelated",
});

export const sea = style({
  position: "absolute",
  left: 0,
  width: "100%",
  imageRendering: "pixelated",
});

export const words = style({
  position: "absolute",
  top: "clamp(5.5rem, 15svh, 10rem)",
  left: "clamp(1.25rem, 4vw, 3.5rem)",
  right: "1.25rem",
  maxWidth: "41rem",
  "@media": { [narrow]: { top: "5rem" }, [low]: { top: "5rem" } },
});

export const title = style({
  marginBottom: "1.1rem",
  fontSize: "clamp(2.05rem, 4.9vw, 4.1rem)",
  lineHeight: 1.04,
});

export const lead = style({
  maxWidth: "30rem",
  color: "#cfcdc6",
  fontSize: "clamp(1rem, 1.35vw, 1.15rem)",
});

export const deck = style({
  position: "absolute",
  left: "clamp(1.25rem, 4vw, 3.5rem)",
  right: "1.25rem",
  bottom: "clamp(1.25rem, 4svh, 2.5rem)",
  display: "flex",
  flexWrap: "wrap",
  alignItems: "center",
  gap: "0.9rem 1.5rem",
  "@media": { [narrow]: { bottom: "1rem" } },
});

export const buttons = style({
  display: "flex",
  flexWrap: "wrap",
  gap: "0.75rem",
  "@media": { [narrow]: { gap: "0.65rem" } },
});

const button = style({
  padding: "0.85rem 1.2rem",
  border: "2px solid",
  borderRadius: 0,
  ...heading,
  fontSize: "1rem",
  cursor: "pointer",
  "@media": { [narrow]: { padding: "0.65rem 0.85rem", fontSize: "0.92rem" } },
});

export const evil = style([
  button,
  {
    borderColor: ink.sand,
    background: ink.sand,
    color: ink.night,
    selectors: {
      '&:hover, &[aria-pressed="true"]': { borderColor: ink.ember, background: ink.ember },
      '&[aria-pressed="true"]:hover': { borderColor: ink.leaf, background: ink.leaf },
    },
  },
]);

export const dark = style([
  button,
  {
    borderColor: ink.fog,
    background: ink.night,
    color: ink.sand,
    selectors: {
      "&:hover": { borderColor: ink.sand },
      '&[aria-pressed="true"]': {
        borderColor: ink.leaf,
        background: ink.leaf,
        color: ink.night,
      },
    },
  },
]);

export const log = style({
  display: "grid",
  alignContent: "center",
  minHeight: "3.9rem",
  maxWidth: "36rem",
  margin: 0,
  padding: "0.35rem 0.8rem",
  background: ink.night,
  color: ink.fog,
  fontFamily: font.code,
  fontSize: "0.9rem",
  lineHeight: 1.55,
  "@media": { [narrow]: { minHeight: "5rem", width: "100%", fontSize: "0.78rem" } },
});

export const tries = style({ color: ink.ember });
export const fails = style({ color: ink.leaf });

globalStyle(`${scene} button:focus-visible`, {
  outline: `3px solid ${ink.leaf}`,
  outlineOffset: "4px",
});
