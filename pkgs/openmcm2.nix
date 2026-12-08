{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  cmake,
  udev,
  alsa-lib,
  alsa-plugins,
  libpulseaudio,
  sdl3,
  wayland,
  libxkbcommon,
  libGL,
  vulkan-loader,
  makeWrapper,
  zenity,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "openmcm2";
  version = "0.9.7";
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "crspytopgn";
    repo = "openmcm2";
    rev = "v${finalAttrs.version}";
    hash = "sha256-g48vnxC2TaXJTxXP1WckyTpzVp2VSCqXhwY7DsEdVMN=";
  };

  cargoHash = "sha256-UyUWv69G2VWBHNp+B1dGSZbcahim0BDJntBobeGxaQw=";

  nativeBuildInputs = [
    pkg-config
    cmake
    makeWrapper
  ];

  buildInputs = [
    udev
    alsa-lib
    libpulseaudio
    sdl3
  ];

  cargoBuildFlags = [ "-p" "mm2-viewer" "-p" "mm2-launcher" ];
  doCheck = false;

  postFixup =
    let
      runtimeLibs = lib.makeLibraryPath [
        wayland
        libxkbcommon
        libGL
        vulkan-loader
        alsa-lib
        libpulseaudio
      ];
      runtimeBins = lib.makeBinPath [
        zenity
      ];
      asoundConf = builtins.toFile "asound-pulse.conf" ''
        pcm.!default {
          type pulse
          fallback "sysdefault"
        }
        ctl.!default {
          type pulse
        }
      '';
    in
    ''
      for bin in $out/bin/*; do
        wrapProgram "$bin" \
          --prefix LD_LIBRARY_PATH : "${runtimeLibs}" \
          --prefix PATH : "${runtimeBins}" \
          --set ALSA_PLUGIN_DIR "${alsa-plugins}/lib/alsa-lib" \
          --set ALSA_CONFIG_PATH "${asoundConf}"
      done
    '';

  meta = {
    description = "Fly around a Motocross Madness 2 track";
    homepage = "https://github.com/crspytopgn/openmcm2";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "mm2-launcher";
  };
})
