import { ink, type Ink } from "./palette.ts";
import { ripples } from "./ripples.ts";
import {
  crate,
  hut,
  inks,
  laptop,
  letter,
  lighthouse,
  lock,
  mark,
  phone,
  raft,
  server,
  wickedLighthouse,
  type Sprite,
} from "./sprites.ts";
import type { Mood, Trick } from "./story.ts";

export type Frame = {
  readonly mood: Mood;
  readonly trick: Trick | undefined;
  readonly progress: number;
};

type Boat = {
  readonly sprite: Sprite;
  readonly lane: number;
  readonly speed: number;
  readonly station: number;
  readonly still: number;
  x: number;
  heading: -1 | 1;
  rest: number;
};

type Layout = {
  readonly width: number;
  readonly height: number;
  readonly sea: number;
  readonly tower: number;
  readonly home: number;
  readonly shore: number;
  readonly narrow: boolean;
};

export type Touch = "trail" | "splash";

export type Painter = {
  readonly resize: (mood: Mood) => void;
  readonly draw: (frame: Frame, tick: number, steps: number) => void;
  readonly touch: (kind: Touch, across: number, down: number, tick: number) => void;
  readonly isRippling: (tick: number) => boolean;
};

const widthOf = (sprite: Sprite): number => sprite[0]?.length ?? 0;

const clamp = (value: number, low: number, high: number): number =>
  Math.min(high, Math.max(low, value));

const boats = (): readonly Boat[] => [
  { sprite: server, lane: 5, speed: 0.16, station: 0.3, still: 0.86, x: 0.3, heading: 1, rest: 0 },
  { sprite: laptop, lane: 14, speed: 0.24, station: 0.6, still: 0.5, x: 0.62, heading: 1, rest: 0 },
  { sprite: phone, lane: 24, speed: 0.33, station: 0.14, still: 0.12, x: 0.1, heading: 1, rest: 0 },
];

const layoutOf = (width: number, height: number): Layout => {
  const narrow = width < 130;
  const half = clamp(Math.round(width * 0.15), 24, 42);
  return {
    width,
    height,
    sea: Math.round(height * (narrow ? 0.6 : 0.66)),
    tower: Math.round(width * (narrow ? 0.1 : 0.45)),
    home: Math.round(width * (narrow ? 0.7 : 0.78)),
    shore: half,
    narrow,
  };
};

