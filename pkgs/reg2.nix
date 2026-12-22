{
  lib,
  stdenv,
  cmake,
  ninja,
  clang,
  lld,
  sdl3,
  libarchive,
  unshield,
  openal,
  libGL,
  pkg-config,
  makeWrapper,
  fetchFromGitHub,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "reG2";
  version = "0.9.0";

  src = fetchFromGitHub {
    owner = "reG2-project";
    repo = "reG2";
    tag = "v${finalAttrs.version}";
    hash = "sha256-jaDkC6zyhqvo9DItteQZj21amOgrynzz63xCLkmiUfM=";
  };

  # The project expects the build to be run from the port subfolder, but refers to the root
  cmakeDir = "../port";

  nativeBuildInputs = [
    cmake
    ninja
    clang
    lld
    pkg-config
    makeWrapper
  ];

  buildInputs = [
    sdl3
    libarchive
    unshield
    openal
    libGL
  ];

  # Remove flags that clang on Linux doesn't understand (MSVC-only).
  postPatch = ''
    substituteInPlace port/CMakeLists.txt \
      --replace-fail " -fasm-blocks" "" \
      --replace-fail " -fno-autolink" ""
    substituteInPlace port/setup/install.cpp \
      --replace-fail "{'s', \"Spanish\"}" "{'s', \"Spanish\"}, {'r', \"Russian\"}"
    substituteInPlace port/src/settings.cpp \
      --replace-fail "{'s', L\"ESPANOL\"}" "{'s', L\"ESPANOL\"}, {'r', L\"RUSSIAN\"}"
  '';

  cmakeFlags = [
    "-DCMAKE_C_COMPILER=clang"
    "-DCMAKE_CXX_COMPILER=clang++"
    "-DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld"
    "-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld"
    "-DGTA2_VERSION=${finalAttrs.version}"
    "-DGTA2_UPDATE_CHECK=OFF"
    "-DSDL3_DIR=${sdl3}/lib/cmake/SDL3"
    "-DGTA2_OPENAL_DIR=${openal}"
  ];

  hardeningDisable = [ "fortify" "fortify3" ];

  # The project has no install target in CMakeLists.txt; the reg2 binary is built in the root of the build directory.
  installPhase = ''
    runHook preInstall
    install -Dm755 reg2 $out/bin/reg2
    runHook postInstall
  '';

  # Wrapper to find shared libraries in the Nix store (SDL3, libarchive, unshield,
  # OpenAL, and libstdc++), as well as libGL which SDL3 loads via dlopen.
  postFixup = ''
    wrapProgram $out/bin/reg2 \
      --prefix LD_LIBRARY_PATH : "${
        lib.makeLibraryPath [
          sdl3
          libarchive
          unshield
          openal
          libGL
          stdenv.cc.cc.lib
        ]
      }"
  '';

  meta = with lib; {
    description = "Definitive edition of GTA2, a cross-platform source port";
    homepage = "https://github.com/reG2-project/reG2";
    changelog = "https://github.com/reG2-project/reG2/releases/tag/v${finalAttrs.version}";
    license = licenses.agpl3Only;
    maintainers = with maintainers; [ ];
    mainProgram = "reg2";
    platforms = platforms.linux;
  };
})
