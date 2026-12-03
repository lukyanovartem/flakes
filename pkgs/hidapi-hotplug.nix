{
  lib,
  stdenv,
  fetchgit,
  cmake,
  pkg-config,
  libusb1,
  udev,
  testers,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "hidapi-hotplug";
  version = "0.15.0";

  src = fetchgit {
    url = "https://codeberg.org/OpenRGB/hidapi-hotplug";
    rev = "hidapi-hotplug-${finalAttrs.version}";
    hash = "sha256-Ksp5qt0BlnCk9IFGlSqoRTuadPOD1TEoL6eLULvtvj8=";
  };

  nativeBuildInputs = [
    cmake
    pkg-config
  ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    libusb1
    udev
  ];

  enableParallelBuilding = true;

  passthru.tests.pkg-config = testers.testMetaPkgConfig finalAttrs.finalPackage;

  meta = {
    description = "Library for communicating with USB and Bluetooth HID devices";
    homepage = "https://github.com/libusb/hidapi";
    maintainers = with lib.maintainers; [ prusnak ];
    # You can choose between GPLv3, BSD or HIDAPI license (even more liberal)
    license =
      with lib.licenses;
      OR [
        bsd3
        gpl3Only
      ];
    pkgConfigModules =
      lib.optionals stdenv.hostPlatform.isDarwin [
        "hidapi"
      ]
      ++ lib.optionals stdenv.hostPlatform.isLinux [
        "hidapi-hidraw"
        "hidapi-libusb"
      ];
    platforms = lib.platforms.unix ++ lib.platforms.windows;
  };
})