export const painter = (back: HTMLCanvasElement, front: HTMLCanvasElement): Painter | undefined => {
  const behind = back.getContext("2d");
  const ahead = front.getContext("2d");
  if (behind === null || ahead === null) {
    return undefined;
  }
  let context = behind;
  let shown = "";
  let at = layoutOf(1, 1);
  const fleet = boats();
  const rings = ripples();
  let placed = false;

  const dot = (color: Ink, x: number, y: number, w = 1, h = 1): void => {
    context.fillStyle = ink[color];
    context.fillRect(Math.round(x), Math.round(y), w, h);
  };

  const stamp = (
    sprite: Sprite,
    x: number,
    y: number,
    options: { readonly flip?: boolean; readonly lamp?: Ink; readonly all?: Ink } = {},
  ): void => {
    const width = widthOf(sprite);
    for (const [j, row] of sprite.entries()) {
      for (let i = 0; i < width; i += 1) {
        const key = row[options.flip === true ? width - 1 - i : i] ?? ".";
        if (key !== ".") {
          const color = key === "L" ? (options.lamp ?? "stone") : (inks[key] ?? "sand");
          dot(options.all ?? color, x + i, y + j);
        }
      }
    }
  };

  const sky = (tick: number): void => {
    context.fillStyle = ink.night;
    context.fillRect(0, 0, at.width, at.height);
    const stars = Math.round(at.width / 3.6);
    for (let i = 0; i < stars; i += 1) {
      const x = (i * 73 + 11) % at.width;
      const y = (i * 37 + ((i * i) % 19)) % Math.round(at.sea * 0.8);
      const blinks = (i * 7 + Math.floor(tick / 14)) % 23 === 0;
      if (!blinks) {
        dot(i % 6 === 0 ? "ash" : "stone", x, y);
      }
      if (i % 17 === 0 && !blinks) {
        dot("stone", x - 1, y);
        dot("stone", x + 1, y);
        dot("stone", x, y - 1);
        dot("stone", x, y + 1);
      }
    }
  };

  const beam = (angle: number, spread: number, length: number, color: Ink): void => {
    const x0 = at.tower + 7;
    const y0 = at.sea - 21;
    const [dx, dy] = [Math.cos(angle), Math.sin(angle)];
    context.fillStyle = ink[color];
    const left = Math.floor(Math.max(0, dx > 0 ? x0 : x0 - length));
    const right = Math.ceil(Math.min(at.width, dx > 0 ? x0 + length : x0));
    for (let y = 0; y < at.sea; y += 1) {
      for (let x = left; x < right; x += 1) {
        const along = (x - x0) * dx + (y - y0) * dy;
        const across = Math.abs((y - y0) * dx - (x - x0) * dy);
        const inside = along > 5 && along < length && across < 1.5 + along * spread;
        const solid = along < length * 0.45 || (x + y * 3) % 4 === 0;
        if (inside && (x + y) % 2 === 0 && solid) {
          context.fillRect(x, y, 1, 1);
        }
      }
    }
  };

  const water = (tick: number): void => {
    dot("abyss", 0, at.sea, at.width, at.height - at.sea);
    for (let x = 0; x < at.width; x += 1) {
      if ((x + Math.floor(tick / 9)) % 7 < 4) {
        dot("kelp", x, at.sea);
      }
    }
    const rows = Math.ceil((at.height - at.sea) / 4);
    for (let row = 1; row < rows; row += 1) {
      const gap = 9 + row * 2;
      const drift = (tick / (9 + row * 1.4) + row * 5.3) % gap;
      const color: Ink = row < 3 ? "moss" : row < 8 ? "kelp" : "deep";
      for (let x = -gap; x < at.width + gap; x += gap) {
        const jitter = ((x * 7 + row * 13) % 5) - 2;
        dot(color, x + drift + jitter, at.sea + row * 4 - 1, 3 + (row % 3));
      }
    }
  };

  const palm = (x: number, y: number, tick: number, lit: boolean): void => {
    const sway = Math.sin(tick / 26);
    const top = 25;
    for (let i = 0; i <= top; i += 1) {
      const lean = Math.round(((i * i) / 90) * -1 + (i / top) * sway);
      dot(i % 4 === 3 ? "fog" : "sand", x + lean, y - i, 2);
    }
    const crown = { x: x + Math.round(-(top * top) / 90 + sway), y: y - top };
    const fronds = [
      [-17, 8],
      [-14, -2],
      [-6, -8],
      [6, -9],
      [14, -4],
      [18, 7],
    ] as const;
    for (const [index, [reach, rise]] of fronds.entries()) {
      const steps = 17;
      for (let i = 0; i <= steps; i += 1) {
        const t = i / steps;
        const px = crown.x + reach * t + sway * t * 2;
        const py = crown.y + (rise - 7) * t + 9 * t * t;
        const color: Ink = lit ? (index % 2 === 0 ? "leaf" : "moss") : "kelp";
        dot(color, px, py, 2);
        if (i > 2 && i % 2 === 0) {
          dot(lit && index % 2 === 0 ? "moss" : "kelp", px, py + 1, 1, i < 12 ? 3 : 2);
        }
      }
    }
    dot(lit ? "ember" : "coal", crown.x, crown.y + 2, 2, 2);
    dot(lit ? "ember" : "coal", crown.x + 3, crown.y + 3, 2, 2);
  };

  const land = (tick: number, dark: boolean): void => {
    const half = at.shore;
    for (let row = 0; row < 7; row += 1) {
      const reach = Math.round(half * Math.sqrt((row + 1) / 7));
      const y = at.sea - 6 + row;
      dot(dark ? "fog" : "sand", at.home - reach, y, reach * 2);
      for (let x = -reach; x < reach; x += 1) {
        if (row > 2 && (x * 3 + row * 5) % 11 === 0) {
          dot(dark ? "ash" : "fog", at.home + x, y);
        }
      }
    }
    for (const [index, place] of [-0.7, -0.45, 0.62, 0.8].entries()) {
      const x = at.home + Math.round(half * place);
      const y = at.sea - 5 + (index % 2);
      dot(dark ? "kelp" : "moss", x, y - 2, 1, 3);
      dot(dark ? "kelp" : "leaf", x + 1, y - 3, 1, 4);
      dot(dark ? "kelp" : "moss", x + 2, y - 1, 1, 2);
    }
    palm(at.home - Math.round(half * 0.18), at.sea - 7, tick, !dark);
    const door = { x: at.home + Math.round(half * 0.1), y: at.sea - 16 };
    stamp(hut, door.x, door.y, { lamp: dark ? "stone" : "ember" });
    if (!dark) {
      for (let i = 0; i < 4; i += 1) {
        const age = (tick / 3 + i * 9) % 36;
        dot(age < 18 ? "ash" : "stone", door.x + 11 + Math.sin(age / 5) * 2, door.y - 2 - age / 2);
      }
    }
  };

  const tower = (mood: Mood, trick: Trick | undefined): void => {
    const lit = trick !== "cut";
    const lamp: Ink = lit ? (mood.evil ? "ember" : "leaf") : "stone";
    const y = at.sea - 26;
    stamp(mood.evil ? wickedLighthouse : lighthouse, at.tower, y, { lamp });
    if (trick === "pose") {
      stamp(mark.slice(0, 5), at.tower + 1, y - 5, { all: "ember" });
    }
  };

  const shore = (mood: Mood, trick: Trick | undefined, tick: number): void => {
    dot(mood.dark ? "fog" : "sand", at.home - at.shore, at.sea, at.shore * 2);
    dot("ash", at.home - at.shore + 1, at.sea + 1, at.shore * 2 - 2);
    stamp(lighthouse.slice(-2), at.tower, at.sea);
    if (!mood.dark) {
      const window = at.home + Math.round(at.shore * 0.1) + 3;
      for (let i = 0; i < 6; i += 1) {
        const shift = Math.round(Math.sin(tick / 11 + i) * 1.4);
        dot(i < 3 ? "ember" : "rust", window + shift, at.sea + 4 + i * 3, 3 - (i % 2));
      }
    }
    if (trick !== "cut") {
      for (let i = 0; i < 5; i += 1) {
        const shift = Math.round(Math.sin(tick / 10 + i * 1.3) * 1.2);
        dot(mood.evil ? "rust" : "kelp", at.tower + 6 + shift, at.sea + 5 + i * 3, 3);
      }
    }
  };

  const laneOf = (boat: Boat): number => Math.round(boat.lane * (at.narrow ? 0.75 : 1));

  const dock = (): number => at.home - at.shore - 4;

  const stationOf = (boat: Boat): number =>
    clamp(at.width * boat.station - widthOf(boat.sprite) / 2, 1, at.width - widthOf(boat.sprite));

  const place = (dark: boolean): void => {
    for (const boat of fleet) {
      boat.x = dark ? stationOf(boat) : Math.round(at.width * boat.x);
    }
    placed = true;
  };

  const sail = (boat: Boat, dark: boolean, steps: number): void => {
    if (dark) {
      const gap = stationOf(boat) - boat.x;
      if (Math.abs(gap) > 1) {
        boat.heading = gap > 0 ? 1 : -1;
        boat.x += Math.sign(gap) * Math.min(Math.abs(gap), boat.speed * 3 * steps);
      }
      return;
    }
    if (boat.rest > 0) {
      boat.rest -= steps;
      return;
    }
    boat.x += boat.heading * boat.speed * steps;
    const end = dock() - widthOf(boat.sprite) + laneOf(boat) / 2;
    if (boat.heading === 1 && boat.x >= end) {
      boat.heading = -1;
      boat.rest = 90;
    } else if (boat.heading === -1 && boat.x < -widthOf(boat.sprite) - 6) {
      boat.heading = 1;
      boat.rest = 30;
    }
  };

  const deckOf = (boat: Boat): { readonly x: number; readonly y: number } => ({
    x: boat.x + widthOf(boat.sprite) / 2,
    y: at.sea + laneOf(boat) - boat.sprite.length,
  });

  const float = (boat: Boat, index: number, tick: number): void => {
    const y =
      at.sea +
      laneOf(boat) -
      boat.sprite.length +
      Math.round(Math.sin(tick / 13 + index * 2) * 0.7) -
      rings.lift(boat.x + widthOf(boat.sprite) / 2, at.sea + laneOf(boat), tick, at);
    stamp(boat.sprite, boat.x, y, { flip: boat.heading === -1 });
    const width = widthOf(boat.sprite);
    const wake = boat.heading === 1 ? boat.x - 3 : boat.x + width - 1;
    dot("leaf", boat.x + 2, y + boat.sprite.length, width - 4);
    if (boat.rest === 0) {
      dot("moss", wake, y + boat.sprite.length, 4);
    }
  };

  const hop = (
    from: { readonly x: number; readonly y: number },
    to: { readonly x: number; readonly y: number },
    t: number,
    sprite: Sprite,
    all?: Ink,
  ): void => {
    const x = from.x + (to.x - from.x) * t;
    const y = from.y + (to.y - from.y) * t - Math.sin(Math.PI * t) * 13;
    stamp(sprite, x - widthOf(sprite) / 2, y - sprite.length, all === undefined ? {} : { all });
  };

  const crates = (tick: number, trick: Trick | undefined, progress: number): void => {
    const gallery = { x: at.tower + 7, y: at.sea - 20 };
    const [one, two] = [fleet[2], fleet[1]];
    if (one === undefined || two === undefined) {
      return;
    }
    if (trick === "shake") {
      const jolt = Math.round(Math.sin(tick * 1.9) * 2);
      stamp(crate, at.tower + 4 + jolt, at.sea - 33);
      stamp(lock, at.tower + 14, at.sea - 36);
      return;
    }
    if (trick === "drop") {
      if (progress < 0.55) {
        const fall = (progress / 0.55) ** 2 * 40;
        stamp(crate, at.tower + 15, at.sea - 28 + fall);
      } else {
        const ring = Math.round((progress - 0.55) * 22);
        dot("leaf", at.tower + 18 - ring, at.sea + 13, 3);
        dot("leaf", at.tower + 18 + ring, at.sea + 13, 3);
        dot("moss", at.tower + 18 - ring / 2, at.sea + 15, ring);
      }
      return;
    }
    const round = 150;
    const turn = Math.floor(tick / round) % 2 === 0;
    const [sender, taker] = turn ? [one, two] : [two, one];
    const t = (tick % round) / round;
    if (t < 0.42) {
      hop(deckOf(sender), gallery, t / 0.42, crate);
    } else if (t < 0.54) {
      hop(gallery, gallery, 0, crate);
    } else if (t < 0.96) {
      hop(gallery, deckOf(taker), (t - 0.54) / 0.42, crate);
    }
  };

  const nearest = (): Boat | undefined =>
    [...fleet].toSorted((a, b) => Math.abs(a.x - at.tower) - Math.abs(b.x - at.tower))[0];

  const mischief = (trick: Trick | undefined, progress: number, tick: number): void => {
    if (trick === "join") {
      const from = at.tower + 16;
      const to = dock() - 16;
      const way = progress < 0.6 ? progress / 0.6 : 1 - (progress - 0.6) / 0.4;
      const x = from + (to - from) * clamp(way, 0, 1);
      stamp(raft, x, at.sea - 1, { flip: progress >= 0.6 });
      const barrier = progress > 0.45;
      for (let i = 0; i < 4; i += 1) {
        dot(
          barrier && Math.floor(tick / 5) % 2 === 0 ? "leaf" : "moss",
          dock() - 1,
          at.sea + i * 3,
          2,
          2,
        );
      }
      if (barrier) {
        stamp(lock, dock() - 4, at.sea - 14);
      }
    } else if (trick === "read") {
      const boat = nearest();
      if (boat !== undefined) {
        const deck = deckOf(boat);
        stamp(letter, deck.x - 3, deck.y - 9);
        stamp(lock, deck.x + 6, deck.y - 11);
      }
    } else if (trick === "point") {
      const x = at.narrow ? at.tower + 21 : at.tower - 46;
      const rise = Math.round(clamp(progress * 5, 0, 1) * 13);
      stamp(mark.slice(0, 11).slice(0, rise), x, at.sea - rise, { all: "ember" });
      const step = Math.floor(tick / 6) % 3;
      const way = at.narrow ? 1 : -1;
      for (let i = 0; i < 3; i += 1) {
        const ax = at.narrow ? at.tower + 16 : at.tower - 6;
        dot(i === step ? "ember" : "coal", ax + way * i * 4, at.sea - 15, 2, 2);
      }
    } else if (trick === "hold") {
      const shiver = Math.round(Math.sin(tick / 2));
      stamp(letter, at.tower + 4 + shiver, at.sea - 33, { all: "ember" });
      const boat = nearest();
      if (boat !== undefined) {
        hop(deckOf(boat), { x: at.home + 6, y: at.sea - 14 }, clamp(progress * 1.4, 0, 1), letter);
      }
    }
  };

  const light = (frame: Frame, tick: number): void => {
    const { mood, trick, progress } = frame;
    if (trick === "cut") {
      return;
    }
    const reach = Math.hypot(at.width, at.height);
    if (!mood.evil) {
      const span = at.home - at.tower - at.shore * 0.4;
      beam(0.02 + Math.sin(tick / 50) * 0.02, 0.09, mood.dark ? 34 : span, "deep");
      return;
    }
    if (trick === "read") {
      const boat = nearest();
      const target = boat === undefined ? 1 : boat.x + 7 - at.tower - 7;
      beam(Math.atan2(24, target === 0 ? 1 : target), 0.12, 90, "coal");
      return;
    }
    if (trick === "point") {
      beam(at.narrow ? 0.05 : Math.PI - 0.12, 0.1, reach * 0.4, "coal");
      return;
    }
    const swing = Math.sin(progress * Math.PI * 4);
    beam(at.narrow ? -0.24 + swing * 0.24 : -0.75 + swing * 0.55, 0.13, reach, "coal");
  };

  const frontTop = (mood: Mood): number => at.sea - (mood.evil || mood.dark ? 44 : 10);

  const backKey = (frame: Frame, tick: number): string => {
    const { mood, trick } = frame;
    const target = trick === "read" ? Math.round((nearest()?.x ?? 0) / 4) : 0;
    const slow = Math.floor(tick / 10);
    const quick = mood.evil && trick !== "cut" && trick !== "read" ? Math.floor(tick / 4) : 0;
    return [mood.evil, mood.dark, trick, target, slow, quick].join(" ");
  };

  const drawBack = (frame: Frame, tick: number): void => {
    const key = backKey(frame, tick);
    if (key === shown) {
      return;
    }
    shown = key;
    context = behind;
    sky(tick);
    light(frame, tick);
    dot("abyss", 0, at.sea, at.width, at.height - at.sea);
    land(tick, frame.mood.dark);
    tower(frame.mood, frame.trick);
  };

  const drawFront = (frame: Frame, tick: number, steps: number): void => {
    const { mood, trick, progress } = frame;
    const top = frontTop(mood);
    context = ahead;
    context.setTransform(1, 0, 0, 1, 0, -top);
    context.clearRect(0, top, at.width, at.height - top);
    water(tick);
    if (steps > 0) {
      rings.draw(dot, tick, at);
    }
    shore(mood, trick, tick);
    for (const [index, boat] of fleet.entries()) {
      float(boat, index, tick);
    }
    if (mood.dark) {
      crates(tick, trick, progress);
    }
    mischief(trick, progress, tick);
  };

  return {
    resize: (mood) => {
      const cell = back.clientWidth < 700 ? 4 : back.clientWidth < 1700 ? 5 : 7;
      back.width = Math.max(1, Math.ceil(back.clientWidth / cell));
      back.height = Math.max(1, Math.ceil(back.clientHeight / cell));
      at = layoutOf(back.width, back.height);
      const top = frontTop(mood);
      front.width = at.width;
      front.height = Math.max(1, at.height - top);
      front.style.top = `${(top / at.height) * 100}%`;
      front.style.height = `${(front.height / at.height) * 100}%`;
      shown = "";
    },
    draw: (frame, tick, steps) => {
      if (!placed) {
        place(frame.mood.dark);
      }
      for (const boat of fleet) {
        if (steps > 0) {
          sail(boat, frame.mood.dark, steps);
        } else {
          boat.x = frame.mood.dark ? stationOf(boat) : (dock() - 24) * boat.still;
        }
      }
      drawBack(frame, tick);
      drawFront(frame, tick, steps);
    },
    touch: (kind, across, down, tick) => {
      rings[kind](Math.round(across * at.width), Math.round(down * at.height), tick, at);
    },
    isRippling: rings.isMoving,
  };
};
