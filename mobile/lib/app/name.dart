/// The name the app goes by, set at build time: the build tasks pass
/// `ISLAND_APP_NAME` as `--dart-define`, as they do to Android, macOS and
/// Linux, so every build of one name agrees.
// ignore: do_not_use_environment
const appName = String.fromEnvironment(
  "ISLAND_APP_NAME",
  defaultValue: "island",
);
