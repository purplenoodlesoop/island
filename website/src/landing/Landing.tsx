import type { ComponentChildren } from "preact";
import { againstTheEdge, apps, protocol, releases, repository } from "../links.ts";
import { Pixels } from "../scene/Pixels.tsx";
import { Scene } from "../scene/Scene.tsx";
import { chest, laptop, lighthouse, mark } from "../scene/sprites.ts";
import * as s from "./landing.css.ts";
import { pastTheLighthouse, straight, throughHome } from "./routes.ts";

const cast = [
  {
    name: "The island",
    also: "the hub",
    sprite: mark,
    scale: 6,
    text: "A Linux machine at your home, behind an ordinary router. Your devices meet there, and it knows their names. It decides nothing alone: who belongs is signed by devices you trust.",
  },
  {
    name: "The boats",
    also: "your devices",
    sprite: laptop,
    scale: 6,
    text: "Phones, laptops and servers. Two of them that can reach each other talk directly. Each link of a device gets a fresh post-quantum key every two minutes.",
  },
  {
    name: "The lighthouse",
    also: "the edge",
    sprite: lighthouse,
    scale: 3,
    text: "A rented machine with a fixed address. It tells boats where home is, so that your home address is published nowhere. It is useful, and treated as hostile from the first day.",
  },
] as const;

const tricks = [
  {
    tries: "add a device, or throw one out",
    fails: "Only a roster signed on a device you trust does that. Home and every device check it.",
  },
  {
    tries: "learn a key",
    fails:
      "Keys come from ML-KEM-768 between the two ends. Offers and answers are proven with keys that the lighthouse never holds.",
  },
  {
    tries: "send a device somewhere else",
    fails: "Keys, routes and the resolver are pinned on the device, and home signs where home is.",
  },
  {
    tries: "hand a new device a different island",
    fails:
      "The invitation carries the digest of the real one, straight from the device that invites.",
  },
  {
    tries: "reach into a device",
    fails:
      "The tunnel drops everything that comes from it, but for answers from the one port it serves.",
  },
  {
    tries: "keep a link down",
    fails: "Devices renew their keys with home directly while their link works.",
  },
] as const;

const admitted = [
  "stop letting new devices join, and hold back what it relays",
  "keep home’s new address to itself after your provider changed it, and those away from home wait",
  "see when two devices renew a key, though never the key",
  "while home is dark, refuse to carry, or see who talks through it, when and how much",
] as const;

const routes = [
  {
    name: "Straight",
    sprite: straight,
    text: "Two devices that can reach each other do, at home or across the internet.",
  },
  {
    name: "Through home",
    sprite: throughHome,
    text: "When they can’t, home passes their traffic on. Home is your own machine.",
  },
  {
    name: "Past the lighthouse",
    sprite: pastTheLighthouse,
    text: "Only when home is dark. One device seals, the other opens, and the lighthouse carries.",
  },
] as const;

const locks = [
  {
    name: "Links",
    text: "WireGuard, with a pre-shared key from ML-KEM-768 mixed in, and replaced every two minutes on the links of your devices. What somebody records today stays shut for a quantum computer later.",
  },
  {
    name: "Signatures",
    text: "Ed25519 and ML-DSA-65 together. A roster needs both, and so does home’s directory.",
  },
  {
    name: "You",
    text: "A key that decides who belongs asks for Touch ID, a fingerprint or the device code, for every signature.",
  },
  {
    name: "24 words",
    text: "Changing those keys takes two trusted devices, or a recovery phrase that never lives on one.",
  },
] as const;

const edge = `services.island.coordinator = {
  enable = true;
  hub = { address = "10.20.0.1"; publicKey = "…"; };
  edge = { address = "10.20.0.3"; publicKey = "…"; };
  edgeHost = "203.0.113.10";
  pool = { first = "10.20.0.10"; last = "10.20.0.200"; };
  dns = "10.20.0.1";
  hubPresharedKeyFile = "/etc/island/link.psk";
};`;

const hub = `services.island.agent = {
  enable = true;
  coordinator = "10.20.0.3";
  hubAddress = "10.20.0.1";
  edge = { address = "10.20.0.3"; publicKey = "…"; };
  pool = { first = "10.20.0.10"; last = "10.20.0.200"; };
  edgePresharedKeyFile = "/etc/island/link.psk";
};`;

