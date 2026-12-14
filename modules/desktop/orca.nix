{pkgs, ...}: let
  pname = "orca-ide";
  version = "1.4.300";

  src = pkgs.fetchurl {
    url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-linux.AppImage";
    hash = "sha256-pyO+g0qKpjgU0rseFFJveD3D4My7JuRp1u4DHkqGfvE=";
  };

  contents = pkgs.appimageTools.extract {inherit pname version src;};

  orca = pkgs.appimageTools.wrapType2 {
    inherit pname version src;

    extraInstallCommands = ''
      install -Dm444 ${contents}/orca-ide.desktop -t $out/share/applications
      substituteInPlace $out/share/applications/orca-ide.desktop \
        --replace-fail 'Exec=AppRun' 'Exec=${pname}'
      cp -r ${contents}/usr/share/icons $out/share
    '';

    meta = {
      description = "Agent development environment for running coding agents in parallel worktrees";
      homepage = "https://www.onorca.dev";
      license = pkgs.lib.licenses.mit;
      mainProgram = pname;
      platforms = ["x86_64-linux"];
    };
  };

  # Orca's Linux computer-use driver imports gi + Atspi from the python3 on PATH.
  pythonWithAtspi = pkgs.python3.buildEnv.override {
    extraLibs = [pkgs.python3.pkgs.pygobject3];
    makeWrapperArgs = [
      "--prefix"
      "GI_TYPELIB_PATH"
      ":"
      "${pkgs.at-spi2-core}/lib/girepository-1.0:${pkgs.gobject-introspection}/lib/girepository-1.0"
    ];
  };
in {
  home.packages = [orca pythonWithAtspi];
}
