import { ink } from "./palette.ts";
import { inks, type Sprite } from "./sprites.ts";

type Run = { readonly x: number; readonly y: number; readonly width: number; readonly key: string };

const runsOf = (sprite: Sprite): readonly Run[] =>
  sprite.flatMap((row, y) =>
    [...row.matchAll(/(?<key>[^.])\k<key>*/gu)].map((match) => ({
      x: match.index,
      y,
      width: match[0].length,
      key: match[0].charAt(0),
    })),
  );

export const Pixels = ({
  sprite,
  scale,
  class: name,
}: {
  readonly sprite: Sprite;
  readonly scale: number;
  readonly class?: string;
}) => {
  const width = sprite[0]?.length ?? 0;
  return (
    <svg
      class={name}
      viewBox={`0 0 ${width} ${sprite.length}`}
      width={width * scale}
      height={sprite.length * scale}
      shape-rendering="crispEdges"
      aria-hidden="true"
    >
      {runsOf(sprite).map((run) => (
        <rect
          key={`${run.x}-${run.y}`}
          x={run.x}
          y={run.y}
          width={run.width}
          height={1}
          fill={ink[run.key === "L" ? "leaf" : (inks[run.key] ?? "sand")]}
        />
      ))}
    </svg>
  );
};
