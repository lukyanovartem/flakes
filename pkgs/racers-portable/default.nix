{
  lib,
  stdenv,
  cmake,
  ninja,
  fetchFromGitHub,
  makeWrapper,
  sdl3,
  libGL,
  pkg-config,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "racers-portable";
  # Use a descriptive version based on the commit date
  version = "0.1-unstable-2026-12-23";

  src = fetchFromGitHub {
    owner = "isledecomp";
    repo = "racers-portable";
    rev = "890006befa7e2c2d25098e34a6ba2785a0f238a0";
    # Hash of the GitHub tarball for this commit
    hash = "sha256-N1IxR2YSeKzo5OJWMaUU9fZoR1fFqd16kauWrDdWzsU=";
    fetchSubmodules = true;
  };

  patches = [ ./russian-localization-support.patch ];

  nativeBuildInputs = [
    cmake
    ninja
    makeWrapper
    pkg-config
  ];

  buildInputs = [
    sdl3
    libGL
  ];

  cmakeFlags = [
    "-DDOWNLOAD_DEPENDENCIES=OFF"
    "-DCMAKE_BUILD_TYPE=RelWithDebInfo"
    "-DSDL3_DIR=${sdl3}/lib/cmake/SDL3"
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 LEGORacers $out/bin/LEGORacers
    install -Dm755 libGolDP.so $out/lib/libGolDP.so
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram $out/bin/LEGORacers \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ sdl3 libGL ]}:$out/lib"
  '';

  meta = with lib; {
    description = "Portable version of LEGO Racers (1999)";
    homepage = "https://github.com/isledecomp/racers-portable";
    license = lib.licenses.gpl3;
    platforms = platforms.linux;
    mainProgram = "LEGORacers";
  };
})
