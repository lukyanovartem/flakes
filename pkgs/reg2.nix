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

  # Исправляем флаги, которые clang/gcc на Linux не понимают, 
  # и отключаем -Werror если он есть (хотя тут -w используется)
  postPatch = ''
    sed -i 's/-fasm-blocks//g' port/CMakeLists.txt
    sed -i 's/-fno-autolink//g' port/CMakeLists.txt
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

  # У проекта нет install target в CMakeLists.txt
  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    # Бинарник лежит в корне директории сборки (которая обычно называется 'build')
    if [ -f "reg2" ]; then
      cp reg2 $out/bin/
    elif [ -f "../reg2" ]; then
      cp ../reg2 $out/bin/
    else
      find . -name reg2 -exec cp {} $out/bin/ \;
    fi
    runHook postInstall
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
