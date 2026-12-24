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

  preBuild = ''
    cat << 'EOF' >> crates/mm2-viewer/src/frontend.rs
fn decode_cp1251(bytes: &[u8]) -> String {
    const TABLE: [char; 128] = [
        '\u{0402}', '\u{0403}', '\u{201A}', '\u{0453}', '\u{201E}', '\u{2026}', '\u{2020}', '\u{2021}',
        '\u{20AC}', '\u{2030}', '\u{0409}', '\u{2039}', '\u{040A}', '\u{040C}', '\u{040B}', '\u{040F}',
        '\u{0452}', '\u{2018}', '\u{2019}', '\u{201C}', '\u{201D}', '\u{2022}', '\u{2013}', '\u{2014}',
        '\u{FFFD}', '\u{2122}', '\u{0459}', '\u{203A}', '\u{045A}', '\u{045C}', '\u{045B}', '\u{045F}',
        '\u{00A0}', '\u{040E}', '\u{045E}', '\u{0408}', '\u{00A4}', '\u{0490}', '\u{00A6}', '\u{00A7}',
        '\u{0401}', '\u{00A9}', '\u{0404}', '\u{00AB}', '\u{00AC}', '\u{00AD}', '\u{00AE}', '\u{0407}',
        '\u{00B0}', '\u{00B1}', '\u{0406}', '\u{0456}', '\u{0491}', '\u{00B5}', '\u{00B6}', '\u{00B7}',
        '\u{0451}', '\u{2116}', '\u{0454}', '\u{00BB}', '\u{0458}', '\u{0405}', '\u{0455}', '\u{0457}',
        'А', 'Б', 'В', 'Г', 'Д', 'Е', 'Ж', 'З', 'И', 'Й', 'К', 'Л', 'М', 'Н', 'О', 'П',
        'Р', 'С', 'Т', 'У', 'Ф', 'Х', 'Ц', 'Ч', 'Ш', 'Щ', 'Ъ', 'Ы', 'Ь', 'Э', 'Ю', 'Я',
        'а', 'б', 'в', 'г', 'д', 'е', 'ж', 'з', 'и', 'й', 'к', 'л', 'м', 'н', 'о', 'п',
        'р', 'с', 'т', 'у', 'ф', 'х', 'ц', 'ч', 'ш', 'щ', 'ъ', 'ы', 'ь', 'э', 'ю', 'я',
    ];
    bytes
        .iter()
        .map(|&b| if b < 0x80 { b as char } else { TABLE[(b - 0x80) as usize] })
        .collect()
}
EOF
    substituteInPlace crates/mm2-viewer/src/frontend.rs \
      --replace-fail ".map(|e| scn::Ini::parse(&String::from_utf8_lossy(ar.data(e))))" \
                     ".map(|e| scn::Ini::parse(&decode_cp1251(ar.data(e))))"
    substituteInPlace crates/mm2-viewer/src/profile.rs \
      --replace-fail "is_ascii_alphanumeric" "is_alphanumeric"
    substituteInPlace crates/mm2-viewer/src/ui.rs \
      --replace-fail "is_ascii_alphanumeric" "is_alphanumeric"
  '';

  cargoBuildFlags = [ "-p" "mm2-viewer" "-p" "mm2-launcher" ];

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
