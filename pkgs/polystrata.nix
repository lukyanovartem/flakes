{
  lib,
  stdenv,
  buildEnv,
  fetchFromGitHub,
  cmake,
  ninja,
  patchelf,
  python312,
  rocmPackages,
  nix-update-script,
  runtimeShell,
  gpuTargets ? [ "gfx1032" ], # RX 6600 / 6600 XT / 6650 XT (Navi 23, RDNA2), as in example.nix
}:

# Native Nix packaging of PolyStrata (https://github.com/simplexai-labs/PolyStrata):
# no uv/pip at runtime. The Python side is a python312.withPackages env from
# nixpkgs; the HIP engines (strata, strata-poly, the vision readers) are compiled
# here from the upstream sources against a joined ROCm tree scoped to
# `gpuTargets`, the same way example.nix scopes clr.
#
# Runtime model (upstream's own "CONTROL" mode, used by the desktop app): with
# STRATA_CONTROL_INSTALL=1 + STRATA_INSTALL_DIR=<writable>, setup.py installs no
# Python packages and compiles nothing:
#   * the main engine is resolved as the component "component:strata-engine"
#     from STRATA_COMPONENTS_DIR (engine_component.py; schema-2 manifest with
#     SHA-256 of every file, verified on every start);
#   * strata-poly families have no CONTROL branch upstream -- poly_setup always
#     goes through build_engine_poly_hip/get_poly_prebuilt_hip, which return the
#     existing engine untouched when engine-poly/BUILD.json matches the source
#     hash and archs. The wrappers therefore symlink a writable
#     $STRATA_INSTALL_DIR/engine-poly onto the store-built engine-poly/, whose
#     BUILD.json carries source_hash(ENGINE_SOURCES) of this source tree
#     (computed below over the staged tree, exactly as setup.py computes it),
#     so no cmake/pip/network ever happens at runtime.
# setup.py is patched in three small places for the read-only store layout:
# poly run configs and their logs go to home() instead of ROOT, the poly
# engine folder is looked up under home(), and polystrata.py discovers
# installed models under STRATA_INSTALL_DIR.

let
  inherit (lib) concatStringsSep;

  version = "0.2.20-poly.14";

  src = fetchFromGitHub {
    owner = "simplexai-labs";
    repo = "PolyStrata";
    tag = "v${version}";
    hash = "sha256-ny5bZsG7xXpf2wl4Ex4X+zIXvkxwj8+ahBICLKoSRMM=";
  };

  pythonEnv = python312.withPackages (
    ps: with ps; [
      numpy
      jinja2
      regex
      pyyaml
      tqdm
      requests
      pillow
      psutil
      textual # the `strata launch`/`monitor` screens (requirements-monitor.txt)
    ]
  );

  # Scope the whole ROCm set to the requested GPUs through clr, as in
  # example.nix (nixpkgs has no gfx1032 scope of its own).
  #
  # The engine binaries are compiled for gpuTargets only, but the ROCm
  # libraries must also cover each target's family arch: at runtime HIP
  # reports a device by its family name (a Navi 23 / gfx1032 card answers
  # "gfx1030"), and rocBLAS's lazy loader then looks for
  # TensileLibrary_lazy_gfx1030.dat -- which a scope of exactly [gfx1032]
  # does not ship, aborting the engine on its first hipBLAS call. Family =
  # the arch number rounded down to a multiple of 10 (gfx1032 -> gfx1030,
  # gfx1101 -> gfx1100, gfx942 -> gfx940, gfx900 -> gfx900). rocBLAS (and
  # hipBLASLt) take their targets from clr.localGpuTargets, so widening the
  # scope here covers them too.
  familyArch =
    arch:
    let
      m = builtins.match "gfx([0-9]+)" arch;
    in
    if m == null then
      arch
    else
      let
        n = builtins.fromJSON (builtins.head m);
        fam = (n / 10) * 10;
      in
      "gfx" + (if fam < 100 then "0" else "") + toString fam;

  rocmTargets = lib.unique (gpuTargets ++ map familyArch gpuTargets);

  rocmScoped = rocmPackages.overrideScope (_final: prev: {
    clr = prev.clr.override { localGpuTargets = rocmTargets; };
  });

  r = rocmScoped;

  # One /opt/rocm-shaped prefix: bin/hipcc, lib/libhipblas.so*, the hip-lang
  # CMake package, include/hip/hip_runtime.h, rocm_version.h >= 7,
  # llvm/bin/clang++ and the amdgcn bitcode (device-libs).
  rocmTree = buildEnv {
    name = "polystrata-rocm-${concatStringsSep "-" gpuTargets}";
    paths = [
      r.clr
      r.hipblas
      r.rocblas
      r.hipblaslt
      r.hipblas-common
      r.rocm-core
      r.rocm-comgr
      r.rocm-runtime
      r.rocm-device-libs
    ];
  };

  archsJoined = concatStringsSep ";" gpuTargets;

  # The interpreter/libstdc++ every built engine binary must load on NixOS.
  interp = "${lib.getLib stdenv.cc.libc}/lib/ld-linux-x86-64.so.2";
  rpathLibs = "${rocmTree}/lib:${stdenv.cc.cc.lib}/lib";

