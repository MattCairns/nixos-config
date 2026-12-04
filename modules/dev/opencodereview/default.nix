{pkgs, ...}: let
  version = "1.14.9";

  # Prebuilt release binaries from https://github.com/alibaba/open-code-review
  # (the npm package is only a launcher that downloads these anyway).
  releaseBinaries = {
    "x86_64-linux" = {
      file = "opencodereview-linux-amd64";
      hash = "sha256-CqAVGIOZBQUEvrXf82L0yhky4aX8OgNamMgHalUTBhc=";
    };
    "aarch64-linux" = {
      file = "opencodereview-linux-arm64";
      hash = "sha256-a3CiUUpKXjPAwhgeQVYFVrCJ6nIhlMT4DMdc85HPoM8=";
    };
    "x86_64-darwin" = {
      file = "opencodereview-darwin-amd64";
      hash = "sha256-0s/3n9RglyyU3flL4lDzScNdDaXX1zg2N66LDje2rIE=";
    };
    "aarch64-darwin" = {
      file = "opencodereview-darwin-arm64";
      hash = "sha256-UyIoJf21HnIgQOYUa4a4iVOTQWI8cHo5dgcPbkM/B08=";
    };
  };

  system = pkgs.stdenv.hostPlatform.system;
  release = releaseBinaries.${system} or (throw "open-code-review: no release binary for ${system}");

  ocr = pkgs.stdenv.mkDerivation {
    pname = "open-code-review";
    inherit version;
    src = pkgs.fetchurl {
      url = "https://github.com/alibaba/open-code-review/releases/download/v${version}/${release.file}";
      inherit (release) hash;
    };
    phases = ["installPhase"];
    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/ocr
      runHook postInstall
    '';
  };

  # Review model: the same local NInfer endpoint pi's provider
  # `markv-ninfer-qwen4` uses (see ~/.pi/agent/models.json).
  ocrConfig = builtins.toJSON {
    provider = "markv-ninfer";
    custom_providers.markv-ninfer = {
      api_key = "local";
      url = "http://127.0.0.1:11439/v1";
      protocol = "openai";
      model = "qwen4-35b-a3b-abliterated";
    };
    llm = {};
  };
in {
  home.packages = [ocr];

  home.file.".opencodereview/config.json".text = ocrConfig;
}
