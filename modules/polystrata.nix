{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.polystrata;

  # Everything writable lives under stateDir:
  #   install/           run configs (strata-<model>.json), run-*.sh, engine-poly -> store
  #   PolyStrata-data/   the model files (setup.py's default data folder)
  #   components/        the engine components (engine/ -> store), see pkgs/polystrata.nix
  #   config/            XDG_CONFIG_HOME (settings.json)
  # The package wrappers create the directories and symlinks (POLYSTRATA_STATE_DIR).
  stateEnv = {
    POLYSTRATA_STATE_DIR = cfg.stateDir;
    STRATA_INSTALL_DIR = "${cfg.stateDir}/install";
    STRATA_COMPONENTS_DIR = "${cfg.stateDir}/components";
    XDG_CONFIG_HOME = "${cfg.stateDir}/config";
    # Serving never acquires (downloads/installs/compiles): the engine is the
    # store-built component, and setup is an interactive one-off command.
    STRATA_NO_ACQUIRE = "1";
  };

  serveEnv = stateEnv // cfg.extraEnvironment;
in
{
  options.services.polystrata = {
    enable = lib.mkEnableOption "PolyStrata, an on-device LLM inference server (HIP, AMD GPUs)";

    package = lib.mkPackageOption pkgs.lukyanovartem "polystrata" { };

    config = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/var/lib/polystrata/install/strata-qwen3.6-35b-a3b.json";
      description = ''
        The run config the server starts with (a strata-<model>.json written
        by `polystrata-setup`, see {option}`services.polystrata.stateDir`).
        Required before the service can start; set it after running setup
        once for the model you want to serve.
      '';
    };

    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "0.0.0.0";
      description = "Address the server binds to (`--host`).";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8080;
      description = "Port the server listens on (`--port`, overriding the run config's port).";
    };

    openFirewall = lib.mkEnableOption "whether to open the server's port in the firewall";

    apiKeyFile = lib.mkOption {
      # Keep this a string: sops-nix's /run/secrets/... path is created at
      # activation time and must not be coerced/copied into the Nix store.
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/run/secrets/polystrata-api-key";
      description = ''
        File with the API key in systemd `EnvironmentFile` format, i.e.
        one line `STRATA_API_KEY=sk-...`; read by the service via
        `EnvironmentFile`, so the key never enters the Nix store. With
        sops-nix, point this at the deployed secret
        (`/run/secrets/<name>`) and make sure the secret's file is
        readable by {option}`services.polystrata.user` (sops-nix:
        `owner`/`group`/`mode` on the secret entry).
      '';
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "polystrata";
      description = "User account under which PolyStrata runs.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "polystrata";
      description = "Group under which PolyStrata runs.";
    };

    stateDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/polystrata";
      description = ''
        Writable state: run configs under `install/`, models under
        `PolyStrata-data/` (tens of GB), the engine components under
        `components/`. Run `polystrata-setup` once as
        {option}`services.polystrata.user` (with `POLYSTRATA_STATE_DIR`
        pointing here) to write a run config, then set
        {option}`services.polystrata.config` to it.
      '';
    };

    extraEnvironment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        HF_ENDPOINT = "https://hf-mirror.com";
      };
      description = ''
        Extra non-secret environment values to pass to the server. Values
        are placed into the generated systemd unit, so do not put secrets
        here; use {option}`services.polystrata.apiKeyFile` for the API key.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.config != null;
        message = ''
          services.polystrata.config is required: run polystrata-setup once
          (as services.polystrata.user, with POLYSTRATA_STATE_DIR=${cfg.stateDir})
          to write a run config, then point services.polystrata.config at it.
        '';
      }
    ];

    environment.systemPackages = with pkgs.lukyanovartem; [ polystrata ];

    networking.firewall.allowedTCPPorts = lib.optional cfg.openFirewall cfg.port;

    users.users.${cfg.user} = lib.mkIf (cfg.user == "polystrata") {
      isSystemUser = true;
      group = cfg.group;
      home = cfg.stateDir;
    };
    users.groups.${cfg.group} = lib.mkIf (cfg.group == "polystrata") { };

    systemd.tmpfiles.settings."10-polystrata" =
      lib.genAttrs
        (
          [ cfg.stateDir ]
          ++ map (dir: "${cfg.stateDir}/${dir}") [
            "install"
            "components"
            "PolyStrata-data"
            "config"
          ]
        )
        (_: {
          d = {
            mode = "0750";
            user = cfg.user;
            group = cfg.group;
          };
        });

    systemd.services.polystrata = {
      description = "PolyStrata inference server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      environment = serveEnv;

      serviceConfig = {
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = cfg.stateDir;
        EnvironmentFile = lib.optional (cfg.apiKeyFile != null) cfg.apiKeyFile;
        Restart = "on-failure";
        # The HIP runtime reaches the kernel amdgpu driver through /dev/kfd;
        # that stays available even under the sandbox below.
        SupplementaryGroups = [ "render" "video" ];
        # Hardening
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ cfg.stateDir ];
        PrivateMounts = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        LockPersonality = true;
        RestrictRealtime = true;
        ProtectClock = true;
        MemoryDenyWriteExecute = true;
        RestrictAddressFamilies = "AF_INET AF_UNIX";
        SocketBindDeny = [ "ipv4:udp" "ipv6:udp" ];
        CapabilityBoundingSet = "~CAP_BLOCK_SUSPEND CAP_BPF CAP_CHOWN CAP_IPC_LOCK CAP_MKNOD CAP_NET_RAW CAP_PERFMON CAP_SYS_BOOT CAP_SYS_CHROOT CAP_SYS_MODULE CAP_SYS_PACCT CAP_SYS_PTRACE CAP_SYS_TIME CAP_SYSLOG CAP_WAKE_ALARM";
        SystemCallFilter = "~@aio:EPERM @chown:EPERM @clock:EPERM @cpu-emulation:EPERM @debug:EPERM @keyring:EPERM @memlock:EPERM @module:EPERM @mount:EPERM @obsolete:EPERM @pkey:EPERM @privileged:EPERM @raw-io:EPERM @reboot:EPERM @sandbox:EPERM @setuid:EPERM @swap:EPERM";
        ExecStart = "${cfg.package}/bin/polystrata-serve --engine strata --config ${cfg.config} --host ${cfg.listenAddress} --port ${toString cfg.port}";
      };
    };
  };

  meta.maintainers = with lib.maintainers; [
  ];
}