in
stdenv.mkDerivation (finalAttrs: {
  pname = "polystrata";
  inherit version src;

  nativeBuildInputs = [
    cmake
    ninja
    patchelf
    pythonEnv # for the hashlib source-hash computation in installPhase
  ];

  # The engines are configured by hand (two separate CMake projects, as
  # setup.py does) inside installPhase; the generic cmake/ninja setup hooks
  # have nothing to do here.
  dontConfigure = true;
  dontBuild = true;
  # stdenv's fixupPhase shrinks RPATHs and strips the binaries in $out, which
  # would invalidate the component manifest's SHA-256s; keep the bytes as
  # installPhase staged them (the manifest hashes are recomputed in
  # postFixup either way, but debug info costs nothing here).
  dontStrip = true;

  postPatch = ''
    # Poly run configs (poly_setup, install_qwen4) write strata-<model>.json
    # and its log under ROOT; the store is read-only, so write them under the
    # writable control home instead. The poly engine folder is likewise
    # looked up under home() (the wrappers symlink it to the store-built
    # engine-poly/), so build_engine_poly_hip/get_poly_prebuilt_hip find the
    # prebuilt engine and its BUILD.json stamp instead of compiling.
    substituteInPlace terminal/setup.py \
      --replace-fail 'cfg_path = ROOT / f"strata-{tag.lower()}.json"' 'cfg_path = home() / f"strata-{tag.lower()}.json"' \
      --replace-fail '"log": str(ROOT / f"strata-{tag.lower()}.log")' '"log": str(home() / f"strata-{tag.lower()}.log")' \
      --replace-fail 'eng = ROOT / ENGINE_POLY_DIR' 'eng = home() / ENGINE_POLY_DIR' \
      --replace-fail 'prev = ROOT / ENGINE_POLY_DIR / "BUILD.json"' 'prev = home() / ENGINE_POLY_DIR / "BUILD.json"' \
      --replace-fail '    tmp.write_text(json.dumps(cfg, indent=1), encoding="utf-8")' '    cfg["lazy_load"] = True; tmp.write_text(json.dumps(cfg, indent=1), encoding="utf-8")'

    # polystrata.py finds installed models beside itself (ROOT); in the store
    # they live under the control install dir.
    substituteInPlace terminal/polystrata.py \
      --replace-fail 'registry.discover(ROOT)' 'registry.discover(Path(os.environ.get("STRATA_INSTALL_DIR") or ROOT))'
  '';

  installPhase = ''
    runHook preInstall

    export ROCM_PATH=${rocmTree}
    export HIP_PATH=${rocmTree}
    export HIP_PLATFORM=amd
    export HIP_COMPILER=clang
    export HIP_RUNTIME=rocclr
    export PATH=${rocmTree}/bin:${rocmTree}/llvm/bin:$PATH
    export LD_LIBRARY_PATH=${rocmTree}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}

    bitcode=$(ls -d ${rocmTree}/lib/llvm/amdgcn/bitcode ${rocmTree}/amdgcn/bitcode 2>/dev/null | head -1 || true)
    if [ -z "$bitcode" ]; then
      echo "polystrata: no amdgcn bitcode under ${rocmTree}" >&2; exit 1
    fi

    hipDefs=(
      -DCMAKE_HIP_ARCHITECTURES=${archsJoined}
      -DCMAKE_HIP_COMPILER=${rocmTree}/llvm/bin/clang++
      -DCMAKE_HIP_COMPILER_ROCM_ROOT=${rocmTree}
      -DCMAKE_PREFIX_PATH=${rocmTree}
      "-DCMAKE_HIP_FLAGS=-isystem ${rocmTree}/include --rocm-path=${rocmTree} --rocm-device-lib-path=$bitcode"
    )

    # The main engine (strata) and strata-poly, built exactly as setup.py's
    # build_engine_hip/build_engine_poly_hip configure them (vendored ggml,
    # no STRATA_GGML_DIR download).
    cmake -S engine -B build-engine -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DSTRATA_ENABLE_HIP=ON -DSTRATA_ENABLE_CUDA=OFF \
      -DSTRATA_BUILD_TESTS=OFF -DSTRATA_Q6K_EXPERTS=ON -DSTRATA_PORTABLE=OFF \
      "''${hipDefs[@]}"
    cmake --build build-engine --target strata strata-poly

    # The vision readers beside the engines (tools/vision): CPU always,
    # HIP as strata-vision-hip for the same architectures.
    cmake -S terminal/tools/vision -B build-vision -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DSTRATA_VISION_CUDA=OFF -DSTRATA_PORTABLE=OFF \
      -DCMAKE_C_COMPILER=$CC -DCMAKE_CXX_COMPILER=$CXX
    cmake --build build-vision --target strata-vision

    cmake -S terminal/tools/vision -B build-vision-hip -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DSTRATA_VISION_HIP=ON -DSTRATA_VISION_HIP_ARCHS=${archsJoined} \
      -DSTRATA_PORTABLE=OFF "''${hipDefs[@]}"
    cmake --build build-vision-hip --target strata-vision

    site=$out/share/polystrata
    mkdir -p $site

    # The Python application (ROOT for setup.py/serve), the engine sources
    # (../engine, needed by source_hash and the preparation tools), and the
    # built engines beside them.
    cp -r terminal $site/terminal
    cp -r engine $site/engine

    engines=$site/engines
    mkdir -p $engines/engine-poly $engines/component
    cp build-engine/strata $engines/component/strata
    cp build-vision/bin/strata-vision $engines/component/strata-vision
    cp build-vision-hip/bin/strata-vision-hip $engines/component/strata-vision-hip
    cp build-engine/strata-poly $engines/engine-poly/strata-poly
    cp build-vision/bin/strata-vision $engines/engine-poly/strata-vision
    cp build-vision-hip/bin/strata-vision-hip $engines/engine-poly/strata-vision-hip

    # Point every binary at the NixOS loader and the ROCm/libstdc++ libraries.
    for bin in $engines/component/strata $engines/component/strata-vision $engines/component/strata-vision-hip \
               $engines/engine-poly/strata-poly $engines/engine-poly/strata-vision $engines/engine-poly/strata-vision-hip; do
      cur=$(patchelf --print-interpreter "$bin" || true)
      case "$cur" in
        ${interp}) ;;
        *) patchelf --set-interpreter ${interp} "$bin" ;;
      esac
      patchelf --add-rpath ${rpathLibs} "$bin" || true
    done

    # BUILD.json stamps (the component manifest is written in postFixup, after
    # stdenv's fixupPhase shrinks RPATHs, so its SHA-256s hash the final bytes).
    # `src`/`vision_src` are setup.py's source_hash() over the staged tree
    # (relative paths, so identical to a source checkout), which is what stops
    # setup.py from ever recompiling the engines at runtime.
    ${pythonEnv}/bin/python3 - "$site" $engines ${rocmTree} "${archsJoined}" <<'PYEOF'
    import ast, hashlib, json, re, sys
    from pathlib import Path

    site, engines, rocm, archs_s = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4]
    ROOT, ENG = site / "terminal", site / "engine"

    # The llama.cpp commit the engine's vendored ggml is frozen at, read from
    # this version's setup.py (its LLAMA_CPP_COMMIT constant) instead of
    # duplicating it here: bumping `version` above is then the only change an
    # update of this package needs. It is the seed of setup.py's source_hash().
    def llama_cpp_commit():
        tree = ast.parse((ROOT / "setup.py").read_text(encoding="utf-8"))
        for node in tree.body:
            if isinstance(node, ast.Assign) and any(
                    isinstance(t, ast.Name) and t.id == "LLAMA_CPP_COMMIT" for t in node.targets):
                if isinstance(node.value, ast.Constant) and isinstance(node.value.value, str):
                    return node.value.value
        raise SystemExit("polystrata: LLAMA_CPP_COMMIT not found in terminal/setup.py")

    LLAMA_CPP_COMMIT = llama_cpp_commit()
    ENGINE_SOURCES = ("CMakeLists.txt", "cmake", "src", "include", "third_party/ggml", "third_party/strata-ggml")
    VISION_SOURCES = ("tools/vision", "third_party/stb")

    def source_hash(parts):
        h = hashlib.sha256(LLAMA_CPP_COMMIT.encode())
        for part in parts:
            top = ROOT if part.startswith("tools/") else ENG
            base = top / part
            files = [base] if base.is_file() else sorted(
                (x for x in base.rglob("*") if x.is_file()),
                key=lambda x: x.relative_to(top).as_posix())
            for f in files:
                h.update(f.relative_to(top).as_posix().encode() + b"\0"
                         + f.read_bytes().replace(b"\r\n", b"\n"))
        return h.hexdigest()[:16]

    archs = archs_s.split(";")
    src_hash, vision_hash = source_hash(ENGINE_SOURCES), source_hash(VISION_SOURCES)
    # The engine version, from engine/CMakeLists.txt's project() -- the same
    # regex as setup.py's source_version().
    m = re.search(r"project\(strata VERSION ([\d.]+)", (ENG / "CMakeLists.txt").read_text(encoding="utf-8"))
    if not m:
        raise SystemExit("polystrata: engine version not found in engine/CMakeLists.txt")
    eng_version = m.group(1)

    def stamp(folder, extra):
        meta = {"source": "local-hip", "backend": "hip", "version": eng_version,
                "archs": archs, "vision": "gpu", "vision_archs": archs,
                "vision_gpu": "strata-vision-hip", "vision_cpu": "strata-vision",
                "vision_src": vision_hash, "src": src_hash, **extra}
        (folder / "BUILD.json").write_text(json.dumps(meta, indent=1))
        return meta

    # strata-poly: lib_dirs absolute (engine_lib_dirs keeps absolute entries),
    # so run configs point at the joined ROCm tree.
    stamp(engines / "engine-poly", {"lib_dirs": [rocm + "/lib"]})
    # The component engine: package_lib_dirs ignores absolute lib_dirs, and
    # the wrappers' LD_LIBRARY_PATH carries ROCm.
    stamp(engines / "component", {})

    # The component folder the engine resolver scans:
    # <components>/engine/<version>-<platform>-<backend>/... (the version is
    # the one just read from CMakeLists.txt; postFixup re-reads it from
    # BUILD.json.) The manifest itself is written in postFixup, after
    # stdenv's fixupPhase may have rewritten the staged binaries.
    import shutil
    dest = site / "components/engine" / f"{eng_version}-linux-x86_64-hip"
    dest.mkdir(parents=True)
    for p in (engines / "component").iterdir():
        shutil.copy2(p, dest / p.name)
    PYEOF

    # Per-user layout, set up by every wrapper below:
    #   $POLYSTRATA_STATE_DIR/install        (STRATA_INSTALL_DIR: run configs, logs, run-*.sh)
    #   $POLYSTRATA_STATE_DIR/components     (STRATA_COMPONENTS_DIR; engine/ symlinks to the store)
    #   $POLYSTRATA_STATE_DIR/PolyStrata-data (model files; setup.py derives it as install/../PolyStrata-data)
    #   $POLYSTRATA_STATE_DIR/config         (XDG_CONFIG_HOME: settings.json)
    # POLYSTRATA_STATE_DIR defaults to $XDG_STATE_HOME/polystrata (or ~/.local/state).
    mkdir -p $out/bin
    wrapPy() {
      cat > $out/bin/$1 <<EOF
    #!${runtimeShell}
    state="\''${POLYSTRATA_STATE_DIR:-\''${XDG_STATE_HOME:-\$HOME/.local/state}/polystrata}"
    export STRATA_INSTALL_DIR="\''${STRATA_INSTALL_DIR:-\$state/install}"
    export STRATA_COMPONENTS_DIR="\''${STRATA_COMPONENTS_DIR:-\$state/components}"
    export XDG_CONFIG_HOME="\''${XDG_CONFIG_HOME:-\$state/config}"
    export STRATA_CONTROL_INSTALL=1
    export PYTHONPATH="$site/terminal''${PYTHONPATH:+:\$PYTHONPATH}"
    export LD_LIBRARY_PATH="${rocmTree}/lib''${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
    mkdir -p "\$STRATA_INSTALL_DIR" "\$STRATA_COMPONENTS_DIR" "\$state/PolyStrata-data" "\$XDG_CONFIG_HOME"
    ln -sfn "$site/components/engine" "\$STRATA_COMPONENTS_DIR/engine"
    ln -sfn "$engines/engine-poly" "\$STRATA_INSTALL_DIR/engine-poly"
    exec ${pythonEnv}/bin/python3 "$site/terminal/$2" "\$@"
    EOF
      chmod +x $out/bin/$1
    }

    # setup.py under CONTROL: downloads/prepares models, writes run configs
    # naming the component engine (main families) or the engine-poly overlay
    # (poly families). Never pip-installs or compiles.
    wrapPy polystrata-setup setup.py

    # The Strata terminal CLI (serve/status/monitor/...). `strata serve
    # --config <run-config>` is the inference server.
    wrapPy strata strata.py

    # Chat/benchmark against an installed model (configs under STRATA_INSTALL_DIR).
    wrapPy polystrata polystrata.py

    # Convenience: the server over a run config, with the same environment.
    wrapPy polystrata-serve serve/server.py

    runHook postInstall
  '';

  # After stdenv's fixupPhase (RPATH shrinking / script-interpreter patching
  # may rewrite the staged binaries), (re)write the component manifest with
  # SHA-256s and sizes of the bytes that actually ship, and copy it into the
  # resolver-scanned folder. verify() in engine_component.py re-hashes the
  # entrypoint on every start, so a stale manifest would refuse the engine.
  postFixup = ''
    site=$out/share/polystrata
    engines=$site/engines
    eng_version=$(${pythonEnv}/bin/python3 -c "import json; print(json.load(open('$engines/component/BUILD.json'))['version'])")
    ${pythonEnv}/bin/python3 - "$engines/component" "${archsJoined}" <<'PYEOF2'
    import hashlib, json, sys
    from pathlib import Path

    comp = Path(sys.argv[1])
    archs = sys.argv[2].split(";")
    meta = json.loads((comp / "BUILD.json").read_text())
    files = []
    for name in ("strata", "strata-vision", "strata-vision-hip", "BUILD.json"):
        p = comp / name
        files.append({"path": name, "sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
                      "bytes": p.stat().st_size})
    manifest = {
        "schema_version": 2, "id": "strata-engine", "name": "strata-engine",
        "version": meta["version"], "platform": "linux-x86_64", "backend": "hip",
        "archs": archs, "build_id": "nix-" + meta["src"] + "-hip",
        "entrypoint": "strata", "files": files, "signature": None,
        "notes": "Built by Nix from simplexai-labs/PolyStrata sources for: " + ",".join(archs),
    }
    (comp / "engine-component.json").write_text(json.dumps(manifest, indent=1))
    PYEOF2
    cp $engines/component/engine-component.json \
       $site/components/engine/$eng_version-linux-x86_64-hip/engine-component.json
  '';

  passthru = {
    inherit pythonEnv rocmTree;
    updateScript = nix-update-script { };
  };

  meta = {
    description = "PolyStrata inference server and terminal (HIP engines built from source)";
    homepage = "https://github.com/simplexai-labs/PolyStrata";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [ ];
    mainProgram = "polystrata";
    platforms = lib.platforms.linux;
  };
})
