export type Mood = {
  readonly evil: boolean;
  readonly dark: boolean;
};

export type Trick = "join" | "read" | "point" | "pose" | "hold" | "cut" | "shake" | "drop";

export type Attempt = {
  readonly trick: Trick;
  readonly tries: string;
  readonly fails: string;
};

const onWatch: readonly Attempt[] = [
  {
    trick: "join",
    tries: "The lighthouse sends a boat of its own ashore.",
    fails: "Home lets in only what your own devices signed.",
  },
  {
    trick: "read",
    tries: "It holds one of your letters up to the light.",
    fails: "The two ends agreed the key, which it never had.",
  },
  {
    trick: "point",
    tries: "It points your boats at another shore.",
    fails: "Home signs where home is. They sail on.",
  },
  {
    trick: "pose",
    tries: "It says that it is home.",
    fails: "Your boats know home’s key, and this isn’t it.",
  },
  {
    trick: "hold",
    tries: "It hides the news that you threw a device out.",
    fails: "You told home yourself, so that device is gone.",
  },
  {
    trick: "cut",
    tries: "It sulks and goes dark.",
    fails: "The links your boats have stay up.",
  },
];

const standingIn: readonly Attempt[] = [
  {
    trick: "shake",
    tries: "The lighthouse shakes a crate.",
    fails: "One boat sealed it for the other. No key, no peek.",
  },
  {
    trick: "drop",
    tries: "It drops a crate into the sea.",
    fails: "That it can do. Reading it, it can’t.",
  },
];

export const attemptsIn = (mood: Mood): readonly Attempt[] =>
  mood.evil ? (mood.dark ? standingIn : onWatch) : [];

export const quiet = (mood: Mood): string =>
  mood.dark
    ? "Home is dark. The lighthouse hands sealed crates from boat to boat until it’s back."
    : "Your boats sail straight home. The lighthouse only says where home is.";
