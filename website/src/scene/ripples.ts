import type { Ink } from "./palette.ts";

export type Shape = {
  readonly width: number;
  readonly height: number;
  readonly sea: number;
};

type Ripple = {
  readonly x: number;
  readonly y: number;
  readonly born: number;
  readonly reach: number;
};

type Dash = (color: Ink, x: number, y: number, w: number) => void;

export type Ripples = {
  readonly trail: (x: number, y: number, tick: number, at: Shape) => void;
  readonly splash: (x: number, y: number, tick: number, at: Shape) => void;
  readonly isMoving: (tick: number) => boolean;
  readonly lift: (x: number, y: number, tick: number, at: Shape) => number;
  readonly draw: (dash: Dash, tick: number, at: Shape) => void;
};

const life = 40;
const flatness = 0.32;
const spacing = 20;
const most = 16;

const inks: readonly Ink[] = ["leaf", "moss", "moss", "kelp", "deep"];

const nearness = (y: number, at: Shape): number =>
  0.55 + (0.9 * (y - at.sea)) / Math.max(1, at.height - at.sea);

const isWater = (y: number, at: Shape): boolean => y > at.sea + 1 && y < at.height;

const ageOf = (ripple: Ripple, tick: number): number => (tick - ripple.born) / life;

const radiusOf = (ripple: Ripple, age: number, at: Shape): number =>
  3 + ripple.reach * nearness(ripple.y, at) * (1 - (1 - age) ** 2);

export const ripples = (): Ripples => {
  let alive: readonly Ripple[] = [];
  let last = { x: 0, y: 0 };

  const add = (fresh: readonly Ripple[], tick: number): void => {
    alive = [...alive.filter((ripple) => ageOf(ripple, tick) < 1), ...fresh].slice(-most);
  };

  const outline = (ripple: Ripple, age: number, dash: Dash, at: Shape): void => {
    const wide = radiusOf(ripple, age, at);
    const high = Math.max(1.5, wide * flatness);
    const color = inks[Math.floor(age * inks.length)] ?? "deep";
    const half = (row: number): number =>
      Math.abs(row) > high ? 0 : wide * Math.sqrt(1 - (row / high) ** 2);
    for (let row = -Math.floor(high); row <= high; row += 1) {
      const y = Math.round(ripple.y + row);
      const outer = half(row);
      const inner = half(Math.abs(row) + 1);
      const length = Math.max(1, Math.round(outer - inner));
      const isWorn = age > 0.6 && (row + Math.round(ripple.x)) % 2 === 0;
      if (isWater(y, at) && !isWorn) {
        dash(color, ripple.x - outer, y, length);
        dash(color, ripple.x + outer - length, y, length);
      }
    }
  };

  return {
    trail: (x, y, tick, at) => {
      if (
        isWater(y, at) &&
        Math.hypot(x - last.x, (y - last.y) / flatness) >= spacing * nearness(y, at)
      ) {
        last = { x, y };
        add([{ x, y, born: tick, reach: 17 }], tick);
      }
    },
    splash: (x, y, tick, at) => {
      if (isWater(y, at)) {
        last = { x, y };
        add(
          [0, 7, 14].map((later) => ({ x, y, born: tick + later, reach: 30 - later })),
          tick,
        );
      }
    },
    isMoving: (tick) => alive.some((ripple) => ageOf(ripple, tick) < 1),
    lift: (x, y, tick, at) =>
      alive.some((ripple) => {
        const age = ageOf(ripple, tick);
        const away = Math.hypot(x - ripple.x, (y - ripple.y) / flatness);
        return age >= 0 && age < 0.7 && Math.abs(away - radiusOf(ripple, age, at)) < 4;
      })
        ? 1
        : 0,
    draw: (dash, tick, at) => {
      for (const ripple of alive) {
        const age = ageOf(ripple, tick);
        if (age >= 0 && age < 1) {
          outline(ripple, age, dash, at);
        }
      }
    },
  };
};
