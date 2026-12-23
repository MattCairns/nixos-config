# AIC8800D80 USB Wi-Fi driver (Tenda U11 Pro); not in mainline or nixpkgs.
{
  lib,
  stdenv,
  fetchFromGitHub,
  kernel,
  kernelModuleMakeFlags,
}:
stdenv.mkDerivation {
  pname = "aic8800d80";
  version = "0-unstable-2026-12-22-${kernel.version}";

  src = fetchFromGitHub {
    owner = "shenmintao";
    repo = "aic8800d80";
    rev = "097c6e10d90850a330d8e6926f775b403f767a28";
    hash = "sha256-bE5KOXys2fkB/GmbGQunG6Zv7GoDw0wIk1JEOAlAmeY=";
  };

  # The driver opens its firmware by absolute path instead of using the kernel's
  # firmware loader, and /lib/firmware doesn't exist on NixOS.
  postPatch = ''
    substituteInPlace drivers/aic8800/aic_load_fw/aicbluetooth.c \
      --replace-fail '"/lib/firmware"' "\"$out/lib/firmware\""
  '';

  hardeningDisable = ["pic" "format"];
  nativeBuildInputs = kernel.moduleBuildDependencies;
  enableParallelBuilding = true;

  # aic_zlp_quirk only matters for Bluetooth, which this dongle doesn't have.
  makeFlags =
    kernelModuleMakeFlags
    ++ [
      "-C"
      "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
      "M=$(NIX_BUILD_TOP)/source/drivers/aic8800"
      "CONFIG_AIC_ZLP_QUIRK=n"
    ];
  buildFlags = ["modules"];

  # modules_install strips the modules, then writes the digests NixOS needs; stripping
  # again in fixupPhase would invalidate them.
  dontStrip = true;
  installTargets = ["modules_install"];
  installFlags = ["INSTALL_MOD_PATH=$(out)"];
  postInstall = ''
    mkdir -p $out/lib/firmware
    cp -r fw/aic8800D80 $out/lib/firmware/
  '';

  meta = {
    description = "Driver for AIC8800D80 USB Wi-Fi adapters";
    homepage = "https://github.com/shenmintao/aic8800d80";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.linux;
  };
}
