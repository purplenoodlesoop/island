import { globalStyle, style } from "@vanilla-extract/css";
import { heading, wide } from "../app/theme.css.ts";
import { ink } from "../scene/palette.ts";

export const docsLayout = style({
  display: "grid",
  gap: "1.5rem 4.5rem",
  maxWidth: "70rem",
  marginInline: "auto",
  padding: "1rem clamp(1.25rem, 4vw, 3.5rem) 6rem",
  "@media": { [wide]: { gridTemplateColumns: "13rem minmax(0, 43rem)", paddingTop: "3rem" } },
});

export const docsNav = style({
  marginTop: "2rem",
  paddingTop: "1.6rem",
  borderTop: `2px solid ${ink.stone}`,
  "@media": {
    [wide]: {
      position: "sticky",
      top: "2rem",
      gridArea: "1 / 1",
      alignSelf: "start",
      marginTop: 0,
      paddingTop: 0,
      borderTop: 0,
    },
  },
});

export const docsSection = style({
  marginBottom: "0.3rem",
  color: ink.leaf,
  ...heading,
  fontSize: "1.02rem",
});

export const docsList = style({
  display: "flex",
  flexWrap: "wrap",
  gap: "0.1rem 1.1rem",
  margin: "0 0 1.1rem",
  padding: 0,
  listStyle: "none",
  "@media": { [wide]: { display: "grid", gap: 0, marginBottom: "1.6rem" } },
});

export const docsLink = style({
  display: "inline-block",
  paddingBlock: "0.25rem",
  color: "#cfcdc6",
  textDecoration: "none",
  selectors: {
    "&:hover": { color: ink.leaf },
    '&[aria-current="page"]': { color: ink.sand, boxShadow: `inset 0 -3px 0 ${ink.leaf}` },
  },
});

export const docsArticle = style({
  minWidth: 0,
  "@media": { [wide]: { gridArea: "1 / 2" } },
});
export const prose = style({ display: "grid", gap: "1.1rem" });

globalStyle(`${prose} > *`, { minWidth: 0 });
globalStyle(`${prose} h1`, { marginBottom: "0.4rem", fontSize: "clamp(1.8rem, 4.6vw, 2.8rem)" });
globalStyle(`${prose} h2`, { marginTop: "1.8rem", color: ink.leaf, fontSize: "1.35rem" });
globalStyle(`${prose} ul, ${prose} ol`, {
  display: "grid",
  gap: "0.5rem",
  margin: 0,
  paddingLeft: "1.25rem",
});
globalStyle(`${prose} li::marker`, { color: ink.leaf });
globalStyle(`${prose} .table`, { overflowX: "auto" });
globalStyle(`${prose} table`, { width: "100%", borderCollapse: "collapse" });
globalStyle(`${prose} th, ${prose} td`, {
  padding: "0.7rem 1.2rem 0.7rem 0",
  borderBottom: `1px solid ${ink.stone}`,
  textAlign: "left",
  verticalAlign: "top",
});
globalStyle(`${prose} th`, { color: ink.fog, fontWeight: 500 });

export const pager = style({
  display: "flex",
  flexWrap: "wrap",
  justifyContent: "space-between",
  gap: "1rem",
  marginTop: "3.5rem",
  paddingTop: "1.4rem",
  borderTop: `2px solid ${ink.stone}`,
});

export const lost = style({
  display: "grid",
  justifyItems: "start",
  gap: "1.4rem",
  maxWidth: "42rem",
  marginInline: "auto",
  padding: "clamp(3rem, 12vh, 8rem) 1.25rem",
});

export const lostTitle = style({ fontSize: "clamp(2rem, 6vw, 3.4rem)" });
