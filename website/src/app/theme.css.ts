export const font = {
  heading: '"Archivo Expanded", "Archivo", "Helvetica Neue", Arial, sans-serif',
  text: '"Inter Variable", system-ui, sans-serif',
  code: 'ui-monospace, "SF Mono", Menlo, Consolas, monospace',
} as const;

export const heading = {
  fontFamily: font.heading,
  fontWeight: 700,
  letterSpacing: "-0.02em",
} as const;

export const wide = "(min-width: 58rem)";
export const small = "(max-width: 43.75rem)";
