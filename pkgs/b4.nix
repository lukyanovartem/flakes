{
  lib,
  stdenv,
  fetchFromGitHub,
  buildGoModule, nodejs, pnpmConfigHook, fetchPnpmDeps, pnpm, go
}:

let
  version = "1.94.1";
  src = fetchFromGitHub {
    owner = "DanielLavrushin";
    repo = "b4";
    rev = "v${version}";
    hash = "sha256-jIFxFptRWWSyrJc1nB67FYhkuTrYB5FnG6D4o7KhHbM=";
  };
  generator = buildGoModule {
    pname = "b4-generator";
    inherit version src;
    setSourceRoot = ''export sourceRoot="$(echo */src)"'';
    vendorHash = "sha256-hTMvAq6XMCumkeMLM6AcR6TXLYNK/NUtzICaAe66IV0=";

    # Build only the generator tool
    buildPhase = ''
      go build -o gendefaults tools/gendefaults.go
    '';
    installPhase = ''
      mkdir -p $out/bin
      cp gendefaults $out/bin/
    '';
  };

  ui = stdenv.mkDerivation rec {
    pname = "b4-ui";
    inherit src version;

    VITE_APP_VERSION = version;

    pnpmDeps = fetchPnpmDeps {
      inherit pname version src;
      fetcherVersion = 5;
      hash = "sha256-IXTpCbamtDo+EH40ItmvoWlBw896unjL805XRxT7at4=";
    };
    
    # Try to set PNPM_CONFIG_ALLOW_BUILD_SCRIPTS to true instead of overriding the hook
    # to avoid the infinite recursion.
    # Try to set it in the environment as well
    # pnpmConfigHook might be ignoring the flags.
    # The error message literally tells us to run "pnpm approve-builds".
    # This implies there might be a pnpm store/config issue or
    # that `pnpmConfigHook` doesn't handle this automatically.
    
    # We can try to manually run `pnpm approve-builds` or `pnpm config set`
    # in the preBuild or preInstall phase if we could access the store, 
    # but we can't.
    
    # Maybe we can set `PNPM_CONFIG_IGNORE_SCRIPTS` to `false`?
    PNPM_CONFIG_IGNORE_SCRIPTS = "false";

    nativeBuildInputs = [
      nodejs
      pnpmConfigHook
      pnpm
      generator # Use the pre-built generator
    ];

    env = {
      PNPM_CONFIG_APPROVE_BUILDS = "true";
      PNPM_CONFIG_ALLOW_BUILD_SCRIPTS = "all";
    };

    dontUnpack = true;
    dontInstall = true;
    
    buildPhase = ''
      export sourceRoot=$PWD/source
      cp -r $src $sourceRoot
      chmod -R u+w $sourceRoot
      
      cd $sourceRoot
      
      # Generate defaults using pre-built generator
      gendefaults src/http/ui/src/models/defaults.json

      # Build UI
      pushd src/http/ui
      pnpm approve-builds esbuild
      pnpm install --offline --frozen-lockfile --unsafe-perm
      pnpm build
      popd
      
      echo "Listing dist folder:"
      ls -R src/http/ui/dist
      
      mkdir $out
      cp -r src/http/ui/dist/* $out
    '';
  };
in buildGoModule rec {
    pname = "b4";

    inherit version src;

    setSourceRoot = ''export sourceRoot="$(echo */src)"'';

    vendorHash = "sha256-hTMvAq6XMCumkeMLM6AcR6TXLYNK/NUtzICaAe66IV0=";

    preBuild = ''
      mkdir -p http/ui/dist
      cp -r ${ui}/* http/ui/dist/
    '';

    doCheck = false;

    ldflags = [ "-X main.Version=${version}" "-X github.com/daniellavrushin/b4/http/handler.Version=${version}" ];

    meta = {
      license = lib.licenses.gpl3Only;
      maintainers = with lib.maintainers; [ ];
      mainProgram = "b4";
      platforms = lib.platforms.all;
    };
}
