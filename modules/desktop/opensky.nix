{
  config,
  pkgs,
  ...
}: let
  pname = "opensky";
  version = "0.9.10";

  src = pkgs.fetchurl {
    url = "https://github.com/saadkamal/opensky/releases/download/v${version}/Opensky-${version}-linux-x64.AppImage";
    hash = "sha256-wE8Bz0LEsPSrw16EZ/CiDKa8tpjg/4/9L3lkNOhqBZs=";
  };

  contents = pkgs.appimageTools.extract {inherit pname version src;};

  opensky = pkgs.appimageTools.wrapType2 {
    inherit pname version src;

    # Hyprland input and screen capture helpers; hyprctl comes from the session PATH.
    extraPkgs = pkgs: [pkgs.grim pkgs.wtype pkgs.wlrctl];

    nativeBuildInputs = [pkgs.makeWrapper];

    # Desktop launches don't get the shell's OPENAI_API_KEY; read the secret at startup.
    # Upstream's launcher disables the Chromium sandbox; keep it on.
    extraInstallCommands = ''
      install -Dm444 ${contents}/opensky.desktop -t $out/share/applications
      substituteInPlace $out/share/applications/opensky.desktop \
        --replace-fail 'Exec=AppRun --no-sandbox' 'Exec=${pname}'
      cp -r ${contents}/usr/share/icons $out/share
      wrapProgram $out/bin/${pname} \
        --run 'export OPENAI_API_KEY="''${OPENAI_API_KEY:-$(cat ${config.sops.secrets.openai-api-key.path})}"'
    '';

    meta = {
      description = "AI desktop agent controlled by voice or text";
      homepage = "https://github.com/saadkamal/opensky";
      license = pkgs.lib.licenses.mit;
      mainProgram = pname;
      platforms = ["x86_64-linux"];
    };
  };
in {
  home.packages = [opensky];
}
