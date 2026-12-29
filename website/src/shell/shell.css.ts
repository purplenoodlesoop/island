import { style } from "@vanilla-extract/css";
import { heading, small } from "../app/theme.css.ts";
import { ink } from "../scene/palette.ts";

export const skip = style({
  position: "absolute",
  zIndex: 3,
  left: "1rem",
  top: "-4rem",
  padding: "0.5rem 0.9rem",
  background: ink.leaf,
  color: ink.night,
  selectors: { "&:focus": { top: "1rem" } },
});

export const header = style({
  display: "flex",
  flexWrap: "wrap",
  alignItems: "center",
  justifyContent: "space-between",
  gap: "0.5rem 1.5rem",
  padding: "1.4rem clamp(1.25rem, 4vw, 3.5rem)",
});

export const over = style([header, { position: "absolute", zIndex: 2, left: 0, right: 0 }]);

export const home = style({
  display: "inline-flex",
  alignItems: "center",
  gap: "0.7rem",
  ...heading,
  fontSize: "1.25rem",
  lineHeight: 1,
  textDecoration: "none",
});

export const nav = style({
  display: "flex",
  gap: "1.6rem",
  "@media": { [small]: { gap: "1rem", fontSize: "0.95rem" } },
});

export const link = style({
  paddingBlock: "0.3rem",
  color: "#cfcdc6",
  textDecoration: "none",
  selectors: {
    "&:hover": { color: ink.leaf },
    '&[aria-current="page"]': { color: ink.sand, boxShadow: `inset 0 -3px 0 ${ink.leaf}` },
  },
});
