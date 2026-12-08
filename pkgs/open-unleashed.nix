{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  cmake,
  makeWrapper,
  udev,
  alsa-lib,
  alsa-plugins,
  libpulseaudio,
  vulkan-loader,
  libxkbcommon,
  wayland,
  wayland-protocols,
  wayland-scanner,
  libx11,
  libxcursor,
  libxi,
  libxinerama,
  libxrandr,
  libXScrnSaver,
  libXtst,
  libxcb,
  libxext,
  libxfixes,
  libxrender,
  libglvnd,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "open-unleashed";
  version = "0.3.0";
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "Second-Boot";
    repo = "Open-Unleashed";
    tag = "v${finalAttrs.version}";
    hash = "sha256-9y9R3xp7gvarMnoHBbmkgcYY8JXPLeEyTYSJWOhIg8E=";
  };

  cargoHash = "sha256-LmfnRLPkpmLkKaTYtoFEX67fX1h8xI3Aa846YboS0b4=";

  cargoBuildFlags = [ "-p" "open-unleashed" ];
  doCheck = false;

  nativeBuildInputs = [
    pkg-config
    cmake
    makeWrapper
    wayland-scanner
  ];

  buildInputs = [
    udev
    alsa-lib
    libpulseaudio
    vulkan-loader
    libxkbcommon
    wayland
    wayland-protocols
    libx11
    libxcursor
    libxi
    libxinerama
    libxrandr
    libXScrnSaver
    libXtst
    libxcb
    libxext
    libxfixes
    libxrender
    libglvnd
  ];

  postFixup =
    let
      runtimeLibs = lib.makeLibraryPath [
        wayland
        libx11
        libxcursor
        libxi
        libxinerama
        libxrandr
        libxkbcommon
        libXScrnSaver
        libXtst
        libxcb
        libxext
        libxfixes
        libxrender
        libglvnd
        vulkan-loader
        udev
        alsa-lib
        libpulseaudio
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
          --set ALSA_PLUGIN_DIR "${alsa-plugins}/lib/alsa-lib" \
          --set ALSA_CONFIG_PATH "${asoundConf}"
      done
    '';

  meta = {
    description = "An open-source reimplementation of the Need for Speed: Porsche Unleashed (2000) game engine in Rust";
    homepage = "https://github.com/Second-Boot/Open-Unleashed";
    license = lib.licenses.gpl3Plus;
    platforms = lib.platforms.linux;
    mainProgram = "open-unleashed";
  };
})
