{pkgs, ...}: let
  version = "1.14.9";

  # Prebuilt release binary from https://github.com/alibaba/open-code-review
  # (the npm package is only a launcher that downloads it anyway).
  ocr = pkgs.runCommand "open-code-review-${version}" {} ''
    install -Dm755 ${pkgs.fetchurl {
      url = "https://github.com/alibaba/open-code-review/releases/download/v${version}/opencodereview-linux-amd64";
      hash = "sha256-CqAVGIOZBQUEvrXf82L0yhky4aX8OgNamMgHalUTBhc=";
    }} $out/bin/ocr
  '';

  # Review model: the same local NInfer endpoint pi's provider
  # `markv-ninfer-qwen4` uses (see ~/.pi/agent/models.json).
  ocrConfig = {
    provider = "markv-ninfer";
    custom_providers.markv-ninfer = {
      api_key = "local";
      url = "http://127.0.0.1:11439/v1";
      protocol = "openai";
      model = "qwen4-35b-a3b-ud-iq4xs";
    };
    llm = {};
  };
in {
  home.packages = [ocr];
  home.file.".opencodereview/config.json".text = builtins.toJSON ocrConfig;
}
