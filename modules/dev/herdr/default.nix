{pkgs, ...}: let
  version = "0.9.5";

  # Statically linked release binaries from https://github.com/herdrdev/herdr
  # (the install script / Homebrew formula download these same binaries).
  releaseBinaries = {
    "x86_64-linux" = {
      file = "herdr-linux-x86_64";
      hash = "sha256-FNnovItKngEY13wyJm921GHwm0A0LrI3UpYL2J9Zkp0=";
    };
    "aarch64-linux" = {
      file = "herdr-linux-aarch64";
      hash = "sha256-F9dTby2lCFlSNoDvJ53/ysjkojX05G/o2mwuxEFBiXw=";
    };
    "x86_64-darwin" = {
      file = "herdr-macos-x86_64";
      hash = "sha256-X7CpCOx/Z0Xj4kVziwa/rVbEY5HDkas8CVX76tAfE2k=";
    };
    "aarch64-darwin" = {
      file = "herdr-macos-aarch64";
      hash = "sha256-+3fCIyoFqANUITgsiUOS9BdOTjihjkivPdApAVfDp+I=";
    };
  };

  system = pkgs.stdenv.hostPlatform.system;
  release = releaseBinaries.${system} or (throw "herdr: no release binary for ${system}");

  herdr = pkgs.stdenv.mkDerivation {
    pname = "herdr";
    inherit version;
    src = pkgs.fetchurl {
      url = "https://github.com/herdrdev/herdr/releases/download/v${version}/${release.file}";
      inherit (release) hash;
    };
    phases = ["installPhase"];
    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/herdr
      runHook postInstall
    '';
  };
in {
  home.packages = [herdr];

  # tmux-flavoured defaults: space prefix, `;` for side-by-side splits, and
  # the built-in tokyo-night theme. Everything else (prefix+hjkl pane focus,
  # prefix+[ copy mode with v/y, prefix+1..9 tabs) already matches the tmux
  # config in modules/dev/tmux. Run `herdr config check` after editing.
  home.file.".config/herdr/config.toml".text = ''
    onboarding = false

    [theme]
    name = "tokyo-night"

    [keys]
    prefix = "space"
    split_vertical = ["prefix+v", "prefix+semicolon"]
    previous_tab = ["prefix+p", "prefix+left"]
    next_tab = ["prefix+n", "prefix+right"]
    last_pane = "prefix+tab"
  '';
}
