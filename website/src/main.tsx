import { hydrate, prerender as ssr } from "preact-iso";
import { App } from "./app/App.tsx";
import { findPage } from "./content.ts";

const titles: { readonly [key: string]: string } = {
  "/": "island: your machines, on an island of their own",
  "/404": "Nothing but water here · island",
};

const pathOf = (url: string): string => {
  const trimmed = url.replace(/[?#].*$/u, "").replace(/\/$/u, "");
  return trimmed === "" ? "/" : trimmed;
};

const titleFor = (url: string): string => {
  const path = pathOf(url);
  const page = path.startsWith("/docs") ? findPage(path) : undefined;
  return page === undefined ? (titles[path] ?? "island") : `${page.title} · island`;
};

if ("document" in globalThis) {
  const root = globalThis.document.querySelector("#app");
  if (root !== null) {
    hydrate(<App />, root);
  }
}

export const prerender = async (data: { readonly url: string }) => {
  const { html, links } = await ssr(<App />);
  return { html, links, head: { title: titleFor(data.url), lang: "en" } };
};
