import { useEffect, useRef, useState } from "preact/hooks";
import { painter, type Touch } from "./painter.ts";
import * as s from "./scene.css.ts";
import { attemptsIn, quiet, type Mood } from "./story.ts";

const attemptTicks = 88;
const tickMs = 50;
const calmMs = 125;
const evilMs = 100;
const ripplingMs = 50;
const patienceMs = 90_000;

const signs = ["pointermove", "pointerdown", "keydown", "scroll", "focus"] as const;

export const Scene = () => {
  const scene = useRef<HTMLElement>(null);
  const back = useRef<HTMLCanvasElement>(null);
  const front = useRef<HTMLCanvasElement>(null);
  const [mood, setMood] = useState<Mood>({ evil: false, dark: false });
  const [turn, setTurn] = useState(0);
  const current = useRef({ mood, turn, since: 0 });
  const redraw = useRef<() => void>(() => undefined);

  const change = (next: Mood): void => {
    setMood(next);
    setTurn(0);
    current.current = { mood: next, turn: 0, since: 0 };
    redraw.current();
  };

  useEffect(() => {
    const [whole, behind, ahead] = [scene.current, back.current, front.current];
    const paints = behind === null || ahead === null ? undefined : painter(behind, ahead);
    if (whole === null || behind === null || paints === undefined) {
      return undefined;
    }
    const still = globalThis.matchMedia("(prefers-reduced-motion: reduce)");
    let tick = 400;
    let isSeen = true;
    let lastSign = performance.now();
    let timer: ReturnType<typeof setTimeout> | undefined = undefined;

    const draw = (steps: number): void => {
      const now = current.current;
      const attempts = attemptsIn(now.mood);
      const attempt = attempts[now.turn % Math.max(1, attempts.length)];
      const progress = still.matches ? 0.5 : Math.min(1, now.since / attemptTicks);
      paints.draw({ mood: now.mood, trick: attempt?.trick, progress }, tick, steps);
    };
    const advance = (steps: number): boolean => {
      const now = current.current;
      if (attemptsIn(now.mood).length === 0) {
        return false;
      }
      now.since += steps;
      if (now.since < attemptTicks) {
        return false;
      }
      now.since = 0;
      now.turn += 1;
      setTurn(now.turn);
      return true;
    };
    const isWatched = (): boolean =>
      isSeen && !globalThis.document.hidden && performance.now() - lastSign < patienceMs;
    const step = (): void => {
      timer = undefined;
      if (!isWatched()) {
        return;
      }
      const { mood: shown } = current.current;
      const calm = shown.evil || shown.dark ? evilMs : calmMs;
      const lasts = paints.isRippling(tick) ? ripplingMs : calm;
      const steps = lasts / tickMs;
      const isNext = advance(steps);
      if (!still.matches) {
        tick += steps;
        draw(steps);
      } else if (isNext) {
        draw(0);
      }
      if (!still.matches || attemptsIn(shown).length > 0) {
        timer = globalThis.setTimeout(step, lasts);
      }
    };
    const wake = (): void => {
      if (timer === undefined && isWatched()) {
        step();
      }
    };
    const sign = (): void => {
      lastSign = performance.now();
      wake();
    };
    const touch =
      (kind: Touch) =>
      (event: PointerEvent): void => {
        if (still.matches) {
          return;
        }
        const box = behind.getBoundingClientRect();
        const across = (event.clientX - box.left) / box.width;
        paints.touch(kind, across, (event.clientY - box.top) / box.height, tick);
      };
    const trail = touch("trail");
    const splash = touch("splash");
    const fit = (): void => {
      paints.resize(current.current.mood);
      draw(still.matches ? 0 : 0.001);
    };
    const restyle = (): void => {
      fit();
      wake();
    };

    fit();
    const resized = new ResizeObserver(fit);
    resized.observe(behind);
    const watched = new IntersectionObserver(([entry]) => {
      isSeen = entry?.isIntersecting ?? true;
      wake();
    });
    watched.observe(behind);
    redraw.current = restyle;
    still.addEventListener("change", restyle);
    globalThis.document.addEventListener("visibilitychange", sign);
    for (const name of signs) {
      globalThis.addEventListener(name, sign, { passive: true });
    }
    whole.addEventListener("pointermove", trail, { passive: true });
    whole.addEventListener("pointerdown", splash, { passive: true });
    wake();
    return () => {
      globalThis.clearTimeout(timer);
      resized.disconnect();
      watched.disconnect();
      still.removeEventListener("change", restyle);
      globalThis.document.removeEventListener("visibilitychange", sign);
      whole.removeEventListener("pointermove", trail);
      whole.removeEventListener("pointerdown", splash);
      for (const name of signs) {
        globalThis.removeEventListener(name, sign);
      }
    };
  }, []);

  const attempts = attemptsIn(mood);
  const attempt = attempts[turn % Math.max(1, attempts.length)];
  return (
    <section ref={scene} class={s.scene} data-evil={mood.evil} aria-label="The island">
      <canvas ref={back} class={s.canvas} aria-hidden="true" />
      <canvas ref={front} class={s.sea} aria-hidden="true" />
      <div class={s.words}>
        <h1 class={s.title}>Your machines, on an island of their own</h1>
        <p class={s.lead}>
          A private network you run yourself, with a lighthouse that helps your devices find home.
          The lighthouse can’t come ashore or read what you ship.
        </p>
      </div>
      <div class={s.deck}>
        <div class={s.buttons}>
          <button
            type="button"
            class={s.evil}
            aria-pressed={mood.evil}
            onClick={() => {
              change({ ...mood, evil: !mood.evil });
            }}
          >
            {mood.evil ? "Make it behave" : "Turn the lighthouse evil"}
          </button>
          <button
            type="button"
            class={s.dark}
            aria-pressed={mood.dark}
            onClick={() => {
              change({ ...mood, dark: !mood.dark });
            }}
          >
            {mood.dark ? "Light home again" : "Put home’s light out"}
          </button>
        </div>
        <p class={s.log} aria-live="polite">
          {attempt === undefined ? (
            quiet(mood)
          ) : (
            <>
              <span class={s.tries}>{attempt.tries}</span>
              <span class={s.fails}>{attempt.fails}</span>
            </>
          )}
        </p>
      </div>
    </section>
  );
};
