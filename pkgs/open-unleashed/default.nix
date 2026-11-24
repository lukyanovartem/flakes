{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  cmake,
  makeWrapper,
  udev,
  alsa-lib,
  vulkan-loader,
  libxkbcommon,
  wayland,
  libx11,
  libxcursor,
  libxi,
  libxinerama,
  libxrandr,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "open-unleashed";
  version = "0.2.0";
  __structuredAttrs = true;

  src = fetchFromGitHub {
    owner = "Second-Boot";
    repo = "Open-Unleashed";
    tag = "v${finalAttrs.version}";
    hash = "sha256-NNJoNfLQXXxBMoy1rmn3jU6Ledk/lY2QvMvVpyKl+h0=";
  };

  postPatch = ''
    substituteInPlace crates/open-unleashed/src/app/session.rs \
      --replace-fail ".with_visible(!scripted)" ".with_visible(!scripted).with_fullscreen(Some(winit::window::Fullscreen::Borderless(None)))"
  '';

  cargoTestFlags = [ "--" "--skip" "sim_version_file_matches_the_simulation_sources" ];

   cargoHash = "sha256-yBwp0vt+uel6elcIfNqCYJ7LBPRd9xK8tbjDoMnCSn4=";

  nativeBuildInputs = [
    pkg-config
    cmake
    makeWrapper
  ];

  buildInputs = [
    udev
    alsa-lib
    vulkan-loader
    libxkbcommon
    wayland
    libx11
    libxcursor
    libxi
    libxinerama
    libxrandr
  ];

  postInstall = ''
    for bin in $out/bin/*; do
      if [ -f "$bin" ]; then
        wrapProgram "$bin" --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ wayland libx11 libxcursor libxi libxinerama libxrandr libxkbcommon vulkan-loader udev alsa-lib ]}"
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
