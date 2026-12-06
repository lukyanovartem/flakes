{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  cmake,
  makeWrapper,
  udev,
  alsa-lib,
  libpulseaudio,
  vulkan-loader,
  libxkbcommon,
  wayland,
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
  wayland-protocols,
  wayland-scanner,
  sdl3,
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

  cargoTestFlags = [ "--" "--skip" "sim_version_file_matches_the_simulation_sources" ];

  # Use cargoLock instead of cargoHash to avoid vendor issues
  cargoLock = {
    lockFile = ./Cargo.lock;
  };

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
    wayland-protocols
    sdl3
  ];

  postPatch = ''
    cp ${./Cargo.lock} Cargo.lock
    substituteInPlace Cargo.toml \
      --replace-fail 'cpal = "0.18"' 'cpal = { version = "0.18", features = ["pulseaudio"] }'
  '';

  postInstall = ''
    for bin in $out/bin/*; do
      if [ -f "$bin" ]; then
        wrapProgram "$bin" --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ wayland libx11 libxcursor libxi libxinerama libxrandr libxkbcommon vulkan-loader udev alsa-lib libpulseaudio libXScrnSaver libXtst libxcb libxext libxfixes libxrender libglvnd sdl3 ]}"
      fi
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
