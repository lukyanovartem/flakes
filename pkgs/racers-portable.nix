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

let
  # Hash of the tarball for commit 890006befa7e2c2d25098e34a6ba2785a0f238a0
  # computed with: nix-hash --type sha256 /tmp/opencode/racers-portable.tar.gz
  # We use fetchSubmodules = true to get miniaudio dependency.
  racers_portable_rev = "890006befa7e2c2d25098e34a6ba2785a0f238a0";
in
stdenv.mkDerivation (finalAttrs: {
  pname = "racers-portable";
  # Use a descriptive version based on the commit date
  version = "0.1-unstable-2026-12-23";

  src = fetchFromGitHub {
    owner = "isledecomp";
    repo = "racers-portable";
    rev = racers_portable_rev;
    # Hash of the GitHub tarball for this commit
    hash = "sha256-cfe590c173bca967a4549709b09091f9ecc18d6f7b530ed6c54025e0c04e0f28";
    fetchSubmodules = true;
  };

  nativeBuildInputs = [
    cmake
    ninja
    makeWrapper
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
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram $out/bin/LEGORacers \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ sdl3 libGL ]}"
  '';

  meta = with lib; {
    description = "Portable version of LEGO Racers (1999)";
    homepage = "https://github.com/isledecomp/racers-portable";
    license = lib.licenses.GPLv3;
    platforms = platforms.linux;
    mainProgram = "LEGORacers";
  };
})
