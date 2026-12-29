import { Pixels } from "../scene/Pixels.tsx";
import { raft } from "../scene/sprites.ts";
import * as s from "./pages.css.ts";

export const NotFound = () => (
  <div class={s.lost}>
    <Pixels sprite={raft} scale={8} />
    <h1 class={s.lostTitle}>Nothing but water here</h1>
    <p>
      This page isn’t on the map. <a href="/">Sail home</a>, or <a href="/docs">read the docs</a>.
    </p>
  </div>
);
