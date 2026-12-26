# Deep research CLI that the pi-deep-research extension drives. Upstream release
# binary (static Go); bump version and hash together with the extension.
{
  fetchurl,
  lib,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "drsh";
  version = "0.72.0";
  src = fetchurl {
    url = "https://github.com/juanhuttemann/deep-research/releases/download/v${finalAttrs.version}/deep-research_linux_amd64.tar.gz";
    hash = "sha256-7KfrFs7XBRM+H8aVjSfztevwKc6nrbQp9qRBZE5jLvA=";
  };
  sourceRoot = ".";
  installPhase = ''
    runHook preInstall
    install -Dm755 drsh $out/bin/drsh
    runHook postInstall
  '';
  meta = {
    description = "Deep research CLI with fact-checked, cited reports";
    homepage = "https://github.com/juanhuttemann/deep-research";
    license = lib.licenses.mit;
    mainProgram = "drsh";
    platforms = ["x86_64-linux"];
  };
})
