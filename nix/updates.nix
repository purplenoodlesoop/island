# Which service tells the app of its updates, where their files are, the digest of the keys that sign
# them, and the package that installs them. A build with an id of its own gets no updates of this one: it
# names its own, or has none.
{ pkgs, inputs, ... }:
{
  push = "https://updates.yakov.codes";
  files = "https://github.com/purplenoodlesoop/island/releases/latest/download";
  key = "1ede863312ea6a8f957e45827725ea685b58f4fbe0089a6d476bf558b311d0e9";

  molt = pkgs.runCommandLocal "molt-package" { } ''
    mkdir "$out"
    cd ${inputs.molt}
    cp -r pubspec.yaml LICENSE lib bin android macos "$out"
  '';
}
