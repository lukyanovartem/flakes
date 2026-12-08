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

  # Проект ожидает, что сборка идет из подпапки port, но обращается к корню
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

  # Исправляем флаги, которые clang на Linux не понимает (MSVC-only).
  postPatch = ''
    substituteInPlace port/CMakeLists.txt \
      --replace-fail " -fasm-blocks" "" \
      --replace-fail " -fno-autolink" ""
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

  # У проекта нет install target в CMakeLists.txt; бинарник reg2 собирается в корне build-директории.
  installPhase = ''
    runHook preInstall
    install -Dm755 reg2 $out/bin/reg2
    runHook postInstall
  '';

  # Обёртка для поиска разделяемых библиотек в Nix store (SDL3, libarchive, unshield,
  # OpenAL и libstdc++), а также libGL, которую SDL3 загружает через dlopen.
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
