export const repository = "https://github.com/purplenoodlesoop/island";
export const protocol = `${repository}/blob/main/protocol/SPEC.md`;
export const againstTheEdge = `${protocol}#against-the-edge`;
export const releases = `${repository}/releases`;

const newest = `${releases}/latest/download`;

export const apps = {
  mac: `${newest}/island-macos.zip`,
  android: `${newest}/island-android-arm64.apk`,
  linux: `${newest}/island-linux-app-x86_64`,
} as const;