const Band = ({
  tone,
  children,
}: {
  readonly tone: "water" | "bed" | "beach";
  readonly children: ComponentChildren;
}) => (
  <section class={s.band[tone]}>
    <div class={s.inner}>{children}</div>
  </section>
);

export const Landing = () => (
  <>
    <Scene />

    <Band tone="water">
      <h2 class={s.title}>Who’s who on the water</h2>
      <div class={s.cast}>
        {cast.map((one) => (
          <div key={one.name} class={s.member}>
            <div class={s.figure}>
              <Pixels sprite={one.sprite} scale={one.scale} />
            </div>
            <h3 class={s.name}>{one.name}</h3>
            <p class={s.also}>{one.also}</p>
            <p class={s.body}>{one.text}</p>
          </div>
        ))}
      </div>
    </Band>

    <Band tone="water">
      <h2 class={s.title}>Suppose the lighthouse turns on you</h2>
      <p class={s.intro}>
        It is somebody else’s computer, so island assumes that it will. Whatever it does, this
        holds.
      </p>
      <dl class={s.tricks}>
        {tricks.map((trick) => (
          <div key={trick.tries} class={s.trick}>
            <dt class={s.tries}>It tries to {trick.tries}.</dt>
            <dd class={s.fails}>{trick.fails}</dd>
          </div>
        ))}
      </dl>
      <div class={s.honest}>
        <h3 class={s.honestTitle}>What it can do</h3>
        <ul class={s.honestList}>
          {admitted.map((one) => (
            <li key={one}>{one}</li>
          ))}
        </ul>
        <p>
          <a href={againstTheEdge}>The whole list is in the protocol</a>, and a change that weakens
          one line of it is a defect.
        </p>
      </div>
    </Band>

    <Band tone="water">
      <h2 class={s.title}>Three ways across</h2>
      <div class={s.routes}>
        {routes.map((route) => (
          <figure key={route.name} class={s.route}>
            <Pixels class={s.chart} sprite={route.sprite} scale={10} />
            <figcaption>
              <h3 class={s.name}>{route.name}</h3>
              <p class={s.body}>{route.text}</p>
            </figcaption>
          </figure>
        ))}
      </div>
      <p class={s.after}>
        The tests switch a virtual home off without a word, find two devices talking the third way,
        and switch it on again. <a href="/docs/when-home-dies">What happens when home dies</a>
      </p>
    </Band>

    <Band tone="bed">
      <div class={s.sealed}>
        <div>
          <h2 class={s.title}>Sealed for a long time</h2>
          <dl class={s.locks}>
            {locks.map((one) => (
              <div key={one.name}>
                <dt class={s.name}>{one.name}</dt>
                <dd class={s.lockText}>{one.text}</dd>
              </div>
            ))}
          </dl>
        </div>
        <Pixels class={s.chest} sprite={chest} scale={14} />
      </div>
    </Band>

    <Band tone="beach">
      <h2 class={s.title}>Go ashore</h2>
      <p class={s.intro}>
        You need two Linux machines: one at home with a UDP port forwarded to it, and one with a
        public address. There is no account to make, with anyone.
      </p>
      <div class={s.setup}>
        <div>
          <h3 class={s.name}>The lighthouse</h3>
          <pre class="code-box" tabIndex={0}>
            <code>{edge}</code>
          </pre>
        </div>
        <div>
          <h3 class={s.name}>The island</h3>
          <pre class="code-box" tabIndex={0}>
            <code>{hub}</code>
          </pre>
        </div>
      </div>
      <p class={s.next}>
        <a class={s.go} href="/docs/set-up">
          Set it up
        </a>
        <span>
          NixOS as above, or <a href={releases}>single files</a> for any Linux. Get the app for{" "}
          <a href={apps.mac}>Mac</a>, <a href={apps.android}>Android</a> or{" "}
          <a href={apps.linux}>Linux</a>.
        </span>
      </p>
      <p class={s.young}>
        island is young. Expect rough edges and breaking changes. There is no iPhone app yet, and no
        app store. <a href="/docs/limits">What is missing</a>
      </p>
    </Band>

    <footer class={s.footer}>
      <Pixels sprite={mark} scale={3} />
      <nav class={s.footerLinks} aria-label="More">
        <a href="/docs">Docs</a>
        <a href={protocol}>Protocol</a>
        <a href={repository}>Source</a>
        <a href={`${repository}/blob/main/LICENSE`}>MIT License</a>
      </nav>
    </footer>
  </>
);
