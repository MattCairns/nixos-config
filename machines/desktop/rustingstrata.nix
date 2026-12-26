{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  vulkan-loader,
  cudaPackages_13_2,
}: let
  version = "1.8.8";
  runtimeLibs = [
    (lib.getLib cudaPackages_13_2.cuda_nvrtc)
    vulkan-loader
  ];
in
  stdenvNoCC.mkDerivation {
    pname = "rustingstrata";
    inherit version;

    src = fetchurl {
      url = "https://github.com/RustingStudio/RustingStrata/releases/download/v${version}/rustingstrata-linux-x86_64";
      hash = "sha256-KevtoqwjwSLD28lkjF7P2PzN9ZUGZGBxJPTQ6IeL45E=";
    };

    dontUnpack = true;
    dontBuild = true;

    nativeBuildInputs = [
      autoPatchelfHook
      makeWrapper
    ];

    buildInputs = [
      stdenv.cc.cc.lib
    ];

    installPhase = ''
      runHook preInstall
      install -Dm755 "$src" "$out/bin/rustingstrata"
      wrapProgram "$out/bin/rustingstrata" \
        --prefix LD_LIBRARY_PATH : "/run/opengl-driver/lib:${lib.makeLibraryPath runtimeLibs}"
      runHook postInstall
    '';

    meta = {
      description = "Pure-Rust GGUF inference engine for MoE models that do not fit in VRAM";
      homepage = "https://github.com/RustingStudio/RustingStrata";
      license = lib.licenses.unfree;
      mainProgram = "rustingstrata";
      platforms = ["x86_64-linux"];
    };
  }
