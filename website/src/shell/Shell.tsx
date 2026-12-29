import type { ComponentChildren } from "preact";
import { useLocation } from "preact-iso";
import { protocol, repository } from "../links.ts";
import { Pixels } from "../scene/Pixels.tsx";
import { mark } from "../scene/sprites.ts";
import * as s from "./shell.css.ts";

export const Shell = ({ children }: { readonly children: ComponentChildren }) => {
  const { path } = useLocation();
  return (
    <>
      <a class={s.skip} href="#main">
        Skip to the text
      </a>
      <header class={path === "/" ? s.over : s.header}>
        <a class={s.home} href="/">
          <Pixels sprite={mark} scale={2} />
          island
        </a>
        <nav class={s.nav} aria-label="Main">
          <a
            class={s.link}
            href="/docs"
            aria-current={path.startsWith("/docs") ? "page" : undefined}
          >
            Docs
          </a>
          <a class={s.link} href={protocol}>
            Protocol
          </a>
          <a class={s.link} href={repository}>
            GitHub
          </a>
        </nav>
      </header>
      <main id="main">{children}</main>
    </>
  );
};
