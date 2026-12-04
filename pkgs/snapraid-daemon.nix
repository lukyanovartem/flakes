{
  lib,
  stdenv,
  fetchurl,
  nix-update-script,
  zip, snapraid, util-linux
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "snapraid-daemon";
  version = "2.2";
  __structuredAttrs = true;
  strictDeps = true;

  src = fetchurl {
    url = "https://github.com/amadvance/snapraid-daemon/releases/download/v${finalAttrs.version}/snapraid-daemon-${finalAttrs.version}.tar.gz";
    hash = "sha256-sUpyQLPlBSf6eQ9YwS5HOHu9tldIiK5NdX11/JC5TOo=";
  };

  nativeBuildInputs = [ zip ];

  preConfigure = ''
    substituteInPlace daemon/unixapp.c \
      --replace-fail "/usr/bin/snapraid" "${lib.getExe snapraid}"
    substituteInPlace snapraidd.service.in \
      --replace-fail "/bin/kill" "${util-linux}/bin/kill"
  '';

  postInstall = ''
    install -Dm644 snapraidd.conf.example $out/snapraidd.conf.example
  '';

  configureFlags = [
    "--with-init-type=systemd"
    "--with-systemdsystemunitdir=${placeholder "out"}/lib/systemd/system"
  ];

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "A lightweight daemon for SnapRAID featuring a REST API, job scheduler, and web interface";
    homepage = "https://github.com/amadvance/snapraid-daemon";
    changelog = "https://github.com/amadvance/snapraid-daemon/releases/tag/${finalAttrs.src.tag}";
    license = with lib.licenses; [
      bsd2
      gpl3Only
      mit
    ];
    maintainers = with lib.maintainers; [ ];
    mainProgram = "snapraidd";
    platforms = lib.platforms.all;
  };
})
