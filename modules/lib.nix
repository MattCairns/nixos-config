{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  # Deep-merges JSON into a file an app also writes itself: managed keys win,
  # everything else in the file survives. The file is only rewritten on change.
  merge = pkgs.writeShellScript "merge-json" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.diffutils pkgs.jq]}
    mkdir -p -- "$(dirname -- "$1")"
    tmp=$(mktemp)
    trap 'rm -f -- "$tmp"' EXIT
    if jq -e . "$1" >/dev/null 2>&1; then
      jq -s '.[0] * .[1]' "$1" "$2" >"$tmp"
    else
      cp -- "$2" "$tmp"
    fi
    cmp -s -- "$1" "$tmp" || install -m 600 "$tmp" "$1"
  '';
in {
  options.my = {
    mutableJson = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = {};
      description = "Absolute path -> JSON merged into that mutable file on activation.";
    };
    searxngUrl = lib.mkOption {
      type = lib.types.str;
      # The laptop roams, so it goes over Tailscale; the desktop stays on the home LAN.
      default =
        if osConfig.networking.hostName == "framework"
        then "https://nas.alligator-beaver.ts.net/searxng"
        else "http://192.168.1.10:8129";
      description = "Base URL of the SearXNG instance on nas.";
    };
  };

  config.home.activation.mutableJson = lib.hm.dag.entryAfter ["linkGeneration"] (
    lib.concatStrings (lib.mapAttrsToList (path: value: ''
        run ${merge} ${lib.escapeShellArg path} ${pkgs.writeText "managed.json" (builtins.toJSON value)}
      '')
      config.my.mutableJson)
  );
}
